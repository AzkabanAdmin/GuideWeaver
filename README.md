# <img src="branding/guideweaver-curseforge-logo.png" width="48" height="48" align="left" alt="GuideWeaver Logo" /> GuideWeaver (for RestedXP & Questie)

**GuideWeaver** (`GuideWeaver`) is an ultra-minimal, non-invasive sidecar addon for **RestedXP Guides** (`RXPGuides`) and **Questie** (`Questie` / `QuestieDB`) across WoW Forever, Classic Era, Anniversary/TBC, and Classic Progression *(with multi-guide architecture ready for Zygor expansion)*.

Whether you outlevel a chapter after running dungeons with friends, hit Level 10 and want your Class Quest immediately, or jump into a new guide mid-character, guides frequently assume you completed prerequisites from earlier chapters. **GuideWeaver** scans your active guide and upcoming `#next` chapters ahead of time, evaluates what is genuinely **worth your time**, and dynamically weaves missing chains or clean **Chapter Bridges** right into your route—without ever altering upstream guide files.

## Core Pillars

- **Outleveled Chapter Wrap-Up & Bridge (`/gw bridge`)**: Outleveled `"25-27"` at Level 28? GuideWeaver walks ahead to find your level-appropriate chapter (`"28-30"`) and builds a compact **Interim Bridge Guide** that:
  1. Flags dead-end filler quests in your Quest Log that are **Safe to Abandon** (with 1-click **Drop All** or `.abandon` steps),
  2. Finishes **100%-complete turn-ins**, uncollected **`.fp` Flight Paths**, and **prerequisites required by the next chapter**,
  3. Automatically transitions straight into the next guide cleanly prepared.
- **Class Quest & Power-Spike Excursions (`Go Now ↩` vs. `Later`)**: Hitting milestones like Level 10 Druid/Hunter/Warrior/Shaman/Warlock offers a compact choice beside your guide: detour immediately across all doable stages + an **Optimal Return `.goto` step** back to your exact paused step (`anchorStepId`), or finish your current loop first.
- **Ahead-of-Time Pre-Req & Payoff Weaver**: Traces recursive `preQuestSingle` / `preQuestGroup` chains and up to 10 downstream hops (Rare/Epic gear, RXP `ItemUpgrades`, Dungeon finales, Class quests, Bags), merging co-located town errands (`<= 45 yds`) into a single **Woven Hub Step**.
- **Dungeon Pre-Quest Ready Check (`/gw dungeons`)**: Audits Classic & custom Forever dungeons near your level and 1-click queues missing outdoor pre-chains so they weave automatically whenever your route passes nearby.
- **"Do No Harm" Route & Quest Log Guards**: Protects against `.hs` / `.fly` teleport-triangle illusions, cross-zone mountain walls, unowned RNG world-drop grinds, and `20/25` Quest Log overflows—plus 1-click **Stock Preview** (`Alt-Click`) to compare unmodified RXP vs. woven steps live.

## Commands

- `/gw` *(or `/guideweaver`, `/rxpbq`)* — Toggle the slim **Pop-Out Side Drawer** (`Guide` | `Bridge` | `Dungeons`).
- `/gw bridge` — Open the **Outleveled Chapter Wrap-Up & Bridge** tab.
- `/gw dungeons` — Open the **Dungeon Pre-Quest Ready Check** tab.
- `/gw return` — End an active Excursion or Chapter Bridge and snap back to your paused step.
- `/gw stock` — Toggle **Stock Preview** (compare unmodified guide vs. woven steps).
- `/gw config` — Open **Settings** in Blizzard AddOn Options.

## Local Development & Multi-Computer Setup

Run `./scripts/link-addon.ps1` in PowerShell to create a directory junction from your WoW `Interface\AddOns\GuideWeaver` folder to this repository, then restart WoW once (or `/reload` on subsequent edits). Run `./scripts/run-tests.ps1` to execute the offline test suite.

See [DEVELOPMENT.md](DEVELOPMENT.md) for the multi-computer setup guide, module architecture map, and CurseForge/Wago publishing instructions.
