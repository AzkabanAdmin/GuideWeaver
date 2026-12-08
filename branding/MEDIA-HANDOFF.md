# GuideWeaver — CurseForge Screenshot & Media Handoff Plan

This document contains the complete plan, exact filenames, gallery order, crop specs, and ready-to-paste AI handoff prompt for turning raw WoW ultrawide screenshots (`3840x1080`) in `Media/wow screenshots/` into crisp CurseForge gallery media in `branding/screenshots/`.

> **Important Packaging Note**: Both `Media/wow screenshots` and `branding/` are excluded in `.gitignore` and `.pkgmeta` so raw/gallery screenshots **never** bloat the downloadable addon `.zip` (only `Media/icon.png` ships inside the addon). These screenshots are strictly for uploading to the **CurseForge Project Gallery -> Images** tab (and optional GitHub README previews).

---

## 1. Output Specifications

- **Source Folder**: `Media/wow screenshots/` (raw `3840x1080` `.jpg` captures)
- **Destination Folder**: `branding/screenshots/`
- **Target Format**: `.png` (lossless crisp UI text) or high-quality `.jpg` (`>= 92%` quality, under CurseForge's `5 MB` per-image upload limit)
- **Recommended Output Dimensions**:
  - **Primary Standard**: **`1600x900` (16:9)** or **`1640x700`** (matches existing `branding/screenshots/` aspect ratio and fills CurseForge's image lightbox cleanly without shrinking WoW's small UI fonts).
  - **Rule #1 (Readability First)**: Because the raw screenshots are `3840x1080` super-ultrawide (`32:9`), **do NOT downscale the full 3840px width**—that makes addon text illegible. Instead, **crop tightly** around the active UI cluster on the left/center (`RestedXP Guide Window` + `GuideWeaver Sidecar Drawer` + pop-out `Chain & Loot` / `Item Tooltip` / `Dungeon Journal`) with ~24–40px of breathing room around the frames.
  - **Rule #2 (Privacy / Cleanliness)**: Crop out or softly blur/redact general/guild recruitment chat box text (`x: 1380..2050, y: 830..1040`) and unrelated overhead player/pet nameplates where they overlap tooltips if needed, keeping the focus 100% on the GuideWeaver UI.

---

## 2. Exact Gallery Order, Filenames & Raw Source Mapping

Upload to CurseForge **Images** in this exact order (`01` -> `06`):

| Order | Output Filename (`branding/screenshots/`) | Raw Source File (`Media/wow screenshots/`) | CurseForge Image Title | CurseForge Caption / Description | Key UI Elements to Keep in Crop |
| :---: | :--- | :--- | :--- | :--- | :--- |
| **1** | `01-sidecar-guide-overview.png` | `WoWScrnShot_120726_181746.jpg` | **1. Minimal Sidecar & Grouped Guide Weaving** | Docked flush beside RestedXP: groups Class Quests & Excursions, Woven Route Chains (with +% gear upgrade tags), and tucks skipped filler out of sight. | RXP Current Step + Step List (`15-17 Darkshore`) + GuideWeaver `[Guide]` drawer (`x: 0..1240, y: 310..1080`). Exclude chat box to the right. |
| **2** | `02-inline-quest-and-item-tooltip.png` | `WoWScrnShot_120726_181750.jpg` | **2. Inline Quest Breakdown & Live Item Stat Tooltip** | Click any quest card to expand Start NPC, Goal, Chain progress, and physical item pills—hover for live WoW stats & Shift gear comparison, or Ctrl-Click for 3D try-on. | RXP + Expanded `Gathering the Cure` card with `[Veildust Medicine Bag]` pill + popped-up WoW Item Tooltip (`x: 0..1680, y: 310..1080`). Mask/crop chat below tooltip. |
| **3** | `03-visual-chain-and-loot-window.png` | `WoWScrnShot_120726_181757.jpg` | **3. Built-In Visual Chain & Loot Inspector** | Dungeon-Journal-style 2-pane inspector for any outdoor quest chain: step-by-step timeline (`1..N`), physical reward cards (including finale loot ahead), Show on Map, and 1-click Excursion. | RXP + GuideWeaver `[Guide]` drawer + `Chain & Loot` 2-pane window (`x: 0..1990, y: 310..1080`). |
| **4** | `04-dungeon-prep-checklist.png` | `WoWScrnShot_120726_181817.jpg` | **4. Dungeon Pre-Quest Checklist & Picker** | Audits every Classic & Forever dungeon (including multi-step outdoor chains like Destruction in Deadmines) so you can 1-click queue missing pre-quests onto your leveling route. | RXP + GuideWeaver `[Dungeons]` drawer showing `The Deadmines (17-24)`, `OUTDOOR PRE-CHAINS NEEDED (3)`, and `READY / IN QUEST LOG (5)` (`x: 0..1240, y: 310..1080`). |
| **5** | `05-dungeon-inline-loot-and-journal-link.png` | `WoWScrnShot_120726_181819.jpg` | **5. Dungeon Chain Loot & 1-Click Dungeon Journal Link** | Expand any dungeon quest to inspect its full pre-chain and physical weapon/armor choices, or jump straight to its exact page in Forever Dungeon Journal. | RXP + GuideWeaver `[Dungeons]` drawer with `Red Silk Bandanas` expanded showing all 4 weapon icon pills + `Open Dungeon Journal` & `Do Pre-Chain` buttons (`x: 0..1240, y: 310..1080`). |
| **6** | `06-outleveled-chapter-bridge.png` | Existing `branding/screenshots/03-chapter-bridge.png` *(or fresh `/gw bridge` capture)* | **6. Outleveled Chapter Wrap-Up & Bridge** | Outleveled your current zone? Separates safe-to-abandon filler (`Drop All`) from must-finish turn-ins, Flight Paths, and next-chapter prerequisites. | Keep/rename existing `03-chapter-bridge.png` -> `06-outleveled-chapter-bridge.png` unless replaced by a fresh capture. |

---

## 3. Updated CurseForge Project Copy Reference

- **Short Summary / Tagline (CurseForge Summary field, <= 250 chars)**:
  > Minimal sidecar for RestedXP & Questie: weaves worthwhile missing pre-reqs, previews physical chain loot (hover stats/Shift-compare/3D try-on), stacks Class Quests, bridges outleveled guides, and deep-links into Dungeon Journal.
- **Full Project Description**: Copy directly from [`branding/CURSEFORGE.md`](CURSEFORGE.md).
- **Release Changelog (`v1.4.0`)**: Automatically published via `.pkgmeta` -> [`CHANGELOG.md`](../CHANGELOG.md) (also archived at [`branding/CHANGELOG-v1.4.0.md`](CHANGELOG-v1.4.0.md)).

---

## 4. Copy-Paste Handoff Prompt for Claude

Copy and paste the prompt below directly into Claude (Claude Code or Claude Desktop with repo access):

```text
Read `branding/MEDIA-HANDOFF.md` and `branding/CURSEFORGE.md` in this repository (`GuideWeaver`) first.

I have raw 3840x1080 ultrawide WoW screenshots in `Media/wow screenshots/` (`WoWScrnShot_120726_*.jpg`). Please process them into clean, high-readability CurseForge gallery PNGs in `branding/screenshots/` following the exact specification in `branding/MEDIA-HANDOFF.md`:

1. Inspect each raw image in `Media/wow screenshots/` visually first so you see exact frame boundaries.
2. Produce the ordered gallery files in `branding/screenshots/`:
   - `01-sidecar-guide-overview.png` (from `WoWScrnShot_120726_181746.jpg`)
   - `02-inline-quest-and-item-tooltip.png` (from `WoWScrnShot_120726_181750.jpg`)
   - `03-visual-chain-and-loot-window.png` (from `WoWScrnShot_120726_181757.jpg`)
   - `04-dungeon-prep-checklist.png` (from `WoWScrnShot_120726_181817.jpg`)
   - `05-dungeon-inline-loot-and-journal-link.png` (from `WoWScrnShot_120726_181819.jpg`)
   - Preserve existing `03-chapter-bridge.png` as `06-outleveled-chapter-bridge.png` (and clean up obsolete old numbered files once backed up or replaced).
3. Framing & polish rules:
   - Never squash or downscale the full 3840px width; crop tightly around the RestedXP + GuideWeaver UI windows on the left/center so every font string and item icon stays razor-sharp.
   - Standardize canvas presentation cleanly (e.g. consistent 16:9 `1600x900` or `1640x700` dark-framed canvas or clean tight crops with consistent padding, < 5 MB per PNG).
   - Crop out or cleanly mask/blur unrelated chat window messages (guild recruitment spam) so no random player chat distracts from the addon UI.
   - Do NOT touch `.gitignore` or `.pkgmeta` rules that keep `branding/` and `Media/wow screenshots` out of the CurseForge addon zip.
4. Visually inspect every generated output PNG afterward to verify no UI borders or buttons are clipped, and print the final ordered checklist of filenames + CurseForge titles/captions ready for me to drag-and-drop into CurseForge.
```
