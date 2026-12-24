---
name: godot-performance
description: Profile Godot CPU, GPU, memory, loading or frame pacing on a target device. Use for measured optimization work, not generic code style or gameplay balance.
---
# godot performance


Record engine pin, renderer, export mode, device, thermal conditions, viewport, refresh, frame cap, physics rate, interpolation, seed and camera. Read the project's budget and units. Keep clocks, simulation and visual quality fixed for the baseline. Never adopt a generic tick rate or change the engine to simplify comparison.

Run matched release builds in alternating order after warmup. Separate cold launch from steady state. Collect frame intervals and counts missing each display deadline, median and p95/p99 with sample counts. Use a fixed view to isolate work and real motion to confirm it. Distinguish CPU work, GPU passes, synchronization and presentation waits. Do not add overlapping CPU and GPU durations. For loading, separate active work from time between batches. For memory, measure retained allocations after repeated scene exits.

Instrument the largest measured contributor. Change one thing and include upload, invalidation and bookkeeping costs. Confirm the effect exceeds run-to-run variation without instrumentation. Report conflicting results and missing hardware evidence. Recheck representative motion, occlusion, highlights, shadows and simulation outcomes. Reject a faster result that silently drops required content or changes timing.
