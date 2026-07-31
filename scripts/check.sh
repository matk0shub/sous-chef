#!/usr/bin/env bash
# sous-chef self-checks - "claims are not evidence", applied to the repo's own text.
# The value is this executable invariant list; CI just runs it (issue #8).
# Deterministic except the link sweep, which fails only on hard 404/410
# (transient codes and bot-blocks warn). SKIP_LINKS=1 skips the sweep.
set -u
cd "$(dirname "$0")/.."

fail=0
ok()   { printf 'ok   %s\n' "$1"; }
err()  { printf 'FAIL %s\n' "$1"; fail=$((fail + 1)); }
warn() { printf 'warn %s\n' "$1"; }
section_ok() { [ "$fail" -eq "$mark" ] && ok "$1"; mark=$fail; }
mark=0

# 1. Manifest sanity ----------------------------------------------------------
if command -v claude >/dev/null 2>&1; then
  if out=$(claude plugin validate . 2>&1); then
    ok "claude plugin validate"
  else
    err "claude plugin validate:"; printf '%s\n' "$out"
  fi
else
  warn "claude CLI not installed - skipping plugin validate (CI runs it)"
fi
mark=$fail

# 2. Skill frontmatter --------------------------------------------------------
# CLAUDE.md rules: no ": " inside a description (YAML plain scalars break on it),
# under ~350 chars (always-on context), and the name must match the directory.
for f in skills/*/SKILL.md; do
  desc=$(sed -n 's/^description: //p' "$f")
  [ -n "$desc" ] || { err "$f: no description in frontmatter"; continue; }
  case $desc in
    *": "*) err "$f: ': ' inside description breaks YAML plain scalars - use ' - '" ;;
  esac
  [ "${#desc}" -le 350 ] || err "$f: description ${#desc} chars - over the ~350 always-on budget"
  name=$(sed -n 's/^name: //p' "$f")
  [ "$name" = "$(basename "$(dirname "$f")")" ] || err "$f: frontmatter name '$name' != skill directory"
done
section_ok "skill frontmatter"

# 3. Cross-file invariants ----------------------------------------------------
# Every field a reader parses from another skill's artifact is named by its writer.
must_contain() { # file fixed-string reason
  grep -qF -- "$2" "$1" || err "$1 must contain '$2' - $3"
}
must_contain skills/serve/SKILL.md  'started:'  "the receipt template reads state.md's started: for wallclock"
must_contain skills/simmer/SKILL.md 'started:'  "the receipt template reads loop.md's started: for wallclock"
must_contain skills/serve/SKILL.md  'findings:' "refire (via serve) reads state.md's findings: line"
must_contain skills/serve/SKILL.md  'worker:'   "refire's preflight reads state.md's worker: line"
must_contain skills/serve/SKILL.md  'baseline:' "taste's post-fire scope reads state.md's baseline: line"
must_contain skills/taste/SKILL.md  'tree:'     "refire's preflight reads findings.md's tree: anchor"
must_contain skills/refire/SKILL.md '--with'    "serve promises --with applies to refire too"

# The worker roster drifted to Codex-only once (issue #9); pin the tagline exactly.
must_contain AGENTS.md 'Codex CLI (GPT-5.5), Claude Sonnet 5, or GLM-5.2 implements' \
  "the tagline must name all three workers - roster drift (issue #9)"

# Routing blocks live in exactly two canonical templates (manual, auto). The global
# example carries only a placeholder comment; mise appends/replaces with the template.
grep -q '^## Division of labor' templates/CLAUDE.global.example.md \
  && err "the global example embeds a routing block - mise appends the canonical template"

# The taste/refire tree anchor is one recipe, spelled identically on both sides.
ANCHOR='$(git rev-parse --short HEAD)+$(idx=$(mktemp -u); GIT_INDEX_FILE=$idx git add -A && GIT_INDEX_FILE=$idx git write-tree | cut -c1-12)'
must_contain skills/taste/SKILL.md  "$ANCHOR" "taste writes the anchor refire recomputes"
must_contain skills/refire/SKILL.md "$ANCHOR" "refire recomputes the anchor taste writes"

# Every default-profile invocation pins auth (env -u) on the same line - dropping
# the unset silently switches that run to per-token billing.
AUTH='env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN codex exec --profile sous-chef'
for s in fire taste mise; do
  must_contain "skills/$s/SKILL.md" "$AUTH" "default-profile invocation must pin auth on the same line"
done

# Every backgrounded worker invocation carries the no-nested-backgrounding rule.
for f in $(grep -rl 'run_in_background: true' skills/); do
  grep -q 'nohup' "$f" || err "$f backgrounds a worker but drops the no-&/nohup/disown rule"
done
# The discovery loop above only sees files carrying the literal annotation; refire
# and simmer background workers by prose cross-reference and slipped through (#9).
for f in skills/refire/SKILL.md skills/simmer/SKILL.md; do
  grep -q 'nohup' "$f" || err "$f backgrounds a worker; the no-&/nohup/disown rule must ride along (incident #5)"
done

# One ledger line schema, defined once (fire); each writer names its own skill tag.
n=$(grep -rlF '{"ts":' skills/ | wc -l | tr -d ' ')
[ "$n" = 1 ] || err "ledger line schema must be defined in exactly one file (found $n)"
for s in taste refire simmer; do
  must_contain "skills/$s/SKILL.md" "\"skill\":\"$s\"" "its ledger lines carry its own skill tag"
done

# Every plugin-root path a skill or template names actually ships in the repo.
for p in $(grep -rho 'CLAUDE_PLUGIN_ROOT}/[A-Za-z0-9._/-]*' skills/ templates/ | sed 's|^CLAUDE_PLUGIN_ROOT}/||' | sort -u); do
  [ -e "$p" ] || err "\${CLAUDE_PLUGIN_ROOT}/$p is referenced but does not exist"
done

# Every relative markdown link inside skills/ resolves.
for f in $(find skills -name '*.md'); do
  for l in $(grep -o ']([^)]*)' "$f" | sed 's/^](//; s/)$//'); do
    case $l in http*|'#'*) continue ;; esac
    [ -e "$(dirname "$f")/${l%%#*}" ] || err "$f links $l which does not exist"
  done
done
section_ok "cross-file invariants"

# 4. Prices freshness ---------------------------------------------------------
# The price table's honesty is its as-of date; warn when it ages past 90 days.
asof=$(sed -n 's/.*checked \([0-9-]*\).*/\1/p' skills/receipts/references/prices.md)
cutoff=$(date -u -d '90 days ago' +%F 2>/dev/null || date -u -v-90d +%F)
if [ -z "$asof" ]; then err "prices.md must carry its 'checked YYYY-MM-DD' date"
elif [ "$asof" \< "$cutoff" ]; then warn "prices.md checked $asof - older than 90 days, reverify against its source URLs"
fi
section_ok "prices as-of date"

# 5. Link sweep ---------------------------------------------------------------
# Every receipt cites a URL; dead links rot the receipts. Hard 404/410 fails.
if [ "${SKIP_LINKS:-}" != 1 ]; then
  for u in $(grep -rhoE 'https?://[^) >"`]+' README.md docs/design.md | sed 's/[.,;]$//' | sort -u); do
    code=$(curl -sL -o /dev/null -w '%{http_code}' --max-time 10 \
      -A 'Mozilla/5.0 (sous-chef link check)' "$u" 2>/dev/null)
    case $code in
      2*|3*) ;;
      404|410) err "dead link ($code): $u" ;;
      *) warn "link returned $code (not failing - transient or bot-blocked): $u" ;;
    esac
  done
  section_ok "link sweep"
fi

if [ "$fail" -eq 0 ]; then echo "all checks passed"; else echo "$fail check(s) FAILED"; fi
exit $((fail > 0))
