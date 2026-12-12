# Developer & Multi-Computer Setup Guide (`GuideWeaver`)

This document explains how to clone, link, test, and extend **GuideWeaver** on any new machine so you can pick up development seamlessly.

---

## 1. Setting Up on Another Computer

### Prerequisites
- **World of Warcraft** (`_forever_` or `_classic_era_`) with these addons installed in `Interface\AddOns`:
  - `RXPGuides` (RestedXP Guides)
  - `Questie` (and `QuestieDB` if split out on your client, such as Forever)
  - *(Optional)* `RXPReloaded Vanilla` or any imported RXP guides
- **Git** + **PowerShell** (Windows)
- **VS Code** with the [Lua (`sumneko.lua`)](https://marketplace.visualstudio.com/items?itemName=sumneko.lua) extension *(used both for IntelliSense and to run the offline unit test suite without needing a separate Lua install)*.

### Step-by-Step Clone & Link
1. Clone the repository anywhere in your dev folder:
   ```powershell
   git clone https://github.com/AzkabanAdmin/GuideWeaver.git
   cd GuideWeaver
   ```
2. Link the repository into your WoW `Interface\AddOns\GuideWeaver` folder using a Windows Directory Junction (no Administrator elevation required on standard WoW installs):
   ```powershell
   # Auto-detects standard WoW _forever_ / _classic_era_ paths (and cleans up legacy RXPBestQuest junction):
   .\scripts\link-addon.ps1

   # Or pass a custom WoW AddOns folder explicitly if installed on another drive:
   .\scripts\link-addon.ps1 -WowAddOnsPath "D:\Games\World of Warcraft\_forever_\Interface\AddOns"
   ```
3. Launch WoW (or type `/reload` if already logged in). Because `Interface\AddOns\GuideWeaver` is a live directory junction to your git folder, any `.lua` save is immediately picked up on `/reload`-and `git pull` / `git push` works directly in your dev folder without copying files back and forth.

> **Sidecar Guarantee**: `GuideWeaver` never modifies any files inside `RXPGuides`, `RXPReloaded Vanilla`, `Zygor`, or `Questie`. Updating those addons via CurseForge/Wago/git will never overwrite or break your repo.

---

## 2. Running the Offline Test Suite

You can validate all routing, chain resolution, payoff scanning, and RXP step synthesis logic **outside of WoW** in under a second:

```powershell
.\scripts\run-tests.ps1
```

`scripts/run-tests.ps1` automatically finds `lua`, `luajit`, or VS Code's bundled `lua-language-server.exe` runtime and executes `tests/run_tests.lua` (121 offline test suites mocking `RXPGuides`, `QuestieDB`, `QuestXP`, `ZoneDB`, and `HereBeDragons-2.0`). The performance fixture checks heavy-work call counts under a 100-event burst and verifies index budget boundaries. Dismissal fixtures cover class chains, grouped Restore, native warnings, pooled-row cleanup and contextual help spacing. `/gw diagnose` records actual in-game light/full refresh counts and last elapsed milliseconds; offline execution does not measure WoW frame pacing.

---

## 3. Architecture & File Map

Files load in the exact order listed in `GuideWeaver.toc`:

| File | Responsibility |
| :--- | :--- |
| `Core.lua` | `AceAddon-3.0` bootstrap (`GuideWeaver`), `AceDB` saved variables (`GuideWeaverDB` & `GuideWeaverCharDB`), `SafeCall` (`xpcall` fault isolation), `/gw` + `/guideweaver` + `/rxpbq` commands, and `Adapter` wrapping `RXPGuides`, `QuestieDB`, `QuestiePlayer`, `QuestXP`, `ZoneDB`, and `HereBeDragons-2.0`. |
| `Settings.lua` | `AceConfig-3.0` options panel in Blizzard AddOn Settings (`GuideWeaver`) and `/gw config`. |
| `Reliability.lua` | Structured failure explanations, bounded diagnostic copy window, stable additional-step IDs, native progress tracking, anchors, and guarded resume/return behavior. Loads immediately after Core. |
| `GuideStepIndex.lua` | Lazily indexes `.accept` / `.complete` / `.turnin` steps from other installed RXP guides in memory, isolating single-quest elements out of shared multi-quest hub steps so RXP's custom hints (gossip, items, auras) can be reused. |
| `PayoffAnalyzer.lua` | Builds the reverse prerequisite/reward index in slices capped at 100 entries with a 1.5ms elapsed-work target checked between entries. Index work pauses outside five-second guide-load windows or taxi flight and during combat. Traces downstream XP, dungeon/class quests, gear, bags and spells. |
| `ChainResolver.lua` | Scans `currentGuide.steps[currentStep..N]`, `#next` lookahead guides, and queued Dungeon Prep targets to find missing pickups, recursive `preQuestSingle` (OR) / `preQuestGroup` (AND) chains, party sync matches, and opportunistic breadcrumbs. |
| `DungeonPrep.lua` | Scans Classic & custom Forever dungeon quests via `QuestieDB` + `ZoneDB`, audits missing outdoor prerequisite chains, and manages the 1-click Dungeon Prep route queue. |
| `ExcursionManager.lua` | Scans newly unlocked Class / Power-Spike chains, traces multi-part doable stages end-to-end, powers `Go Now ↩` immediate excursions + Optimal Return `.goto` steps back to `anchorStepId`, and supports `Weave Later` deferral. |
| `ChapterBridge.lua` | Detects outleveled chapters (`playerLevel >= maxLevel + buffer`), walks `#next` up to 6 chapters ahead, classifies Quest Log quests into Safe-to-Abandon filler vs. Must-Finish turn-ins/FPs/prerequisites, and builds the Interim Bridge route. |
| `RoutePlanner.lua` | Propagates `(wx, wy, instance, uiMapId)` coordinates, guards against `.hs` / `.fly` / boat teleport triangles and 20/25 Quest Log overflows, prefers post-`.fp`/`.home` hub slots, and runs monotonic DP (`dp[task][slot]`). |
| `WorthEvaluator.lua` | Weighs immediate + end-of-chain payoff (plus party sync & group Elite rules) against terrain-aware detour and Quest Log capacity. Classifies candidates as `INJECT`, `FORCED`, `SKIPPED`, `IGNORED`, or `RECOMMENDED_SKIP`. |
| `StepSynthesizer.lua` | Compiles authored templates or `QuestieDB`-derived RXP DSL lines via `rxp.ParseLine`, stamping deterministic `stepId`s (`0x40000000 + questId * 16 + stage`) so `/reload` preserves exact step progress, plus the `Woven Step` chain-link icon. |
| `Injector.lua` | Wraps `rxp.ProcessGuideTable` non-destructively, supports Hide/Show added steps with saved-position restoration, commits Quest Log occupancy across woven chains, and attaches non-blocking inline warnings for `RECOMMENDED_SKIP` steps. |
| `UI.lua` | Pure native WoW minimalist UI (zero `AceGUI` dependency): tucks a compact corner tab onto RXP's Guide Window with a right-click quick-skip menu and a slim `276px` pop-out side drawer (`Guide` & `Dungeons` tabs). |

---

## 4. Key Technical Gotchas to Keep in Mind

1. **`QuestieDB` Calling Conventions**:
   - `QuestieDB.QueryQuestSingle(questId, field)` and `QuestieDB.QueryItemSingle(itemId, field)` are **dot-called** (`fn(id, field)`), whereas `QuestieDB:GetNPC(npcId)` and `ZoneDB:GetUiMapIdByAreaId(areaId)` are **colon-called** (`mod:fn(id)`). Always go through `addon.Adapter` in `Core.lua` rather than calling `QuestieDB` directly.
2. **Scrollable Step List Visibility (`hideTooltip`)**:
   - In RXP (`GuideWindow.lua` and `UI/V2/Core.lua`), any step element with `hideTooltip = true` (such as `*` note lines) is **only** rendered in the Active Current Step pane and hidden in the scrollable step list. Keep `hideTooltip = false` and `textOnly = true` on woven badges/alerts so they appear in both views without blocking step auto-completion.
3. **`#completewith next` Protection**:
   - Never insert a step at slot `s` when `guide.steps[s - 1].completewith == "next"` (`RoutePlanner.lua` handles this via `IsSlotForbidden`). Named labels (`#completewith MyLabel`) are automatically re-indexed by RXP *after* `ProcessGuideTable` returns.
4. **In-Game Debugging**:
   - Toggle **Debug Logging** in `/rxpbq config` (or `/rxpbq` -> **Settings**) to print chain resolution reasons and detour scores in chat.
   - Use `/rxpbq reset` to clear per-character `Force` / `Ignore` / `Dismiss` overrides when testing fresh character states.

---

## 5. Publishing / Releasing (GitHub & CurseForge)

- `.pkgmeta` and `.github/workflows/release.yml` are pre-configured for **BigWigsMods/packager**.
- `tests/`, `scripts/`, `README.md`, `DEVELOPMENT.md`, and `.github/` are excluded from packaged addon zips via `.pkgmeta`.
- CurseForge project **1857293** is configured in `GuideWeaver.toc`.
- Add `CF_API_KEY` to the GitHub repository's Actions Secrets to enable CurseForge uploads.
- Tag and push a new release after updating the TOC version and changelog:
     ```powershell
     git tag -a vNEXT -m "Release vNEXT"
     git push origin main
     git push origin vNEXT
     ```
- To retry an existing version with the repaired workflow, dispatch it from `main` while checking out its release tag:
  ```powershell
  gh workflow run release.yml --ref main -f release_ref=v1.4.0
  ```
- See [branding/RELEASE-HANDOFF.md](branding/RELEASE-HANDOFF.md) for the verified release state and remaining CurseForge steps. The packager uploads addon files; gallery images and the project description are separate updates.

## Release notes and publishing

`CHANGELOG.md` contains the current release's player-facing Markdown notes. `.pkgmeta` declares it as `manual-changelog`, so BigWigs Packager sends those notes with the CurseForge file and the GitHub release. Keep historical copies under `branding/releases/v<version>.md` (excluded from the addon ZIP). For each release, replace the current notes and save the matching archive; do not leave a previous release's notes in place.

Update both `GuideWeaver.toc` and `addon.version` in Core.lua, run all offline suites, build and inspect the ZIP, then commit the reviewed changes. Publish only when the user authorizes it. Push main and a new annotated `v<version>` tag. The release workflow verifies that tag, runtime version, TOC version and changelog title agree before uploading. Verify the workflow logs for CurseForge acceptance and inspect the GitHub release notes/assets; an accepted upload does not establish CurseForge moderation approval.
