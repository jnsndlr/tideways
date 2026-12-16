---
name: game-pr-verification
description: Verify a game PR against its issue, stack and integration evidence before handoff. Use for release or merge readiness, not for implementing a feature or drafting its ticket.
---
# game pr verification


Read the repository workflow and latest owner decisions. Establish the review scope, PR state, linked tickets, head and base SHAs, prerequisite heads, intended merge order and actual checks on that exact revision. Flag unclaimed work or competing owners before changing anything. Default to read-only. Never infer merge or deployment authority from a passing check.

Make one row per acceptance criterion with the affected code path, evidence, and verdict (met, partial, failed, untested). Include scope drift and unintended default changes. Treat bug reports and reviewer screenshots as evidence to reproduce. Inspect the diff for changes to fixtures, budgets and skipped coverage.

Compare the unchanged base with the candidate under identical settings. For stacked changes, also compare the intended integration without and with the candidate. A clean isolated result cannot establish combined behavior. Attribute new failures separately from inherited failures and missing coverage. If a parent moved, identify which checks need rerunning.

Report the first actionable discrepancy and the smallest reproduction. Distinguish local tests, hosted CI, physical hardware, human acceptance and broader rollout. A draft, skipped job, or old green SHA is not passing evidence. Supply exact revision, commands, results, remaining risks and the next owner. Follow the project's handoff procedure only when authorized.
