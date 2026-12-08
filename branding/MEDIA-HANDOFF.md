# CurseForge gallery handoff - v1.4.0

Updated December 7, 2026 (America/Phoenix). Read [RELEASE-HANDOFF.md](RELEASE-HANDOFF.md) for publishing status.

## Finished media

Upload-ready PNGs: `branding/screenshots/curseforge-v1.4.0/`. Each is 1600 x 1000 and under 1 MB. `contact-sheet.jpg` is a preview, not a gallery upload. `gallery-manifest.json` records source files, crop coordinates, captions, sizes, and dimensions.

Convenience bundle: `dist/GuideWeaver-v1.4.0-CurseForge-Media.zip`. This is media only, not the installable addon ZIP.

The same bundle is attached to the GitHub release for handoff across computers: https://github.com/AzkabanAdmin/GuideWeaver/releases/download/v1.4.0/GuideWeaver-v1.4.0-CurseForge-Media.zip

Upload the six numbered PNGs to CurseForge Images in this order:

| File | Title | Caption |
| --- | --- | --- |
| `01-sidecar-guide-overview.png` | Your guide, with the missing pieces. | Class quests, worthwhile chains, and woven steps beside RestedXP. |
| `02-inline-quest-and-item-tooltip.png` | See the reward before the detour. | Expand a quest chain and hover its rewards for live item stats. |
| `03-visual-chain-and-loot-window.png` | Follow the chain. Preview the loot. | Inspect each quest stage, see rewards ahead, and choose your next move. |
| `04-dungeon-prep-checklist.png` | Arrive at the dungeon prepared. | See missing outdoor prerequisites separately from quests already ready. |
| `05-dungeon-inline-loot-and-journal-link.png` | Plan the pre-chain. Pick your reward. | Preview dungeon quest loot and open the optional Forever Dungeon Journal. |
| `06-outleveled-chapter-bridge.png` | Outleveled the chapter? Move on cleanly. | Review filler, finish useful quests, and bridge into your next chapter. |

## Rebuild and preservation

```powershell
python -m pip install pillow
python scripts/build-gallery.py
```

The user explicitly approved Python crops after an AI image editing attempt changed small UI text. Final images use deterministic crops and framing, with original gameplay pixels at 1:1 scale. No generated UI is used. Unrelated chat outside addon frames is masked or cropped away. Originals and the old gallery remain untouched.

Sources 01-05 are the five `WoWScrnShot_120726_*.jpg` files in `Media/wow screenshots/`. Source 06 is the older `branding/screenshots/03-chapter-bridge.png`; it illustrates Chapter Bridge from an earlier capture, not a new v1.4.0 capture.

Raw screenshots and `branding/screenshots/` are ignored by Git. Text files under `branding/` ARE tracked. `.pkgmeta` excludes all of `branding/` and `Media/wow screenshots` from addon packages; only `Media/icon.png` ships. Keep those packaging exclusions. Transfer the media ZIP separately for another machine.

## Description

Paste [CURSEFORGE.md](CURSEFORGE.md) into the project description. The packager uploads addon releases and changelogs; gallery images and project descriptions are separate updates.

Suggested short summary:

> RestedXP and Questie sidecar for missing prerequisites, quest-chain loot previews, class quest excursions, dungeon preparation, and bridges between outleveled chapters.

## Next AI prompt

> Read branding/RELEASE-HANDOFF.md and branding/MEDIA-HANDOFF.md first. Check current GitHub Actions and CurseForge file status before uploading again. Upload the six numbered gallery PNGs with the supplied titles/captions, and apply branding/CURSEFORGE.md if not already applied. Do not redraw screenshot UI with AI. Keep media out of the addon ZIP. Never put credentials in source, logs, or handoff documents.
