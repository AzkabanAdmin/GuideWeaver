# GuideWeaver v1.4.3

Released December 12, 2026.

## Dismiss suggestions with confidence

- Added consistent dismiss controls for class chains, quests, dungeon prep, bridges, saved returns and optional flight-path suggestions. Each shows a Dismiss / Keep warning before changing your choices.
- Replaced the tiny dismiss glyph with a larger, brighter drawn cross, a 26px click target and coral hover feedback. Nearby actions and titles leave room for it.
- Class chains such as Gathering the Cure can now be dismissed, stay hidden after rescans and restore together under Dismissed / Not added. Unrelated class chains remain available.
- Dismissal removes queued work without abandoning quests or modifying original RestedXP instructions. Required Bridge preparation remains a prerequisite for automatic chapter advancement.

## Clearer contextual help and cleaner rows

- Replaced the standalone yellow question-mark row with a GuideWeaver-blue help mark at the top right of the quest paragraph it explains.
- Hover still shows pickup, objective and turn-in locations, the weave reason, payoff and chain preview. Click to open Chain & Loot.
- Merged hubs and authored completion substeps keep help attached to the correct quest. Native layout reserves text space and restores it when rows are reused.
- Fixed leftover expandable controls appearing as empty boxes in saved-return rows. Notices wrap and size to their text, and row controls reset before reuse.
- Routine quest-status updates remain lightweight; these UI changes do not restore full routing on minor events.

Validation: all 121 offline suites pass, including class-chain dismissal/Restore, saved-return row cleanup, help spacing and the existing performance checks. Final visual placement and frame pacing still need in-game verification.
