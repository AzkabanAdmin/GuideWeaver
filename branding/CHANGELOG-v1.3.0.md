## GuideWeaver v1.3.0 (Initial Release)

- **Outleveled Chapter Wrap-Up & Bridge (`/gw bridge`)**: Detects when you outlevel your active guide chapter, walks ahead across `#next` chapters to find the right bracket for your level, flags safe-to-abandon filler quests in your Quest Log, and builds an Interim Bridge Route that finishes completed turn-ins, missed `.fp` Flight Paths, and prerequisites needed by the next chapter.
- **Ahead-of-Time Prerequisite & Chain Weaver**: Evaluates missing pickups, recursive `preQuestSingle` / `preQuestGroup` chains, `#optional` cross-guide turn-ins, and opportunistic breadcrumbs against route detour, merging co-located town steps into a single **Woven Hub Step**.
- **Class Quest Power-Spike Excursions**: Prompts when major Class Quests unlock so you can detour immediately across all doable stages with an **Optimal Return Step** back to your exact paused guide step (`Go Now`), or weave it later when passing town (`Later`).
- **Dungeon Pre-Quest Ready Check (`/gw dungeons`)**: Audits faction/class-compatible dungeon quests and 1-click queues missing outdoor pre-chains onto your route.
- **Route & Quest Log Guards**: Protects against `.hs` / `.fly` teleport-line illusions, cross-zone terrain walls, unowned RNG world-drop grinds, and `20/25` Quest Log overflows, with 1-click **Stock Preview** (`Alt-Click` on the corner tab).
