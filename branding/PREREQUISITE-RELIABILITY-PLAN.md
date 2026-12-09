# GuideWeaver: prerequisite reliability and clearer recommendations

Date: December 7, 2026 (America/Phoenix)
Status: Implemented in local build 1.4.1-local.2 and promoted to v1.4.1 for the user-authorized December 8 release. See [LOCAL-TEST-HANDOFF.md](LOCAL-TEST-HANDOFF.md) for current changes, feedback, validation, installation, and testing. See RELEASE-HANDOFF.md for publishing results.

## Product direction

Make GuideWeaver more dependable at its core job: recovering missing prerequisites when a player joins a RestedXP guide partway through, changes guides, or outlevels a chapter.

Keep RestedXP and Questie as the core integrations, with Forever Dungeon Journal optional. Zygor support and a multi-provider router are deferred. Reuse the existing side drawer, quest expansion, and Chain & Loot window; avoid a new dashboard or a larger UI.

Success means the player can answer:

1. Which upcoming guide quest needs this prerequisite?
2. Has GuideWeaver actually added the necessary steps, or is something preventing recovery?
3. Why was this chain woven, held for a decision, or left alone?
4. Can I detour, reload, change guides, and return without losing my place?

## What exists and what inspection found

The current addon already has recursive OR/AND prerequisite resolution, lookahead, quest-log and travel guards, reasons on candidate cards, deterministic step IDs, stock preview, and saved excursion/bridge anchors. Extend these rather than replacing them.

| Finding | Evidence in current code | Interpretation |
| --- | --- | --- |
| Failed prerequisite resolution can disappear from the normal report | `ChainResolver:AnalyzeGuide` logs a failed resolution to debug and does not create a candidate | Confirmed visibility gap; absence from the drawer is not proof that prerequisites are satisfied |
| Failure detail can be lost between stages | Prerequisite task construction does not retain its failure reason; OR branches collapse failures into a generic result | Preserve where and why recovery stopped |
| Shared prerequisites are reserved before injection succeeds | `globallyPlannedQuests` is populated during candidate discovery, before route approval and synthesis | Risk to reproduce: rejection of one candidate may suppress recovery needed by another |
| Generation is committed task by task | Injector adds each task's generated steps independently and counts a chain if any steps were generated | Risk to reproduce: empty or failed generation could leave a partial required chain |
| Step IDs can collide across authored substeps | `0x40000000 + questId * 16 + stageOffset + subIdx`; the second authored complete step uses offset `2 + 1`, matching turn-in offset `3` | Confirmed arithmetic collision; test the resulting progress behavior before choosing the migration |
| Some recovery relies on position fallback and delayed jumps | Excursions use `anchorFallbackIdx` when an ID is absent; deferred `SetStep` calls need source-guide identity checks | Audit stale anchors and guide switches, rather than assuming exact return is guaranteed |
| Existing explanations are mostly free-form strings | `candidate.reason` appears in tooltips and expanded rows | Build on the current presentation with consistent evidence and outcomes |

These findings come from source inspection. Runtime consequences of the suspected failure paths still require focused reproduction. The existing 33 offline suites passed during the preceding assessment; this planning task did not rerun them or establish new in-game results.

## Priority 1: make prerequisite outcomes visible

### Player behavior

Place unresolved prerequisites for upcoming guide quests at the top of the existing **Needs Your Call** section. Keep optional breadcrumbs, loot detours, and other discretionary suggestions distinct from prerequisites that block a scheduled guide quest.

Use explicit outcomes:

- **Woven:** the required generated steps were validated and committed.
- **Needs your decision:** recovery is possible, but prompt mode, an override, or an existing route/value rule is holding it.
- **Cannot build safely:** missing data, unresolved prerequisite branch, depth/cycle limit, no safe placement, or generation failure prevents recovery.
- **Already covered:** completed, in the quest log where appropriate, or scheduled early enough in the guide. Keep this detail available in diagnostics rather than adding routine drawer rows.

Only call something a blocker when the prerequisite relationship and upcoming target are established. Missing database information should say **Could not verify prerequisites**, not invent a missing chain. Wrong-class and otherwise irrelevant targets stay out of normal alerts.

### Implementation

- Extend `addon.lastReport` with analysis issues alongside successful candidates. Preserve the existing candidate fields and decisions initially.
- Carry a stable reason code plus the relevant target quest, blocking quest, upcoming guide/step, and failing analysis stage through resolution, route planning, and synthesis.
- Retain OR-branch failure summaries. A failed alternative must not hide a viable alternative or imply that every alternative must be completed.
- Preserve dependency evidence: which target needs which quest, including intermediate links for indirect prerequisites. Keep this separate from reward-based follow-ups.
- Scope reports to the configured current/lookahead scan and explicitly disclose truncation. Do not perform an unbounded database scan to explain one failure.
- Update the existing drawer after normal rescans. Reuse current notification preferences and suppression; do not add repeated chat messages.

