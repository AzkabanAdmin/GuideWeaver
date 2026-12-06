# RXP Best Quest

**RXP Best Quest** (`RXPBestQuest`) is an ultra-minimal, non-invasive sidecar addon for **RestedXP Guides** (`RXPGuides`) and **Questie** (`Questie` / `QuestieDB`) across WoW Forever, Classic Era, Anniversary/TBC, and Classic Progression.

When switching guides mid-character, jumping into a dungeon, or skipping chapters, guides frequently assume you completed prerequisites from earlier chapters. **RXP Best Quest** scans your loaded guide (and upcoming `#next` chapters) ahead of time, evaluates whether missing quests/chains are **worth your time**, and dynamically weaves `accept` → `complete` → `turnin` steps onto hubs and camps you already pass—without ever modifying upstream addon files.

## Key Features

- **100% Pure Sidecar ("Do No Harm" Design)**: Zero modifications to `RXPGuides` or `Questie`, `xpcall` fault-isolated hooks, and 1-click **Stock Preview** to compare unmodified RXP vs. woven steps live.
- **Minimal Pop-Out Side Tab**: Tucks a tiny `~28–48px` tab flush onto the corner of your RXP Guide Window. Click to slide out a slim `276px` side drawer (`Guide` & `Dungeons` tabs), Alt-Click to toggle **Stock Preview**, or Right-Click to 1-click skip any woven quest.
- **Teleport, Terrain & 20/20 Quest Log Guards**:
  - **Hearthstone / Flight / Boat Guard**: Never mistakes quests sitting underneath a `.hs` or `.fly` line for a 0-yard detour.
  - **Cross-Zone Terrain Awareness**: Penalizes straight-line shortcuts across mountain borders between zones.
  - **Quest Log Capacity Protection**: Simulates your 20/25 Quest Log across the chapter so woven quests never block main-guide pickups.
  - **Party Sync Awareness**: Automatically relaxes solo outdoor Elite filters when grouped (`2+` party) and boosts chains your party members are already on.
- **Dungeon Pre-Quest Ready Check (`/rxpbq dungeons`)**: Audits Classic & custom Forever dungeons near your level, highlights missing outdoor pre-chains + Rare/Epic payoffs, and lets you 1-click **Queue** them so they weave automatically whenever your leveling route passes nearby.
- **End-of-Chain Payoff Scanner & Far-Chain Alerts**: Traces up to 10 hops ahead across `QuestieDB` and RXP `ItemUpgrades`—rescuing high-payoff chains and alerting (`RECOMMENDED_SKIP`) when a far skip forfeits a major chain, Dungeon quest, or Rare/Epic upgrade.

## Commands

- `/rxpbq` — Toggle the slim **Pop-Out Side Drawer** beside RXP (`Guide` | `Dungeons`).
- `/rxpbq dungeons` — Open directly to the **Dungeon Pre-Quest Ready Check** tab.
- `/rxpbq stock` — Toggle **Stock Preview** (compare unmodified RXP vs. woven steps).
- `/rxpbq config` — Open **Settings** in Blizzard AddOn Options.
- `/rxpbq reload` — Re-evaluate and reload the active guide immediately.

## Local Development & Multi-Computer Setup

Run `./scripts/link-addon.ps1` in PowerShell to create a directory junction from your WoW `Interface\AddOns\RXPBestQuest` folder to this repository, then `/reload` in-game. Run `./scripts/run-tests.ps1` to execute the offline test suite.

See [DEVELOPMENT.md](DEVELOPMENT.md) for the multi-computer setup guide, module architecture map, and CurseForge/Wago publishing instructions.
