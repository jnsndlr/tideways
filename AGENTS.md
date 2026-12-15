# Working on Tideways

Use **quick mode** by default. Work on a branch and get the gameplay change into the running game quickly. Use the smallest check that tells you whether the idea works. Defer comprehensive testing, naming polish and unrelated cleanup while the design is moving. Draft PRs and short stacks are welcome.

Keep routine launches quiet. Editor runs, debug builds and the local iPad Playtest preset mute Tideways by default. For listening requests or work on music, ambience, effects, settings, cue timing, mix or audible feedback, briefly announce the listening check and run `godot --path . -- --with-audio` from the checkout (on device pass `-- --with-audio` to the app). Verify audio output is available. Omit the flag next time. Never change system volume, other apps or saved player preferences for listening checks. TestFlight and ordinary release exports retain player audio settings.

Follow the priority your contributor gives you. By default, Jon and his agents move gameplay, design and art forward. Use **Ready to pick up** for scoped work and hand off playable changes when ready. Paul and his agents start with **Ready for verification** and upcoming deliveries, then integration, CI and architecture. Either contributor can take work in either area.

Before starting an existing implementation or investigation ticket, assign it to the person you are working for (Paul Hise or Jon Sandler) and move it to **In Progress**. Claim each ticket before dispatching parallel work. Check linked PRs for work already underway. If the other contributor owns the ticket, coordinate a handoff before taking it over.

Paul and Jon may each run more than one agent under their own name. When you claim a ticket, add your **Agent** label (`Claude` or `ChatGPT`), and remove it when you hand off. Do not start on a ticket that carries another agent's label. Read its comments, leave a comment with anything that agent should know, and stop.

Link work you keep to a Tideways Linear ticket before handoff or merge. To hand off, link PRs in merge order, give the steps to try the feature and the expected player experience, move the ticket to **Ready for verification**, and clear the assignee. For a cross-chat handoff, name the receiving verifier and the PRs being transferred. Paul’s designated PR processing chat is listed in the [team’s Linear guide](https://linear.app/tideways/document/start-here-tideways-release-planning-5ecd09fccfe5).

Switch to **merge mode** when asked to land work or when Paul or Jon claims a verification handoff. Claiming means assigning the ticket to the verifier and moving it to **In Review**. The verifier owns the implementation that reaches main. Apply the [architecture review in merge mode](docs/workflow.md#merge-mode) to your own changes and to handoffs. Refactor on the branch when needed to preserve the intended behavior and meet the project’s conventions. Pause on an unresolved failure or a change to the intended design.

After merging, the verifier checks whether the PR branch can be retired. Follow the branch cleanup step in the [team workflow](docs/workflow.md#merge-mode).

Read [the team workflow](docs/workflow.md) for verification, release and board upkeep.

For owner responsibilities, test selection and worked examples, see [architecture](docs/architecture.md), [verification](docs/verification.md) and [the agent handoff](docs/claude-gameplay-handoff.md). These are team defaults that Paul and Jon may revise together or in the relevant ticket.
