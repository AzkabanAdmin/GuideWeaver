# Developer & Multi-Computer Setup Guide (`RXPBestQuest`)

This document explains how to clone, link, test, and extend **RXP Best Quest** on any new machine so you can pick up development seamlessly.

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
   git clone https://github.com/AzkabanAdmin/RXPBestQuest.git
   cd RXPBestQuest
   ```
2. Link the repository into your WoW `Interface\AddOns\RXPBestQuest` folder using a Windows Directory Junction (no Administrator elevation required on standard WoW installs):
   ```powershell
   # Auto-detects standard WoW _forever_ / _classic_era_ paths:
   .\scripts\link-addon.ps1

   # Or pass a custom WoW AddOns folder explicitly if installed on another drive:
   .\scripts\link-addon.ps1 -WowAddOnsPath "D:\Games\World of Warcraft\_forever_\Interface\AddOns"
   ```
3. Launch WoW (or type `/reload` if already logged in). Because `Interface\AddOns\RXPBestQuest` is a live directory junction to your git folder, any `.lua` save is immediately picked up on `/reload`—and `git pull` / `git push` works directly in your dev folder without copying files back and forth.

> **Sidecar Guarantee**: `RXPBestQuest` never modifies any files inside `RXPGuides`, `RXPReloaded Vanilla`, or `Questie`. Updating those addons via CurseForge/Wago/git will never overwrite or break your repo.

---

## 2. Running the Offline Test Suite

You can validate all routing, chain resolution, payoff scanning, and RXP step synthesis logic **outside of WoW** in under a second:

```powershell
.\scripts\run-tests.ps1
```

`scripts/run-tests.ps1` automatically finds `lua`, `luajit`, or VS Code's bundled `lua-language-server.exe` runtime and executes `tests/run_tests.lua` (15 end-to-end test suites mocking `RXPGuides`, `QuestieDB`, `QuestXP`, `ZoneDB`, and `HereBeDragons-2.0`).

---

## 3. Architecture & File Map

Files load in the exact order listed in `RXPBestQuest.toc`:

| File | Responsibility |
| :--- | :--- |
| `Core.lua` | `AceAddon-3.0` bootstrap, `AceDB` saved variables (`RXPBestQuestDB` & `RXPBestQuestCharDB`), `SafeCall` (`xpcall` fault isolation), async `Questie.started` readiness check, and `Adapter` wrapping `RXPGuides`, `QuestieDB`, `QuestXP`, `ZoneDB`, and `HereBeDragons-2.0`. |
| `Settings.lua` | `AceConfig-3.0` options panel in Blizzard AddOn Settings (`RXP Best Quest`) and `/rxpbq config`. |
| `GuideStepIndex.lua` | Lazily indexes `.accept` / `.complete` / `.turnin` steps from other installed RXP guides in memory, isolating single-quest elements out of shared multi-quest hub steps so RXP's custom hints (gossip, items, auras) can be reused. |
| `PayoffAnalyzer.lua` | Builds a non-blocking reverse prerequisite & quest-reward index over `QuestieDB` (`2,000` IDs/tick) and traces up to 10 hops ahead to find cumulative chain XP, Dungeon finales, Rare/Epic rewards, RXP `ItemUpgrades` stat upgrades, bags, and spells. |
| `ChainResolver.lua` | Scans `currentGuide.steps[currentStep..N]` plus `#next` lookahead guides to find missing pickups (including mid-guide jumps and `#optional` cross-guide turn-ins), recursive `preQuestSingle` (OR) / `preQuestGroup` (AND) chains, and opportunistic breadcrumbs. |
| `RoutePlanner.lua` | Propagates world coordinates `(wx, wy, instance)` across steps and runs monotonic Dynamic Programming (`dp[task][slot]`) to weave `accept -> complete -> turnin` onto existing hubs/camps along your route while protecting `#completewith next` step pairs. |
| `WorthEvaluator.lua` | Weighs immediate + end-of-chain payoff against marginal world-yard detour and combat load. Classifies candidates as `INJECT`, `FORCED`, `SKIPPED`, `IGNORED`, or `RECOMMENDED_SKIP` (when a far skip forfeits an important chain/reward ahead). |
| `StepSynthesizer.lua` | Compiles authored templates or `QuestieDB`-derived RXP DSL lines via `rxp.ParseLine`, stamping deterministic `stepId`s (`0x40000000 + questId * 16 + stage`) so `/reload` preserves exact step progress, plus the `Woven Step` chain-link icon. |
| `Injector.lua` | Wraps `rxp.ProcessGuideTable` non-destructively (before RXP builds `#labels`, UI rows, arrow waypoints, or map pins) and attaches non-blocking inline warnings for `RECOMMENDED_SKIP` steps. |
| `UI.lua` | Anchors the `+N Pre-Reqs` / `! N Far Chain` status pill to RXP's active Guide Window (supports both RXP v2 and legacy v1 frames) and renders the `/rxpbq` `AceGUI` Chain Inspector. |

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
- If you later create a CurseForge project:
  1. Add your CurseForge project ID to `RXPBestQuest.toc` (`## X-Curse-Project-ID: <id>`).
  2. Add `CF_API_KEY` to your GitHub repository's Actions Secrets.
  3. Tag and push a release:
     ```powershell
     git tag v1.0.0
     git push origin v1.0.0
     ```
