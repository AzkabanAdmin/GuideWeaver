# GuideWeaver v1.4.2

Released December 11, 2026.

## Lighter updates during play

- Quest, step, inventory and level changes now update cached quest status without reparsing guides, replanning routes or rebuilding the drawer.
- Full route discovery happens on login, zoning, taxi flight, guide changes or manual Refresh. Existing woven steps continue tracking progress through RestedXP; newly discovered opportunities wait for one of those full updates.
- Removed the full-plan comparison from routine refreshes and stopped repeatedly clearing populated dungeon/class catalogs during automatic updates.
- RestedXP quest-log previews no longer trigger GuideWeaver discovery. Full updates wait until quest conversations and combat finish.
- Background reward indexing uses smaller, timed slices and pauses outside guide-load windows or taxi flight, and during combat. Diagnostics now show light/full refresh counts and elapsed timings.

## Manual checkoffs stay dismissed

- Manually checking off an unfinished woven quest action now saves Ignore for that character, so automatic updates do not keep adding it back.
- Shared hub checkoffs affect only the clicked quest. Dependent chains stay suppressed until Restore; explicit detours pause when one of their quests is ignored.
- A brief chat note shows the chain payoff when available and where to restore the quest. Ignoring does not abandon quests.

## Compact explanations with locations

- A small question-mark icon replaces the long woven explanation line. Hover shows planned pickup, objective and turn-in locations first, with NPC/target names, zones and coordinates where known.
- The tooltip also explains why the quest was woven, its route decision, payoff and chain preview. Click the icon to open Chain & Loot.
- Shared hubs retain a separate icon for each distinct chain. Authored guide coordinates are used when available; unknown locations are labeled explicitly.
- Optional completed turn-ins without a known location no longer inflate Needs Your Call.

Validation: all 113 offline suites pass. A 100-event burst against a 5,000-step guide performs one light update and zero full parses, plans, reloads or catalog rebuilds. In-game frame pacing and icon placement still need verification.
