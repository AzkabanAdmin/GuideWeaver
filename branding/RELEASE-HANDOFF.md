# GuideWeaver release handoff

## v1.4.3 - December 12, 2026

The user authorized publishing the latest dismissal and UI fixes to CurseForge through GitHub. TOC/runtime version and release notes are **1.4.3**. All **121 offline suites pass**. The local ZIP has 16 runtime/media files, each hash-verified against source. Artifact: `dist/GuideWeaver-v1.4.3.zip`. Notes: [releases/v1.4.3.md](releases/v1.4.3.md).

- Release commit: `9d106a5ee84aca92e5102a53ee75e6b1a0bb434e`; annotated tag `v1.4.3`.
- [GitHub release](https://github.com/AzkabanAdmin/GuideWeaver/releases/tag/v1.4.3) is published. [Actions run 48996131608](https://github.com/AzkabanAdmin/GuideWeaver/actions/runs/48996131608) succeeded. Logs show version validation, upload to CurseForge project **1857293**, and `Success!`.
- Published release notes match CHANGELOG.md. Downloaded ZIP digest matches GitHub's SHA-256. All 16 runtime/media files match tagged source after normalizing text line endings; no development files are included.
- Local WoW installation metadata was updated to 1.4.3; all 16 source/installed SHA-256 hashes match. SavedVariables and upstream addon files were not changed.
- CurseForge upload acceptance is verified; public moderation status is unverified. Do not repeat a successful upload to check moderation. Visual placement/frame pacing also remain to verify in game, as stated in the release notes.

## v1.4.2 - December 11, 2026

The user authorized publishing the latest changes to CurseForge through GitHub. TOC/runtime version and release notes are **1.4.2**. All **113 offline suites pass**; the local ZIP contains 16 runtime/media files, each hash-verified against source. Build artifact: `dist/GuideWeaver-v1.4.2.zip`. Notes are archived at [releases/v1.4.2.md](releases/v1.4.2.md).

- Release commit: `167e12fbd2cf6b89c77d9a3d293f2e942da014e7`; annotated tag `v1.4.2`.
- [GitHub release](https://github.com/AzkabanAdmin/GuideWeaver/releases/tag/v1.4.2) is published. [Actions run 48938470693](https://github.com/AzkabanAdmin/GuideWeaver/actions/runs/48938470693) succeeded; logs show version validation, the manual changelog, upload to CurseForge project **1857293**, and `Success!`.
- GitHub release notes match CHANGELOG.md. Downloaded ZIP digest matches GitHub's SHA-256, and all 16 runtime/media files match tagged source after normalizing text line endings. ZIP also includes the tagged, non-loaded CLAUDE.md status note. `.pkgmeta` now excludes that note for future releases; this harmless extra does not warrant another upload. Do not rerun the successful release merely to check moderation.
- Local WoW installation was synchronized with all 16 release files and byte-for-byte SHA-256 verified. No SavedVariables or upstream addon files were changed.
- CurseForge upload acceptance is verified. The public file listing was inaccessible, so moderation/public availability remains unverified. In-game frame pacing/icon placement also remain unverified; release notes state that limitation and the discovery-cadence change.

## v1.4.1 - December 8, 2026

The user explicitly authorized publishing the completed reliability/route/bridge/automatic-refresh/UX changes to GitHub and CurseForge. This supersedes the earlier local-only restriction. Runtime/TOC version: **1.4.1**, promoted from `1.4.1-local.2`.

- GitHub release: https://github.com/AzkabanAdmin/GuideWeaver/releases/tag/v1.4.1
- Release notes: [CHANGELOG.md](../CHANGELOG.md); archived at [releases/v1.4.1.md](releases/v1.4.1.md).
- `.pkgmeta` already used `manual-changelog` with Markdown. Updated the notes for this release and added a workflow guard against mismatched release tag, TOC/runtime version or changelog heading.
- Release commit: `9509414c1d3cb7ad92db788b5eafeae4af3ac135`; annotated tag `v1.4.1` pushed to origin.
- All **89 offline Lua suites passed**; workflow YAML and embedded release validation checked before push.
- GitHub Actions run https://github.com/AzkabanAdmin/GuideWeaver/actions/runs/48221552715 completed successfully. Logs show `Validated v1.4.1 and its release notes`, `Using manual changelog CHANGELOG.md`, and a successful upload of `GuideWeaver-v1.4.1.zip` to CurseForge project **1857293**.
- GitHub release notes were read back and exactly matched `CHANGELOG.md`. ZIP and `release.json` assets were downloaded. All 16 runtime files in the published ZIP match the tagged Git source content after normalizing the packager's CRLF line endings; development files, addon examples and screenshots are excluded.
- The user's copied WoW addon installation was updated to **1.4.1**, with all 16 runtime SHA256 hashes verified against the working copy. `dist/local-install-manifest.json` records its pre-release backup.
- CurseForge upload acceptance is verified. Its public file listing could not be read in this session, so moderation/public availability is **not verified**. Do not rerun a successful upload merely to check approval.
- `branding/CURSEFORGE.md` was updated to match the new Bridge, visibility and review behavior; applying this separate project-description draft on the CurseForge website remains outstanding. Release changelogs are already published automatically.
- Detailed implementation and test checklist: [LOCAL-TEST-HANDOFF.md](LOCAL-TEST-HANDOFF.md).

## Historical v1.4.0 handoff

Updated December 7, 2026 (America/Phoenix).

## Project and authorization

- Repository: https://github.com/AzkabanAdmin/GuideWeaver
- Release: https://github.com/AzkabanAdmin/GuideWeaver/releases/tag/v1.4.0
- CurseForge project ID: **1857293**, configured in `GuideWeaver.toc`.
- Addon code at v1.4.0: `fe85ace3fbc4a647b7c2b6a339bc3042d90aed02`.
- User authorized pushing to GitHub, publishing to CurseForge, preparing gallery images, and updating the description.

## Verified results

- All **33 offline Lua test suites passed** via `scripts/run-tests.ps1`.
- `scripts/build-release.ps1` built `dist/GuideWeaver-v1.4.0.zip`.
- Original tag run failed: `No Git, SVN, or Hg checkout found.` Workflow lacked checkout.
- Fixed checkout/full history, explicit `contents: write`, manual release-tag input, and warning when `CF_API_KEY` is missing. Then updated checkout to current v7 after the first run reported a deprecated Node runtime.
- Run https://github.com/AzkabanAdmin/GuideWeaver/actions/runs/47963287946 succeeded, creating GitHub v1.4.0 with the addon ZIP and `release.json`. It skipped CurseForge because no key was configured.
- User then supplied an upload token. It was saved as GitHub Actions secret `CF_API_KEY`. Run https://github.com/AzkabanAdmin/GuideWeaver/actions/runs/47963577424 succeeded and explicitly logged the CurseForge upload to project 1857293 followed by `Success!`. GitHub assets were uploaded successfully too. Public approval status was not verified.
- Six gallery PNGs and a media ZIP are ready; see [MEDIA-HANDOFF.md](MEDIA-HANDOFF.md). Final images use Python crops, explicitly approved by the user, preserving real screenshot UI.
- The media ZIP is also attached to the GitHub v1.4.0 release so another AI/computer can download it without the ignored local screenshots.
- `branding/CURSEFORGE.md` removes the promise that upstream updates can never break compatibility and clarifies requirements and tested scope. This revised description still needs applying on the project website.

## Limits and remaining work

Tests run outside WoW with mocks. No new in-game smoke test was performed. Screenshots are supplied WoW Forever captures; Chapter Bridge uses the older capture. Upload acceptance is distinct from CurseForge moderation approval/public availability.

1. Upload six numbered PNGs from `branding/screenshots/curseforge-v1.4.0/` with the titles/captions in MEDIA-HANDOFF.md. The user asked for images they can upload; no gallery web edits were made.
2. Apply `branding/CURSEFORGE.md` and the short summary in MEDIA-HANDOFF.md on CurseForge. No project-description web edit was made: browser automation could not connect to its native pipe in this session. The prepared Markdown is committed for manual use.
3. Confirm supported game versions and moderation/public status in CurseForge.

## Retry only when needed

Check current runs/files first to avoid duplicate CurseForge uploads.

```powershell
gh secret list --repo AzkabanAdmin/GuideWeaver
gh run list --workflow release.yml --limit 5
gh release view v1.4.0
# Only if another upload attempt is needed:
gh workflow run release.yml --ref main -f release_ref=v1.4.0
```

Dispatch from `main` for this existing tag. Rerunning the original failed tag run uses its old workflow definition and will fail again. Do not move/recreate v1.4.0. For future code releases: update TOC version/changelog, run tests/build, commit and push main, then create/push a new annotated version tag.

## Credentials and references

Keep the upload token only in GitHub Actions secret `CF_API_KEY`; never in source or handoff text. Generate tokens at https://authors.curseforge.com/account/api-tokens and configure them at https://github.com/AzkabanAdmin/GuideWeaver/settings/secrets/actions.

- Upload API: https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api
- Packager: https://github.com/BigWigsMods/packager
- Checkout: https://github.com/actions/checkout
