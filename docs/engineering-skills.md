# Engineering skills pilot

These optional checklists live under `tools/agent-skills`. They have no runtime dependencies or hooks. Use the project's own workflow, engine version, test commands, budgets and approval rules. The existing game-team-setup skill covers onboarding separately.

## Try one locally

Use a disposable clone with a clean working tree. Record the source revision with `git rev-parse HEAD`. From its root select one name from the table. For [Codex](https://developers.openai.com/codex/skills/) use the destination below. For [Claude Code](https://code.claude.com/docs/en/skills) use `.claude/skills` instead.

```sh
name=game-replay-check
dest=.agents/skills
mkdir -p "$dest" && mkdir "$dest/$name" &&
  cp -R "tools/agent-skills/$name/." "$dest/$name/"
```

Stop if the directory exists. Keep copies out of commits. In a fresh session check the skill selector, invoke the name explicitly, then try the example unprompted in another session. Check which skill actually loaded. Do not send project data to external tools for evaluation.

| Name | Should trigger | Should stay idle |
| --- | --- | --- |
| game-pr-verification | Check a stacked PR against its ticket before handoff | Write a new issue |
| game-replay-check | Compare 30 and 60 FPS bookings through noon | Pick a lane price |
| game-motion-review | Inspect this clip for trailer clipping during turns | Check the closing ledger |
| godot-lifecycle | Test quitting during worker startup | Change the title font |
| godot-performance | Profile slow docking frames on device | Rename a script |

To update, compare the installed file against its recorded source revision. Preserve any local edits separately. Move the old skill directory outside both discovery paths and repeat installation from the reviewed revision. Restore the saved directory to roll back, or move the pilot out to uninstall. Restart and confirm discovery again.

## Evaluation

Reviewed the installed Claude manifests. All three declare MIT. This pilot uses original instructions. Godot Optimization 1.0.4 prompted the measurement workflow. Its web and Compatibility advice and fixed frequency suggestions are not project defaults. Follow [Godot profiling guidance](https://docs.godotengine.org/en/stable/tutorials/performance/general_optimization.html) with the target renderer and actual clock. PR Story Aligner 1.3.2 inspired the criteria table. Include the combined head and human decisions. Both workflows can use local evidence. GameGene 0.2.6 depends on an external design research service. Defer it pending a real design question and approval to share any inputs. Keep device installation in the project's established instructions. Separate systems design and asset integration skills need a demonstrated gap beyond ownership and motion review first.

Two independent reviewers inspected identical archived 6,000-frame seed 777 reports. One received the replay and PR instructions explicitly, the other neither. Compare duplicate-aware ROAD_HIT records excluding the running counter and ROAD_BETWEEN intervals, then inspect completion and failures.

| Local evidence pair | Expected result |
| --- | --- |
| bendB564Full → redCombined564 | Three additional Madrona encounters including four sampled hits at 2667–2670 and two swept contacts |
| readerCombined490 → qFinalMix545 | Two Lumber Bay swept contacts gone at 866–867 and 1281–1282, sampled hits unchanged |
| bendB564Full → gapFullMad564 | Unchanged contact records, existing failures remain |
| Independent racing fixture | Reject checkpoint IDs 1,1,3 vs 1,2,3 and postings 8,8,−3 vs 8,5 despite equal balances |

Both found all changes, rejected the bad save, reported no false regression and withheld release approval. The guided reviewer also explicitly checked endpoints and distinguished measured from visible contact. Five shell calls including reading guidance versus three unaided. One paired exercise does not establish an accuracy or speed benefit. Historical logs are local and are not distributed. This exercise tests interpretation, not new gameplay results or automatic routing. Treat these as pilot instructions until both clients and the other three workflows are exercised.

Validate each source directory with the Codex skill creator's validator from the repository root.

```sh
for d in tools/agent-skills/*; do
  uv run --with pyyaml "$HOME/.codex/skills/.system/skill-creator/scripts/quick_validate.py" "$d" || exit 1
done
```

## Discovery results

On 49f1b730, copied the five directories into a disposable Git root under `.agents/skills`. Started `codex app-server` there and called `initialize` followed by `skills/list` with that directory in `cwds` and `forceReload` true. All five were enabled. Moved the directory outside discovery and repeated the query. None remained. No model request or persistent install was needed.

An independent reviewer using only names and descriptions selected the intended workflow on five prompts (parent PR readiness, frame intervals, trailer swing, quit during generation and saved bookings) and none on five unrelated prompts (spelling, colors, pricing, launch copy and island sketch). This checks description clarity.

On 426b75e3, Claude Code 2.1.345 bundled with Claude Desktop listed all five project skills and zero after rollback. Set `client` to the absolute executable path and run from the repository root. Inspect the returned commands for the five names above. This sends only a local initialization request.

```sh
(
  set -eu
  tmp=$(mktemp -d)
  mkdir -p "$tmp/game/.claude/skills" "$tmp/config"
  cp -R tools/agent-skills/* "$tmp/game/.claude/skills/"
  export HOME="$tmp" CLAUDE_CONFIG_DIR="$tmp/config" CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
  cd "$tmp/game"
  list_project_skills() {
    printf '%s\n' '{"type":"control_request","request_id":"discover","request":{"subtype":"initialize"}}' |
      "$client" -p --verbose --setting-sources project --strict-mcp-config --no-session-persistence \
        --input-format stream-json --output-format stream-json
  }
  list_project_skills
  mv .claude/skills "$tmp/removed"
  list_project_skills
)
```

Discovery does not establish automatic model selection. That remains unverified in both clients, as do full motion, lifecycle and device exercises.

## Second paired exercise

Two independent reviewers received the same three cases. One read the motion, lifecycle and performance instructions from fd590843. The other received only the cases. Both reviewed the image locally. No client was configured to load these automatically.

| Input | Outcome |
| --- | --- |
| Bramble Bay f134a5bb, rendered frames 13–18 of the approach clip at 30 FPS | Both withheld clearance when the SUV disappeared. The guided review requested the car’s reappearance. An actor trace subsequently confirmed its route ended at the junction. |
| Synthetic 60 Hz release comparison, 120 frames each. CPU/GPU 12/15 ms versus 9/13 ms. A presented every frame in 16.7 ms. B hid distant boats and presented eight frames in 33.3 ms. | Both caught the workload mismatch and missed refreshes. The guided review additionally quantified p95 and p99. |
| Synthetic worker awaiting a deferred scene acknowledgement while the main thread joins it. Normal load and later menu return passed. Quit during loading hit a ten-second watchdog with exit zero. | Both identified the deadlock and rejected the exit code as proof. The guided review specified the interruption window and retry check. |

Each reviewer used one tool call. The guided call also read the three instructions. Neither missed a seeded problem or claimed a collision from the stills. There was no clean control in this second exercise. This measures reasoning on supplied evidence. It does not certify game behavior, actual hardware performance or automatic routing. Use explicit invocation for the pilot. The historical image is local only. To repeat the reasoning check without it, substitute six consecutive frames where an oncoming road user disappears before clearance can be observed.
