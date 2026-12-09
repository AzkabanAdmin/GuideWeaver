# GuideWeaver v1.4.1

Released December 8, 2026.

## Safer prerequisite recovery and routing

- Quest-start items must be in your bags before GuideWeaver adds an accept step. Boss drops such as The Unsent Letter no longer send you to accept a quest without its item.
- Route planning considers your current location, including pickups along the approach to the first guide step, to reduce unnecessary backtracking.
- Nearby or on-route completed quests still in your quest log can be woven in as turn-ins before you leave the area. Distant hand-ins remain held, and existing guide turn-ins are not duplicated.
- Quest-log state takes priority over stale guide completion flags. Shared prerequisites and generated steps are validated before a chain is added; incomplete or unsafe chains explain why they could not be woven.

## A clearer chapter bridge

- Bridge prepares required next-chapter quests and nearby completed hand-ins before changing chapters.
- Other quests remain in your log. Optional unfinished work, distant hand-ins and flight-path chores require opt-in through Optional Extras.
- Missing requirements stop the transition and appear for review. Bridge no longer automatically abandons quests or offers Drop All.

## Automatic updates and simpler controls

- Added automatic rechecks as login data becomes ready, after quest-log and guide-step changes, on zone changes and while traveling. Background quest-index completion also triggers a refresh.
- Repeated refresh requests are combined, unchanged quest-log/progress events avoid unnecessary rebuilds, and guide reloads wait until combat ends.
- Attention cards now use Review and Ignore. Restore brings back ignored choices, including after changing guides. Ignoring never abandons a quest.
- Optional detours and next-chapter opportunities have a separate collapsed section. Attention counts match the items shown for review.
- Stock is now Hide added steps / Show added steps. Settings and Close have larger, readable labels, and the drawer has more room for quest information.
- Expanded cards explain the missing requirement, planned action and reason. Copy diagnostics is available through /gw diagnose instead of normal quest-card buttons.

## Saved progress and troubleshooting

- Improved saved-step identities and return anchors for woven steps, merged hubs and excursions. Guide changes pause saved detours for explicit review instead of silently resuming them.
- Hide/show additions preserves the unfinished woven position. Ambiguous old progress requires review before returning.
- Added /gw diagnose, /gw resume, /gw resume confirm and /gw discard for inspecting or resolving saved-return issues.
- Validated with 89 offline test suites. Route distances remain estimates and depend on the installed guides and quest data.
