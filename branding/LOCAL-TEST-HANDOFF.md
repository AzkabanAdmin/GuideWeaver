# Reliability and UX build handoff: v1.4.1

Updated December 12, 2026 (America/Phoenix).

## State and boundaries

The local test build was `1.4.1-local.2`. On December 8, 2026, the user explicitly authorized pushing the completed changes to GitHub and CurseForge. It is being promoted to **v1.4.1** with the same behavior and updated release metadata. See [RELEASE-HANDOFF.md](RELEASE-HANDOFF.md) for publishing results. The previous local-only restriction is superseded by this authorization.

Runtime installation: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GuideWeaver`.
This is a copied installation, not a junction to the repository. Runtime files must be copied again after subsequent code changes. The installation manifest under `dist/local-install-manifest.json` records the last verified copy and backup archive.

## December 11 local changes: manual checkoffs and smoother refreshes

The earlier December 11 work shipped as version 1.4.2; the dismissal/layout follow-up shipped as 1.4.3 on December 12. See [RELEASE-HANDOFF.md](RELEASE-HANDOFF.md) for verified publication results.

The latest dismissal/layout follow-up is packaged as **1.4.3**, with publication authorized December 12. See RELEASE-HANDOFF.md for results. Bright × controls use 18px drawn strokes, a 26px click target and coral hover feedback; action/title spacing reserves room for them. They show a native Dismiss / Keep warning for quest, class-chain, dungeon, bridge, saved-return and optional-flight-path suggestions. Dismissal removes queued work and persists; Restore is under **Dismissed / Not added**. Class chains save one deduped group (up to 64 quest IDs; bounded label) with numeric member aliases in the existing ignoredQuests map. Restore from any member clears the group. Old boolean choices still work. Dismissing required Bridge preparation prevents automatic advancement rather than pretending the prerequisite is satisfied. Dismissing optional cleanup never abandons a quest.

Copied Core.lua, Injector.lua and Reliability.lua into the Forever installation above and verified all three SHA-256 hashes against the repository. Installed files matched commit `4468fad` before copying; that commit is the rollback source for these files. No SavedVariables or upstream addon files were changed.

Help now uses a **blue ? with a 16px click target**, at the top right of the actual quest paragraph. Synthesis attaches help metadata to the action instead of appending a yellow standalone row. Merged hubs and authored substeps retain their own references. V1/V2 font-layout hooks reserve 18px and restore native dimensions when a row is reused. Hover still shows locations first, then the reason/payoff/chain; click opens Chain & Loot. Unknown locations stay explicit. In-game placement remains to verify after `/reload`.

The overlapping boxes in the saved-return screenshot correspond to expandable child controls that were not reset on every row path. Every acquired row now resets those controls, pills, handlers and height. Saved-return notices wrap to measured height, and title widths account for visible actions and the ×.

- Checking an unfinished woven quest action now saves Ignore for that quest on the character. Its dependent woven chains stay suppressed until Restore. Shared hub checkoffs leave unrelated quests alone. A brief chat note shows the chain payoff when available and where to restore it. Explicit detours pause if one of their quests is ignored.
- The earlier unchanged-route comparison still reparsed and replanned the entire guide, and each automatic cache reset discarded dungeon/class catalogs. It reduced visible reloads without removing the costly computation. That preflight/comparison path has been removed.
- Quest, step, inventory, level and index-readiness events now coalesce into cached live-flag/status updates. They do not parse guides, traverse chains, reset catalogs, synthesize steps, rebuild drawers or reload RXP. Existing woven progress remains native. Newly discovered opportunities wait for zoning, taxi entry, a guide load or explicit Refresh. The drawer header shows pending discovery. Item-info and combat-end events only update cached status.
- Automatic major events reuse populated static catalogs and reload once, after quest conversations/combat. Explicit Refresh can rebuild indexes. Repeated login resets at 2/6/15 seconds are gone. RXP's quest-log preview calls bypass GuideWeaver discovery, including previews made within LoadGuide; only its actual loaded guide is augmented.
- Reward-index work is capped at 100 entries per tick with a 1.5ms elapsed-work target checked between entries. A single slow query can exceed that target. Work pauses during combat and outside a five-second major guide-load window unless on taxi flight. Index completion queues lightweight status, not another full scan.
- All **121 offline suites pass**. New cases reproduce Gathering the Cure independently of Aquatic Form, grouped dismissal/Restore, stacked excursion preservation, modal snapshots, fresh/recycled saved-return rows, blue-help anchors/spacing, authored substeps, dungeon queues and Bridge requirements. The **100 routine events / 5,000 steps** fixture still produces **one light refresh and zero heavy rebuilds**. This does not establish in-game frame smoothness.
- Latest follow-up runtime files: Core.lua, Injector.lua, ChapterBridge.lua, DungeonPrep.lua, ExcursionManager.lua, Reliability.lua, Settings.lua, StepSynthesizer.lua, UI.lua and WorthEvaluator.lua. Their rollback source is `bcdc870`; compare SHA-256 hashes after copying into the installation above.
- In game: `/reload`, turn in several quests in one zone, loot items and advance guide steps. `/gw diagnose` should show light updates without additional full loads. Take a taxi or change zones and expect one full route update. Check Ignore/Restore and the question-icon hover. If stutter persists, capture diagnostics before another Refresh; counts and last durations now distinguish the two paths.

## Previous feedback: automatic scans and clearer controls

Build **1.4.1-local.2** adds the December 8 scan/attention/header cleanup:

- Login used to scan as soon as modules existed, while later asynchronous data could be missing. Quest events only watched already-known candidates. Reward-index completion only reloaded reports containing certain skips. Empty pointer tables could be marked permanently indexed. These are observed code gaps; reproducing the exact user's login still requires in-game testing.
- Automatic scan requests now coalesce for 0.6 seconds, invalidate stale quest/evaluation caches, and reuse the existing guide-safe/combat-safe reload queue. Changes include all quest accept/remove/turn-in events, quest-log membership or ready-to-turn-in status changes, actual guide-step changes, entering the world and zone changes. Level changes and starter-item inventory checks remain active.
- Readiness passes at 2, 6 and 15 seconds after integration activation refresh quest/template/reward indexes. Background index completion always requests a fresh evaluation. Empty indexes remain retryable. A 15-second heartbeat checks the live quest log and a movement threshold of 250 **world yards**, without repeatedly rebuilding while stationary. It also retries an index that has not started/finished receiving data. This is estimated routing, not terrain/pathfinding.
- Needs Your Call now contains current-route blockers and explicit approval requests. Far optional and next-chapter opportunities are collapsed under Optional Detours. The summary and badge use the same classification as the visible attention section.
- Every Guide candidate/attention card has **Review** and **Ignore**; ignored cards have **Restore**. Review expands the missing requirement, reason, plan and consequences. Approval or an explicit detour action appears within the expanded card when applicable. Unverified actions cannot be forced from the card. Copy is available through `/gw diagnose`, not normal quest actions.
- Ignore is per character, removes that quest's added steps, and never abandons the quest. Saved ignored/dismissed choices remain visible in collapsed **Ignored / Not added**, even after changing guides, so they can be restored. A required quest can remain unavailable if you choose to ignore its prerequisites.
- The drawer is 360 pixels wide. Tabs occupy the first row with a labeled **Close** button; a separate row holds **Hide added steps / Show added steps** and **Settings**, with larger text and click targets. Hiding additions keeps RestedXP visible and retains the existing saved-position restoration logic. The Refresh tooltip explains automatic checks and the last check reason.
- Saved-return review only offers Resume when a recovery anchor/action exists. An obsolete woven-step anchor is retained for explicit review, and Dismiss clears stale saved progress instead of causing the same notice to immediately return.

### Historical December 8 acceptance checks (superseded refresh cadence)

1. `/reload` and wait about 16 seconds without pressing Refresh. Confirm required catch-up and Bridge results populate naturally. Note whether data appears during the readiness passes.
2. Complete a quest objective while remaining in the same guide. A nearby completed hand-in should be reconsidered automatically. Accept or turn in an otherwise untracked prerequisite and verify the related route updates.
3. Walk along the route or enter a new zone. Check that new nearby work updates without flickering/reloading continuously while standing still, and that current native/woven progress stays intact. Check combat deferral.
4. Ignore an unresolved quest and a far quest. Confirm attention count decreases, Ignore persists through `/reload`, and Restore under Ignored / Not added reverses the choice, including after a guide switch.
5. Review several card types. Confirm reasons are readable and actions explain their purpose. Optional detours should not look like current-guide requirements.
6. Hide added steps, verify RestedXP remains visible, then Show added steps. Verify unfinished woven progress returns. Check readable Settings/Close and drawer docking at the user's UI scale.

## Behavior changes

- Quest-start items must be in the player's bags before a generated accept stage can run. This includes single-boss drops such as The Unsent Letter. Authored templates, Force, excursions, and bridges use the same guard. NPC/object alternatives remain usable. Obtaining a previously missing starter item triggers a targeted recheck.
- The dungeon checklist distinguishes **Waiting for quest-start item** from **Ready**.
- The first route insertion is costed from the player's actual map position when available. Catch-up can be placed and focused before the original first step, rather than arriving at the city and backtracking to the pickup.
- Completed quests still in the live quest log are recovered as turn-ins when nearby or along the route, with a default maximum estimated extra detour of 400 yards. Distant turn-ins remain held. The live quest log takes precedence over stale provider completion flags. Recovery does not reaccept these quests or duplicate an existing stock turn-in.
- Bridge now prepares required quests plus nearby/along-departure completed turn-ins, then advances to the selected chapter. Other quests stay in the log. Unfinished bonus quests, distant completed turn-ins, and guide-mentioned flight paths require explicit opt-in through **Optional Extras**. There is no abandonment step and no Drop All action in this workflow. Individual quest cleanup is a separate, collapsed review.
- Bridge refuses to start or advance when required preparation cannot be verified. Its preview explains the missing requirement instead of presenting a large skipped-step count as the main instruction.
- Shared prerequisites are only reserved after a complete valid chain is committed. Failed synthesis cannot leave half a chain inserted. Missing objectives, missing data, missing items, and unsafe placements produce reportable issues rather than silently disappearing.
- Expanded cards show the dependent guide quest, missing chain, plan, and reason. Warnings no longer imply that choosing not to do a chain permanently forfeits its rewards.
- Added `/gw diagnose`, `/gw resume`, `/gw resume confirm`, and `/gw discard`. Diagnose opens selectable copy text; nothing is sent externally. Reports exclude player name, realm, chat, and full SavedVariables dumps and limit displayed target/quest records.
- Additional authored completion substeps receive unique stable IDs. Old overlapping IDs require explicit recovery review. Merged hub cards preserve constituent identities. Saved synthetic progress retains an original-step anchor; guide switches pause detours, and stale delayed jumps/reloads are ignored.
- Stock Preview remembers the unfinished woven step. Exact anchors or a unique source signature restore automatically; position-only recovery requires confirmation. A new bridge cannot overwrite an existing excursion.

## What was verified

- **89 offline Lua suites passed**: the original feature coverage plus 56 additional reliability/feedback/UX suites. One original bridge assertion was updated to require the deliberately changed default (no automatic abandonment or flight-path chores).
- Checked actual installed RestedXP parsing/progress source: native `.complete` uses `obj`; progress IDs are saved and matched by equality; GuideWeaver does not modify upstream addon files.
- Built `dist/GuideWeaver-v1.4.1-local.2.zip`. Verified the archive's TOC/runtime list and media exclusions separately from runtime tests.
- The source `.gitignore` edit was retained. `Dependent Addon Examples/` is also excluded through `.pkgmeta`.

Offline mocks do not establish in-game correctness, live route quality, or compatibility with every supported client. **In-game acceptance remains pending.** No testing actions were performed on the character or live quest log.

## In-game test checklist

After installing the release, run `/reload`, then `/gw status`. It should report **1.4.1**.

1. **Unsent Letter:** without item 2874 in bags, GuideWeaver must not insert instructions to accept it or travel to its dungeon drop. It should explain the missing item where relevant. An already accepted quest must still be usable. A bag copy of the item should allow recovery to be reconsidered.
2. **Entering a guide:** while outside the city, load a guide beginning in the city with a required pickup along the approach. Verify that pickup appears before arrival and is not skipped when RestedXP restores its original first-step focus. Check the waypoint in the world; route distances are estimates.
3. **Completed hand-ins:** retain a completed quest in the log that the new guide does not mention. If its hand-in is nearby/on the way, expect a turn-in-only woven step. A distant hand-in should not add a large detour. After actually handing it in, it should disappear from recovery.
4. **Bridge:** open `/gw bridge`. It should show the next chapter, required preparation, and completed hand-ins on the way. Start should generate those steps followed by the chapter transition. Other quests must stay in the log. Optional Extras should add only the explicitly included extras.
5. **Blocked bridge:** a required item-start quest without its item must produce a reviewable issue and prevent automatic transition. Cancelling should preserve the original guide and quest log.
6. **Progress:** start an excursion, stack a second chain, reload during it, use Hide / Show added steps, remove a stack member, and use `/gw return`. Check that the original return anchor is retained. If you change guides manually, the old detour should pause until explicitly resumed/discarded.
7. **Diagnostic/UI:** check expanded quest explanations and `/gw diagnose`. Ctrl+A / Ctrl+C should copy the report. Check text/scrolling in the real WoW UI; the offline UI mocks cannot verify layout.

If a route looks wrong, capture `/gw diagnose` before resetting or changing guides. Include what you expected and a screenshot of the relevant RestedXP/GuideWeaver steps. Do not reset SavedVariables just to hide a failure.

## Rollback

The pre-update installed addon is archived under `dist/local-backups/`; the exact archive used for this install appears in `dist/local-install-manifest.json`. Restore its addon files into the installed GuideWeaver folder and reload. The older TOC will not load the new Reliability.lua file. SavedVariables were not edited or deleted by the installation; if reverting after new progress has been saved, manually verify the original guide step.

## Next AI handoff

Read this file and `branding/PREREQUISITE-RELIABILITY-PLAN.md`. Preserve all uncommitted work and the user's `.gitignore` edit. Zygor remains deferred. Keep the focus on feasible prerequisite recovery, sensible routing, completed turn-ins, and a clear bridge flow with RestedXP + Questie and optional Forever Dungeon Journal. Reproduce new failures as small anonymized regression fixtures. Run `scripts/run-tests.ps1`, build the local archive, and compare installed runtime hashes after copying changes. The user authorized v1.4.1 publication on December 8. Future releases still require their authorization; do not interpret this as blanket permission to publish later changes.
