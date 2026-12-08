## GuideWeaver v1.4.0 — Visual Chain & Loot Preview, Dungeon Journal Deep-Links & Honed Sidecar UX

- **Visual `Chain & Loot` Inspector & Inline Physical Item Pills**:
  - Click any quest card in the sidecar drawer to expand its full inline summary (`Start`, `Goal`, color-coded `Chain` progress, `Payoff`, and **interactive WoW item icon pills**—even when the reward drops 2–4 steps later at the end of the chain).
  - **Hover** any item pill or loot card for live WoW item stat tooltips, hold **Shift** while hovering to compare against your equipped gear, **Ctrl-Click** for **3D Dressing Room** try-on, or **Shift-Click** to link in chat.
  - Added a built-in Dungeon-Journal-style **Chain & Loot Window** (`Inspect Chain & Loot` / Right-Click on outdoor quests) featuring an interactive `1..N` quest chain timeline, physical `32x32` loot cards, and 1-click **Show on Map** + **Excursion** buttons.
- **1-Click `ForeverDungeonJournal` Deep-Linking & Expanded Dungeon Discovery**:
  - When **Forever Dungeon Journal** is installed, clicking **Journal** / **Open Dungeon Journal** (or right-clicking a dungeon quest) opens the Dungeon Journal straight to that exact dungeon wing, switches to the **Quests** tab, and selects that exact quest and its prerequisite diagram.
  - Merged outdoor-zone-tagged dungeon quests and multi-step item-bridged chains (such as *Destruction in Deadmines* and *The Unsent Letter*) with `16+` step recursion depth so long 10-step dungeon pre-chains appear and weave cleanly onto your route.
- **Simultaneous Multi-Class Quests & Stacked Excursions**:
  - All unlocked and in-progress Class Quest chains (e.g., Druid *Cure Poison* + *Aquatic Form* together) now appear simultaneously in the `[Guide]` tab.
  - Supports dedicated full-chain **Weave** queuing (`queuedClassQuests`) and **`+Stack`** to chain multiple Class Quests back-to-back in a single Excursion before auto-returning to your exact paused guide step.
- **Honed Sidecar Organization & Clickable Dungeon Picker**:
  - Grouped `[Guide]` into clear sections (`Class & Excursions`, `Needs Your Call`, `Woven Into Route`, and a collapsed-by-default `Other / Skipped` toggle) with plain-English zone, detour, and reward tags.
  - Added a clickable **Dungeon Picker dropdown** in `[Dungeons]` showing level brackets, recommended `*` markers, and pre-quest/ready counts.
  - Replaced unsupported Unicode symbols with crisp native WoW font icons across all clients.
