# GuideWeaver project status

Keep this file under 250 words. Merge stale entries when updating it; detailed architecture and release instructions live in DEVELOPMENT.md.

## Status

Manual checkoffs of woven quest actions persist as per-character Ignore choices. Shared hubs affect only the clicked quest; dependent chains stay hidden until Restore. A skipped explicit detour pauses for review.

Small 12px question icons show pickup/objective/turn-in locations, NPCs, zones and coordinates first, then the weave reason, payoff and chain preview. Clicking opens Chain & Loot. Unknown locations are explicit; authored coordinates take priority over inherited route points. Shared hubs retain one icon per distinct chain.

Automatic scans settle for 0.8 seconds after the latest event and wait for quest conversations to close. Unchanged plans preserve the live RXP window and progress; reload-generated saves do not trigger another scan. Local runtime remains version 1.4.1; these changes are not a published release.

## Open verification

- Verify Journey to Stonetalon Peak (#1056) in WoW, including switching from an already completed guide to the current guide.
- Verify manual checkoff, Restore, rapid turn-ins and woven-note hover/click in game. Offline checks cannot establish visual smoothness or live route quality.

## Change log

- 2026-12-11: Persistent manual skips, quieter updates and compact hover icons with locations and reasons. All 105 offline suites pass, including authored location fallback, chain links, pooled-row reuse, shared hubs, Restore, burst settling and reload-loop prevention. In-game verification remains open.
- 2026-12-08: Optional completed turn-ins without locations no longer inflate Needs Your Call. Recovery tries installed guide coordinates when Questie has none.
