# GuideWeaver project status

Keep this file under 250 words. Merge stale entries when updating it; detailed architecture and release instructions live in DEVELOPMENT.md.

## Status

Manual quest checkoffs persist as character Ignore choices. Shared hubs affect only the clicked quest; dependent chains stay hidden until Restore. Explicit detours pause on Ignore.

Small 12px question icons show pickup/objective/turn-in locations, NPCs, zones and coordinates first, then the weave reason, payoff and chain preview. Clicking opens Chain & Loot. Unknown locations are explicit; authored coordinates take priority over inherited route points. Shared hubs retain one icon per distinct chain.

Routine quest, step, bag and level events refresh cached quest flags and the status header. Discovery/rerouting waits for login, zoning, flight, guide loads or explicit Refresh. RXP quest-log previews bypass augmentation. Populated catalogs persist. Background indexing uses 100-entry/1.5ms target slices within five-second load windows or taxi flight, pausing in combat. Diagnostics include light/full counts and timings. Version 1.4.2 published; CurseForge upload accepted. See RELEASE-HANDOFF.md.

## Open verification

- Verify Journey to Stonetalon Peak (#1056) in WoW, including switching from an already completed guide to the current guide.
- Verify rapid turn-ins, movement, zoning/flight and question-icon placement in game. Capture `/gw diagnose` if stutter persists; offline tests cannot establish frame smoothness.

## Change log

- 2026-12-11: Split light status updates from major-event discovery. All 113 offline suites pass. A 100-event burst against 5,000 steps performs one light refresh and zero full parses/plans/reloads/catalog rebuilds.
- 2026-12-08: Optional completed turn-ins without locations no longer inflate Needs Your Call. Recovery tries installed guide coordinates when Questie has none.
