# GuideWeaver: Smart Pre-Req, Chapter Bridge, Visual Chain & Dungeon Sidecar (for RestedXP & Questie)

Ever switched **RestedXP** guides mid-character, outleveled a zone after running dungeons with friends, or walked up to a dungeon portal only to realize you missed an 8-step prerequisite chain two zones ago?

**GuideWeaver** is an ultra-minimal, non-invasive sidecar addon for **RestedXP Guides (`RXPGuides`)** and **Questie** that makes the guides you already use smarter—with visual quest chains, physical item previews, simultaneous Class Quest stacking, and 1-click **Dungeon Journal** deep-links—without ever modifying upstream addon files or cluttering your screen.

---

## Why You Need GuideWeaver

### 1. Visual `Chain & Loot` Inspector & Physical Item Previews
Stop guessing whether a quest chain is worth the detour:
- **Click Any Card to Expand Inline**: See **Start NPC & Zone**, **Objective**, color-coded **Chain Progress**, and **interactive physical item icon pills**—even when the gear drops 2–4 quests later at the finale of the chain.
- **Live Stats, Shift-Compare & 3D Try-On**: Hover any item pill or loot card for WoW's live item tooltip, hold **Shift** to compare against your equipped gear, **Ctrl-Click** for **3D Dressing Room** preview, or **Shift-Click** to link in chat.
- **Built-In Visual `Chain & Loot` Window**: Click **Inspect Chain & Loot** (or Right-Click any outdoor quest) to open a clean 2-pane timeline of every step in the chain alongside `32x32` physical loot cards and 1-click **Show on Map** + **Excursion** buttons.

### 2. Missing Prerequisite & Chain Weaver
When you jump into a guide mid-stream, **GuideWeaver** reads your active chapter (plus `#next` lookahead) ahead of time:
- Evaluates whether missing pickups, recursive prerequisites, `#optional` cross-guide turn-ins, and breadcrumbs are **worth your time** (XP + end-of-chain Rare/Epic/Upgrade rewards vs. travel detour).
- Dynamically weaves `Accept` -> `Complete` -> `Turn In` steps right onto the hubs and mob camps your guide **already visits**, merging co-located town errands into a single clean **Woven Hub Step**.
- Organizes your sidecar into scannable sections (**Class & Excursions**, **Needs Your Call**, **Woven Into Route**, collapsed **Optional Detours** and **Ignored / Not added** sections) with plain-English zone and reward tags.

- **Automatic Rechecks**: Updates as login data becomes ready, after quest and guide progress changes, and while traveling. You can refresh manually, but routine updates do not require it.
- **Review / Ignore / Restore**: Read why a quest appears, ignore it for your character, or restore it later. Optional detours stay separate from current-guide blockers. Missing quest-start items are held until the item is in your bags.
- **Completed Hand-ins**: Recovers nearby or on-route completed quests still in your log before leaving an area, without duplicating existing guide turn-ins.

### 3. Simultaneous Class Quest Excursions (`Go Now`, `+Stack` & `Weave`)
Unlocking multiple Class Quests around the same bracket (like Druid *Cure Poison* + *Aquatic Form*, Shaman Totems, Warlock Pets, or Warrior Stances)?
- **All Active & Unlocked Class Chains Visible Together**: Never loses track of overlapping class chains.
- **`Go Now` & `+Stack`**: Detour immediately across all doable stages—or stack multiple Class Quests back-to-back—with an automatic **Optimal Return Step** straight back to your exact paused guide coordinates.
- **`Weave`**: Finish what you're doing now and weave the entire class chain (including final turn-in) automatically when your route passes nearby.

### 4. Dungeon Pre-Quest Checklist & 1-Click `Dungeon Journal` Deep-Link (`/gw dungeons`)
Running Deadmines, Hall of Thanes, Wailing Caverns, Scarlet Monastery, Zul'Farrak, or BRD soon?
- **Clickable Dungeon Picker**: Jump straight to any Classic or custom Forever dungeon with level brackets, recommended markers, and pre-quest counts.
- **Full Long-Chain Discovery**: Audits every faction/class-eligible quest (including 10-step outdoor item-bridged chains) and groups **Outdoor Pre-Chains Needed** separately from **Ready / In Quest Log**.
- **1-Click `Forever Dungeon Journal` Integration**: When *Forever Dungeon Journal* is installed, clicking **Journal** (or Right-Clicking a dungeon quest) opens the Dungeon Journal directly to that exact dungeon wing, switches to **Quests**, and selects that exact quest and its chain diagram.
- **1-Click Queue**: Queues missing outdoor pre-chains so they weave onto your leveling guide automatically whenever your route passes near those zones.

### 5. Outleveled a Guide? Move On Cleanly (`Chapter Bridge`)
Hit Level 28 while your guide is still on `25-27`? Open the **Bridge** tab (`/gw bridge`):
- **Finds Your Ideal Chapter**: Walks ahead across `#next` chapters to match your current level.
- **Keeps Your Choices Intact**: Other quests stay in your log. Individual cleanup is available for review; the bridge never automatically abandons quests.
- **Wraps Up Only What Matters**: Prepares required next-chapter quests and nearby completed hand-ins before advancing. Unfinished bonus work, distant hand-ins and flight-path chores require opt-in through **Optional Extras**.

---

## Designed to Keep Your Existing Guides Intact

- **Sidecar Design**: Leaves `RXPGuides` and `Questie` files untouched, with fault-isolated hooks (`xpcall`). Compatibility can still change when upstream addons update.
- **Ultra-Minimal Footprint**: Tucks a tiny corner tab onto your RXP Guide Window that pops out a slim native side drawer (zero AceGUI bloat) only when clicked.
- **Clear Visibility Controls**: **Hide added steps / Show added steps** keeps RestedXP visible and remembers your unfinished woven position. Settings and Close have readable labels.
- **Smart Route & Quest Log Guards**: Protects against `.hs` / `.fly` teleport-line illusions, cross-zone mountain walls, RNG world-drop grinds, and `20/25` Quest Log overflows.

---

## Requirements

- **RestedXP Guides** (`RXPGuides`) for guide weaving
- **Questie** for quest and reward data
- **Forever Dungeon Journal** is optional; its direct quest-page links require a compatible installation.

Quest availability, custom quests, and rewards depend on your client's Questie data and installed guides. Screenshots were captured on WoW Forever. The offline tests cover routing and integration behavior; they do not establish compatibility with every advertised client version.

---

## Slash Commands

- `/gw` *(or `/guideweaver`)*: Toggle the slim **Pop-Out Side Drawer** (`Guide` | `Bridge` | `Dungeons`)
- `/gw bridge`: Open **Outleveled Chapter Wrap-Up & Bridge**
- `/gw dungeons`: Open **Dungeon Pre-Quest Ready Check**
- `/gw stock`: Hide/show GuideWeaver additions
- `/gw return`: Cancel an active Excursion or Chapter Bridge and return to your paused step
- `/gw config`: Open **Settings** in AddOn Options

---

*GuideWeaver is an independent fan-made companion addon and is not affiliated with or endorsed by RestedXP or Questie.*