### Diagnostic capture

Add `/gw diagnose` to open a selectable text report in a small copy window. It must not send anything externally or flood chat.

Include addon/provider versions when available, current guide identity/progress, player level/class/race identifiers, relevant quest IDs and completion/log status, resolution paths, reason codes, route/depth settings, and active return-anchor state. Exclude player name, realm, account identifiers, chat, and full SavedVariables dumps. Cap output at 50 target records and 200 related quest records, with an omitted-count notice.

Use this report to turn real failures into small, anonymized regression fixtures. Each fixture records expected behavior, observed behavior, and the smallest necessary guide/quest data. Do not commit third-party guide libraries or raw player saves.

## Priority 2: recover complete, valid chains

Work from reproduced cases. Preserve existing scoring thresholds, lookahead limits, and user preferences until a failing test justifies a change.

- **Shared prerequisites:** discover each target's full dependency needs before final deduplication. Reserve shared work only after an accepted plan is validated; later targets must still receive the prerequisite if the first plan is rejected. Successful shared work is inserted once and attributed to all dependent targets.
- **Complete chain generation:** stage a candidate's generated steps in temporary tables. Validate that every necessary stage has a real quest action, valid placement, and resolved references before committing steps and quest-log occupancy. On failure, commit none of that candidate's new work and report the failure. Do not require stages already completed or covered by the stock guide.
- **Parser failures:** propagate failed compilation instead of treating partially built text-only steps as successful recovery. Keep fault isolation and preserve the stock guide on failure.
- **Unresolved data:** distinguish missing starter, missing objective, missing finisher, unknown quest, and maximum-depth/cycle failures. Use installed authored instructions where the existing safe fallback permits it; do not invent coordinates or increase all recursion limits as a blanket fix.
- **Dependency ordering:** validate OR alternatives, AND groups, shared ancestors, completed prerequisites, same-hub turn-ins before dependent pickups, and quest coverage before the actual deadline.
- **Hard constraints:** Force may override discretionary value/detour policy, but cannot manufacture missing data, allow partial compilation, break protected step relationships, or overfill the quest log. Apply the same hard validation to Auto, approval, and Force.

Acceptance: each relevant target produces either valid recovery or an explicit unresolved outcome. A recommendation is never labeled Woven merely because some steps were generated.

## Priority 3: explain recommendations in the existing UI

Add a compact explanation to expanded quest cards, reusing the current tooltip and `whyText` presentation:

| Label | Example |
| --- | --- |
| Needed for | Upcoming Quest B, current chapter, step 48 |
| Missing | Quest A must be turned in first |
| Plan | Pick up A at the next hub; finish and turn it in before B |
| Why this decision | About 600 yd estimated detour; held by your detour preference |
| If left unresolved | B remains unavailable until A is completed |

Show future chapter names for lookahead targets and all dependent targets when a prerequisite is shared. Clicking the affected target uses the existing Chain & Loot inspector; do not add a second chain viewer.

For optional quests, explain the opportunity rather than claiming they block progression. For uncertainty, explain the missing evidence. Distances remain estimates, not precise travel times. Never imply that skipping a prerequisite permanently forfeits rewards unless the data establishes a lockout.

Generate display copy from structured facts/reason codes, rather than parsing old reason strings. Keep technical IDs and internal scoring details in diagnostics. Retain the full existing reason as a fallback during migration.

Acceptance: a player can identify the target, missing requirement, decision, and available action without enabling debug logging.

## Priority 4: preserve the player's place

### Stable identity and compatibility

- Resolve generated step-ID collisions with distinct, deterministic identities for quest, stage, authored substep, and execution context where the same stage can coexist. Confirm the numeric range supported by RestedXP before finalizing allocation.
- Preserve existing unambiguous progress IDs where practical. Version any changed saved identity mapping and test old v1.4.0 excursion/bridge states explicitly.
- Use one small anchor helper for excursions, bridges, cancellations, and stock-preview transitions. Store source guide identity, original step ID, a lightweight original-step signature, fallback position, and return location.
- Resolve by matching source guide and original ID first; accept a unique matching signature if the ID changed. Treat position alone as approximate and require an explicit Resume confirmation. If no safe match exists, keep the current guide untouched and explain that exact return is unavailable.

### Lifecycle behavior

