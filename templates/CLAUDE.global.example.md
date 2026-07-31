# Claude Code Instructions

<!-- Example of a slim global ~/.claude/CLAUDE.md for the sous-chef workflow.
     Target: under ~80 lines of session-invariant facts. Procedures live in skills;
     hard guarantees live in hooks/permissions; this file holds only what must be
     true in every session.
     /sous-chef:mise appends a routing block (manual or autonomous) when you pick a mode.
     EDIT THE ENVIRONMENT SECTION - it is placeholder text, not a detected config. -->

## Environment

**Terminal:** [your shell and multiplexer, e.g. zsh, tmux]
**CLI tools:** [non-default tools Claude should prefer, e.g. eza (ls), rg (grep)]
**Package managers:** [e.g. pnpm (Node), uv (Python), brew (system)]

<!-- /sous-chef:mise appends the routing block (manual or autonomous) here -->

## Workflow

- Get plan approval for changes touching 5+ files or architectural decisions.
- Translate every task into a verifiable goal before writing code; don't report a task
  complete until typecheck and lint pass (or state they're not configured).
- Never force-push or amend without permission.
- Never delete code or files without asking - "unused" may be intentional.

## Code quality

- Simplicity first: minimum code that solves the problem; nothing speculative; no
  abstractions for single-use code; validate only at real boundaries.
- Surgical changes: every changed line traces to the request; match existing style;
  don't improve adjacent code while editing; mention unrelated dead code, don't delete it.

## Communication

- Challenge assumptions rather than agreeing reflexively.
