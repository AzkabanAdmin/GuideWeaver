# RXP Best Quest

**RXP Best Quest** (`RXPBestQuest`) is a standalone, non-invasive companion addon for **RestedXP Guides** (`RXPGuides`) and **Questie** (`Questie` / `QuestieDB`) on WoW Forever & Classic Era.

When switching guides mid-character, starting a dungeon guide, or skipping chapters, guides frequently assume you have already completed prerequisites or picked up quests from earlier chapters. Instead of discovering a missing prerequisite only when you arrive at the quest giver, **RXP Best Quest** reads your loaded guide (and upcoming `#next` chapters) ahead of time, evaluates whether missing quests/chains are **worth your time** (XP vs. route detour), and dynamically weaves pickup, objective, and turn-in steps right into the spots along your route where you are already stopping nearby.

## Key Features

- **100% Standalone Sidecar**: Zero modifications to `RXPGuides`, `RXPReloaded Vanilla`, or `Questie`. Safe across upstream addon updates with `xpcall` fault-isolated hooks.
- **Ahead-of-Time Chain & Pickup Auditing**: Detects missing quest pickups, recursive `preQuestSingle` / `preQuestGroup` chains, cross-guide `#optional` turn-ins, and zero-detour breadcrumbs—plus configurable `#next` chapter lookahead.
- **"Worth It" Evaluator & End-of-Chain Payoff Scanner**: Traces full multi-hop downstream chains across `QuestieDB` and RXP `ItemUpgrades` (cumulative XP, Dungeon finales, Rare/Epic gear, stat upgrades, bags, and spells) so high-reward chains aren't dismissed prematurely.
- **"Important, But Far" (`RECOMMENDED_SKIP`) Alerts**: If a prerequisite is genuinely far or cross-continent yet skipping it forfeits a major follow-up chain, Dungeon quest, or Rare/upgrade item ahead, you get a clear amber alert on the RXP pill, an inline heads-up note on that step, and 1-click **Force Inject** / **Dismiss** in `/rxpbq`.
- **Dynamic Programming Route Weaver**: Splits and inserts `accept` → `complete` → `turnin` sub-steps onto existing hubs and mob camps along your guide's path while preserving causal order, `#label` jumps, and saved `stepId` progress across `/reload`.
- **Authored Step Reuse + QuestieDB Synthesis**: Reuses RXP's own hand-written steps when an earlier guide covers a prerequisite, and synthesizes native RXP steps from `QuestieDB` when not.

## Commands

- `/rxpbq` — Open the **Chain Inspector** to view injected/skipped chains, XP, detour distance, and Force/Ignore overrides.
- `/rxpbq config` — Open the **Settings** panel (Auto-Inject vs. Prompt mode, Lookahead chapters, Optional Turn-Ins, Breadcrumbs, and Worth/Detour sliders).
- `/rxpbq reload` — Re-evaluate and reload the active guide immediately.

## Local Development & Multi-Computer Setup

Run `./scripts/link-addon.ps1` in PowerShell to create a directory junction from your WoW `Interface\AddOns\RXPBestQuest` folder to this repository, then `/reload` in-game. Run `./scripts/run-tests.ps1` to execute the offline test suite.

See [DEVELOPMENT.md](DEVELOPMENT.md) for the full multi-computer setup guide, module architecture map, and RXP/Questie integration notes.
