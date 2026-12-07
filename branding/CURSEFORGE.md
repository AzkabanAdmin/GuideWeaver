# GuideWeaver: Smart Pre-Req, Chapter Bridge & Dungeon Sidecar (for RestedXP & Questie)

Ever switched **RestedXP** guides mid-character, outleveled a zone after running dungeons with friends, or walked up to a dungeon portal only to realize you missed a prerequisite chain 2 zones ago?

**GuideWeaver** is an ultra-minimal, non-invasive sidecar addon for **RestedXP Guides (`RXPGuides`)** and **Questie** that makes the guides you already use smarter without ever modifying their files or cluttering your screen.

---

## Why You Need GuideWeaver

### 1. Outleveled a Guide? Move On Cleanly (`Chapter Bridge`)
Hit Level 28 while your guide is still on `25-27`? Instead of grinding green filler or skipping ahead blind and breaking future chains, open the **Bridge** tab (`/gw bridge`):
- **Finds Your Ideal Chapter**: Walks ahead across `#next` chapters to match your current level.
- **Cleans Out Your Quest Log**: Separates incomplete dead-end filler quests (**1-Click Drop All**) from quests you actually need.
- **Wraps Up Only What Matters**: Builds a short **Interim Bridge Route** that turns in `100%`-complete quests in your log, grabs any missed **Flight Paths (`.fp`)** in the zone, and finishes **prerequisites required by the next chapter** before advancing automatically.

### 2. Missing Prerequisite & Chain Weaver
When you jump into a guide mid-stream, **GuideWeaver** reads your active chapter (plus `#next` lookahead) ahead of time:
- Evaluates whether missing pickups, recursive prerequisites, `#optional` cross-guide turn-ins, and breadcrumbs are **worth your time** (XP + end-of-chain Rare/Epic/Upgrade rewards vs. travel detour).
- Dynamically weaves `Accept` -> `Complete` -> `Turn In` steps right onto the hubs and mob camps your guide **already visits**, merging co-located town errands into a single clean **Woven Hub Step**.
- Alerts you (`Important: Far`) if skipping a distant prerequisite would forfeit a major follow-up chain, Dungeon quest, or Rare/Epic gear upgrade ahead.

### 3. Class Quest Power-Spike Excursions (`Go Now` vs. `Later`)
Hit Level 10 on a Druid, Hunter, Shaman, Warlock, or Warrior and want your Bear Form, Pet, Totem, or Stance **immediately** instead of waiting 40 steps for the guide to finish local chores?
- **Go Now**: Detours immediately across all doable stages of your Class Chain, then appends an **Optimal Return Step** straight back to your exact paused guide coordinates.
- **Later**: Leaves your current grind untouched and weaves the chain when your route next visits town.

### 4. Dungeon Pre-Quest Ready Check (`/gw dungeons`)
Running Deadmines, Wailing Caverns, Scarlet Monastery, Zul'Farrak, or BRD soon?
- Audits every faction/class-eligible quest for that dungeon.
- **1-Click Queue**: Queues missing soloable outdoor pre-chains so they weave onto your leveling guide automatically whenever your route passes near those zones.

---

## Built on a Strict "Do No Harm" Guarantee

- **100% Pure Sidecar**: Zero modifications to `RXPGuides` or `Questie` files, with fault-isolated hooks (`xpcall`) so upstream addon updates never break your guide.
- **Ultra-Minimal UI**: Tucks a tiny corner tab onto your RXP Guide Window that slides out a slim side drawer only when clicked.
- **1-Click Stock Preview**: `Alt-Click` the corner tab (or click **Stock**) anytime to compare your unmodified stock RXP guide vs. woven steps live.
- **Smart Route & Quest Log Guards**: Protects against `.hs` / `.fly` teleport-line illusions, cross-zone mountain walls, RNG world-drop grinds, and `20/25` Quest Log overflows.

---

## Requirements

- **RestedXP Guides** (`RXPGuides`)
- **Questie**

---

## Slash Commands

- `/gw` *(or `/guideweaver`)*: Toggle the slim **Pop-Out Side Drawer** (`Guide` | `Bridge` | `Dungeons`)
- `/gw bridge`: Open **Outleveled Chapter Wrap-Up & Bridge**
- `/gw dungeons`: Open **Dungeon Pre-Quest Ready Check**
- `/gw stock`: Toggle **Stock Guide Preview**
- `/gw return`: Cancel an active Class Excursion or Chapter Bridge and return to your paused step
- `/gw config`: Open **Settings** in AddOn Options

---

*GuideWeaver is an independent fan-made companion addon and is not affiliated with or endorsed by RestedXP or Questie.*
