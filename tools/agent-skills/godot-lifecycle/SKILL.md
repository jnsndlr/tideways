---
name: godot-lifecycle
description: Review or test Godot ownership, async loading, shutdown, resource lifetime and failure recovery. Use for lifecycle changes, not general gameplay tuning.
---
# godot lifecycle


Find the pinned engine and check its API documentation. Trace the owner of each node, resource, worker, cancellation request and completion callback from creation through disposal. Distinguish process-wide caches from scene state. Keep rules runnable without imported art where supported.

For every asynchronous stage, identify what can block, which thread touches the scene tree, who joins workers and what happens if the owner disappears. Look for deferred results targeting a replaced scene, reference cycles, shared mutable resources, and a main-thread join waiting on main-thread work.

Exercise normal completion, failure then retry, return to menu and quit in separate runs. Prove the intended stage was entered before interruption. Bound the wait and inspect logs even on zero exit. Repeat load/unload across distinct content, then revisit it. Compare retained objects and renderer allocations after cleanup against a warmed baseline. Distinguish bounded caches from steady growth.

State the violated ownership rule and smallest failing test. Preserve existing visible output and public behavior. Avoid introducing a new global manager to hide missing ownership.