- Revalidate guide identity and a request-generation token before every delayed reload or step jump. Ignore stale callbacks after a guide change or cancellation.
- On manual guide changes, suspend the old detour. Do not apply its steps to the new guide or automatically switch the player back. When the source guide is reopened, offer Resume or Discard after checking its anchor.
- Stock preview removes augmentation while preserving recoverable detour state and uses the corresponding original guide step. Re-enabling weaving rebuilds remaining stages from current quest status.
- Stacking retains the first excursion's return anchor. Cancelling a stack member does not replace that anchor.
- A successfully completed bridge clears its source action after entering the target chapter; `/gw return` cannot resurrect a finished bridge.
- Combat deferral coalesces requests and revalidates the active guide after combat before applying the latest valid operation.

Acceptance: reload/cancel/stock mode restores the correct original step when it can be established, and never silently jumps to an unrelated step when it cannot.

## Delivery order and effort

| Slice | Deliverable | Estimated effort |
| --- | --- | ---: |
| 1. Visibility and reproduction | Structured issue reporting, diagnostic capture, fixtures reproducing the suspected chain failures | 6–10 hours |
| 2. Chain correctness | Shared-chain reservation, complete generation validation, failure propagation, and regression fixes | 8–14 hours |
| 3. Clear explanations | Target/dependency/decision copy in existing rows and inspector links | 3–5 hours |
| 4. Progress recovery | Step-ID fix/migration, shared anchors, stale callback handling, lifecycle coverage | 8–14 hours |
| 5. In-game verification and release preparation | Smoke tests, documentation, changelog, and package checks | 3–5 hours |
| **Total** | **Focused reliability work without another provider** | **28–48 hours** |

Estimates represent engineering effort, not AI runtime or credit consumption. Prioritize the ID-collision regression in slice 1; if it reproduces progress corruption, pull its minimal fix forward rather than waiting for slice 4. Do not expand scope merely to fill an estimate.

The smallest useful milestone is slices 1–2: **14–24 hours**, before final in-game release verification. That improves the core behavior and makes remaining failures diagnosable. Explanations and recovery follow in separate reviewable changes; do not bundle new cosmetic features or score retuning into these changes.

## Verification matrix

Retain all existing tests. Add behavioral regression cases, not assertions that simply mirror the implementation.

| Area | Required scenarios |
| --- | --- |
| Entry point | Fresh guide, mid-guide jump, current vs. next chapter, accept step behind current progress |
| Dependencies | OR with one valid branch, AND with one missing member, shared ancestor, cycle, depth limit, missing quest data, already completed prerequisite |
| Commit behavior | First shared target rejected and second accepted; first candidate fails compilation; repeated rescans; no partial steps or double reservation |
| Constraints | Quest log near capacity, same-hub ordering, protected `completewith` pairs, cross-zone/transit edges, Force with an unresolved hard constraint |
| Explanation | Blocking vs. optional vs. unverified; target attribution; estimated distance; no false permanent-reward-loss claim |
| Identity | Multiple authored complete steps plus turn-in, merged hub steps, distinct coexisting contexts, deterministic rebuilds, legacy saved IDs |
| Recovery | Reload during each quest stage, stack/remove/cancel, stock on/off, manual guide switch, changed or missing source step, stale delayed callback, combat deferral |
| Integrations | Journal installed and absent; reward tooltip/map links; delayed Questie startup; existing RestedXP functionality preserved |

Extend the offline harness to queue timer callbacks and simulate combat transitions; its current immediate-timer and always-out-of-combat mocks cannot prove stale-callback or combat-deferral behavior.

Before release, verify in WoW: one actual missed-prerequisite report, a shared-chain case, a stacked class excursion with reload/return, and a Chapter Bridge into the next guide. Record client/addon versions and observed results. A passing mock suite does not substitute for this check.

## Release and handoff boundaries

- No live addon changes, version bump, commit, push, or publication is part of this planning task.
- Use a new patch version for the first runtime release after checks pass; leave the published v1.4.0 tag intact.
- Keep this plan and reproduction records under `branding/`, already excluded from addon packaging.
- Retain the user's `.gitignore` edit. Keep `Dependent Addon Examples/` local; ensure it is also explicitly excluded from packaging during implementation as defense against accidental inclusion.
- Update the development and release handoff documents with completed slices, open cases, migration notes, and actual verification results.
- Before any publication, summarize behavior changes and known limitations. Do not claim all prerequisite failures or every client combination are covered.

## Next AI handoff

Read this file, DEVELOPMENT.md, and branding/RELEASE-HANDOFF.md. Zygor is deferred; focus on RestedXP + Questie with optional Forever Dungeon Journal. Begin with slice 1: reproduce the ID collision, shared-prerequisite rejection case, and partial-synthesis case before changing behavior. Preserve existing thresholds and settings. Carry explicit failure outcomes through the pipeline, keep fixes small, and preserve the user's uncommitted .gitignore change. Do not publish a release as part of investigation.
