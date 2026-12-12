# GuideWeaver project status

Keep this file under 250 words. Merge stale entries when updating it; detailed architecture and release instructions live in DEVELOPMENT.md.

## Status

Suggestions have a bright, drawn × with a 26px click target and native confirmation warning. The cross uses 18px strokes rather than a tiny font glyph; hover turns it coral. Dismissals persist per character across class chains, quests, dungeon prep, bridges and optional flight paths. Restore is under Dismissed / Not added. Class groups restore together; legacy boolean choices remain supported. Quests and original RXP instructions stay intact.

Blue ? help attaches to each actual quest paragraph at its top right, including merged hubs and authored substeps. Native V1/V2 layout reserves text space; no standalone yellow row remains. Hover explains locations/reasons; click opens Chain & Loot. Drawer rows reset every child control before reuse; saved notices wrap and size to their text.

Routine events remain lightweight; discovery waits for major events or explicit Refresh. Version 1.4.3 includes the dismissal/layout follow-ups; publication authorized December 12. See RELEASE-HANDOFF.md for results.

## Open verification

- Verify Journey to Stonetalon Peak (#1056) in WoW, including switching from an already completed guide to the current guide.
- Verify × warnings, blue-help placement, saved-return layout and frame pacing in game. Capture `/gw diagnose` if stutter persists.

## Change log

- 2026-12-11: All 121 offline suites pass, including Cure Poison dismissal independent of Aquatic Form, grouped Restore, reused/fresh notice rows and blue-help spacing. The 100-event/5,000-step fixture still performs zero heavy rebuilds.
