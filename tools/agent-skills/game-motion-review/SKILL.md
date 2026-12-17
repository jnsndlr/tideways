---
name: game-motion-review
description: Review captured in-game motion for visual defects during turns, pans, lighting changes or transitions. Use for clips and matched renders, not for logic-only checks.
---
# game motion review


Align reference and candidate by game event, camera, viewport, settings and lighting. Check real rendered frames before, during and after the event at normal speed, then step through the suspicious interval. If only stills are available, report what is visible and what motion would resolve the uncertainty.

Use an overhead view for swept space and a low oblique view for wheel contact, floating, clipping and occlusion. Check both travel directions, the longest articulated body, occupied lanes, corner edges, guide markings and shadows. For camera artifacts compare a stationary view with a pan and a stop. Inspect seams at light and material boundaries.

Follow both actors through separation. If one disappears, trace its identity and route endpoint before attributing the gap to occlusion. A contact scan can miss a pair when one actor leaves the scene between samples.

Record timestamp, actor and location, reproducible camera setup and actual evidence for each finding. Separate observation from suspected cause. Retain comparable clips. Report simulation checks and owner visual approval independently. Approval applies only to the specific version and scope reviewed.
