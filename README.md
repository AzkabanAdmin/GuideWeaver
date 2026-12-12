# <img src="branding/guideweaver-curseforge-logo.png" width="48" height="48" align="left" alt="GuideWeaver Logo" /> GuideWeaver (for RestedXP & Questie)

**GuideWeaver** (`GuideWeaver`) is an ultra-minimal, non-invasive sidecar addon for **RestedXP Guides** (`RXPGuides`) and **Questie** (`Questie` / `QuestieDB`) across WoW Forever, Classic Era, Anniversary/TBC, and Classic Progression *(with optional 1-click deep-linking into **Forever Dungeon Journal**)*.

Whether you outlevel a chapter after running dungeons with friends, unlock multiple Class Quests at once, or jump into a new guide mid-character, guides frequently assume you completed prerequisites from earlier chapters. **GuideWeaver** scans your active guide and upcoming `#next` chapters ahead of time, shows you **physical reward items and full quest chains** before you detour, and dynamically weaves worthwhile chains or clean **Chapter Bridges** right into your route without ever altering upstream guide files.

## Core Pillars

- **Visual `Chain & Loot` Preview & Inline Item Pills**:
  - Click any quest card in the sidecar drawer to expand an inline summary (`Start`, `Goal`, color-coded `Chain` progress, and **interactive WoW item icon pills**—including finale gear rewards 2–4 quests ahead).
  - Hover any item for live WoW stat tooltips, hold **Shift** to compare against your equipped gear, **Ctrl-Click** for **3D Dressing Room** try-on, or open the 2-pane **Chain & Loot Window** with an interactive `1..N` step timeline and 1-click **Show on Map**.
- **Simultaneous Class Quests & Stacked Excursions (`Go Now`, `+Stack`, `Weave`)**:
  - Displays all unlocked and in-progress Class Quest chains together (e.g., Druid *Cure Poison* + *Aquatic Form*), letting you detour immediately, stack multiple class chains back-to-back with an **Optimal Return `.goto` step** back to your exact paused step, or weave full chains along your route.
- **Dungeon Pre-Quest Checklist & `Forever Dungeon Journal` Deep-Link (`/gw dungeons`)**:
  - Clickable **Dungeon Picker** covering Classic & custom Forever dungeons (including 10-step outdoor item-bridged chains like *Destruction in Deadmines*), 1-click pre-chain route queuing, and 1-click deep-linking straight to the exact dungeon wing & quest page in **Forever Dungeon Journal**.
- **Outleveled Chapter Wrap-Up & Bridge (`/gw bridge`)**:
  - Outleveled `"25-27"` at Level 28? Walks ahead across `#next` chapters to find your level bracket (`"28-30"`), builds a preparation route for required next-chapter quests and nearby completed hand-ins, then advances. Other quests stay in the log; extras require opt-in.
- **"Do No Harm" Route & Quest Log Guards**:
  - Protects against `.hs` / `.fly` teleport-triangle illusions, cross-zone mountain walls, unowned RNG world-drop grinds, and `20/25` Quest Log overflows, plus **Hide added steps / Show added steps** (`Alt-Click`) to control additions while retaining your saved place.

## Commands

- `/gw` *(or `/guideweaver`, `/rxpbq`)*: Toggle the slim **Pop-Out Side Drawer** (`Guide` | `Bridge` | `Dungeons`).
- `/gw bridge`: Open the **Outleveled Chapter Wrap-Up & Bridge** tab.
- `/gw dungeons`: Open the **Dungeon Pre-Quest Ready Check** tab.
- `/gw return`: End an active Excursion or Chapter Bridge and snap back to your paused step.
- `/gw stock`: Hide/show GuideWeaver additions while keeping RestedXP visible.
- `/gw config`: Open **Settings** in Blizzard AddOn Options.

## Local Development & Multi-Computer Setup

**v1.4.3** adds larger dismiss controls with confirmation warnings, persistent class-chain dismissal and Restore, blue help beside each quest paragraph, and cleaner saved-return rows. Lightweight quest-status updates remain in place. See [release notes](CHANGELOG.md) and the [implementation and test checklist](branding/LOCAL-TEST-HANDOFF.md). Use `/gw diagnose` for refresh timings and troubleshooting.

Run `./scripts/link-addon.ps1` in PowerShell to create a directory junction from your WoW `Interface\AddOns\GuideWeaver` folder to this repository, then restart WoW once (or `/reload` on subsequent edits). Run `./scripts/run-tests.ps1` to execute the offline test suite (`89` test suites).

See [DEVELOPMENT.md](DEVELOPMENT.md) for architecture details and [branding/MEDIA-HANDOFF.md](branding/MEDIA-HANDOFF.md) for the CurseForge screenshot & media pipeline.

For the verified v1.4.0 publishing status and remaining project-page steps, see [branding/RELEASE-HANDOFF.md](branding/RELEASE-HANDOFF.md). The [GitHub release](https://github.com/AzkabanAdmin/GuideWeaver/releases/tag/v1.4.0) includes the addon ZIP and a separate CurseForge gallery media bundle.
