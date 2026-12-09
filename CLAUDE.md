# GuideWeaver project status

Keep this file under 250 words. Merge stale entries when updating it; detailed architecture and release instructions live in DEVELOPMENT.md.

## Status

Completed quest recovery checks quests still in the live quest log against turn-ins ahead in the selected guide. Selecting an older guide can therefore trigger catch-up checks.

## Open verification

- Verify Journey to Stonetalon Peak (#1056) in WoW, including switching from an already completed guide to the current guide.
- Local regression cases cover missing finisher data and installed guide coordinate fallback. They do not establish which data source failed for the screenshot's character.

## Change log

- 2026-12-08: Missing locations for optional completed turn-ins no longer inflate Needs Your Call. Cards explicitly explain the quest is complete in the log and may need manual turn-in. Recovery tries installed turn-in coordinates when Questie has none. All 91 offline suites pass; in-game verification remains open.
