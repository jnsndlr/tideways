---
name: game-replay-check
description: Investigate deterministic gameplay regressions across frame rates, saves or interacting changes. Use for replay comparisons and collision evidence, not for visual taste or hardware benchmarking.
---
# game replay check


Read the project's actual runner and clock settings. Freeze commit, engine, platform, seed, population, route, speed changes, flags, start state and simulation end tick. Vary one factor per comparison. Confirm each run reached its endpoint with real actors and no runner errors. Match by simulation tick, not display frame number.

Compare ordered events by stable identity before totals. Check admissions, decisions, completions, rejected and pending work, stalls and ledger entries. Reconcile starting balance plus signed postings with closing balance and check transaction uniqueness. At the first mismatch, capture the preceding inputs and decision. For saves, compare uninterrupted play with same-build reload immediately before and after a consequential event, including the first tick and completion.

For motion, examine both sampled contacts and swept contacts between samples, including articulated parts. Compare participants, site and time intervals, ignoring volatile diagnostic counters. Group repeated observations without discarding isolated hits. Verify contacts in motion before declaring a visible collision.

Test defaults and enabled variants separately, including the combined configuration with and without this change. Report new, removed and unchanged cases. A clean delta can coexist with a failing suite. State missing runs and preserve raw logs.
