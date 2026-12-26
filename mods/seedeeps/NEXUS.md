# Nexus Mods submission notes for seedeeps

Use the manual-install ZIP for staff review. It includes the AGPL-licensed Lua, PowerShell, and launcher source, license text, and installation instructions. Both dependencies come directly from their upstream releases. The mod uses the game’s existing HUD widget classes and assets at runtime. The ZIP contains only seedeeps source and documentation, plus the empty UE4SS enable marker.

## Internet functionality

Nexus Mods asks authors of tools that need internet communication to explain why to staff and provide source. For seedeeps, the game doesn’t reliably replicate a teammate’s current DPS, max DPS, or kills. The companion exchanges those three counters and temporary in-run player numbers in a private two- or three-player run. It starts automatically and only opens a pairing connection after lobby opt-in and an explicit invitation. Everyone in the run must opt in and pair before live stats are shared. For three players, the game host forwards numbers between paired guests. See the [security review](SECURITY.md) for network boundaries and residual risks. On Install or Update, the helper can download the two required dependencies from pinned official releases. It verifies both downloads and supports local archives. The Lua code reads local stats and renders the HUD. It does not change combat, player progression, saves, or game networking.

Provide the exact ZIP’s sources to Nexus Mods staff at `support@nexusmods.com` and disclose both the opt-in pairing traffic and the installer’s dependency downloads. Request review of the download behavior before submission. Keep publication pending staff review and the live host-and-two-guests checks in the security review. The prototype transport was verified in both directions in a private run, and the integrated HUD was checked in solo preview. [Nexus Mods File Submission Guidelines](https://help.nexusmods.com/article/28-file-submission-guidelines)

## Mod page fields

- Select Goobies 2 and the closest HUD or user-interface category offered. If Nexus Mods does not list the game, its web draft flow accepts a new-game request and requires a working mod that meets the submission guidelines. [How to add a game to Nexus Mods](https://help.nexusmods.com/article/104-how-can-i-add-a-new-game-to-nexus-mods)
- Use `seedeeps - Manual Install` as the main file name and match the file version to the component release. List UE4SS v4.0.0 and Magic Wormhole 0.8.1 with their upstream links under requirements, and enable the requirements prompt where available. Keep mod manager downloads disabled for this package because the package uses a local PowerShell installer and external prerequisites. [Best Practices for Mod Authors](https://help.nexusmods.com/article/136-best-practices-for-mod-authors)
- Use the install guide for the supported build, two- or three-player limit, prerequisites, and opt-in data exchange. Use screenshots of the actual mod if adding media.
- Disclose Codex involvement in the runtime code, tests, packaging, and documentation. Review the full development history before choosing the in-mod AI tag. Use **AI-Generated Content** if AI generated most of the code or UI. **AI Assisted** requires evidence of developer-led work and a description of the tools and retained AI output. Apply **AI Media** if using AI-authored mod-page text or other AI-generated page media. [Nexus Mods AI Policy Changes](https://help.nexusmods.com/article/180-ai-policy-changes-2026)
- Set the file’s reuse, forking, and AI tool permissions consistently with the existing AGPL-3.0-or-later license. Credit the separate dependencies using the upstream links in the install guide.

## Archive and API compatibility

The manual-install file is a standard, unencrypted ZIP with no nested archives. Use it for the main download. The private `seedeeps-party-hud.zip` kit contains another ZIP, which Nexus Mods’ scanner rejects. [Nexus Mods archive and quarantine guidance](https://help.nexusmods.com/article/117-premium-membership-faq)

The v3 upload API handles archive transfer and file metadata. Creating a file through the API requires an existing Nexus mod ID, and creating a new version requires an existing file ID. Nexus Mods’ GitHub Action instructions use the website for the initial mod page and first file. [Nexus Mods API v3 documentation](https://api-docs.nexusmods.com/#section/Overview) · [Official Nexus Mods upload action](https://github.com/Nexus-Mods/upload-action)

For future API updates, transfer the same ZIP that passed release testing. This package fits within the 100 MiB single-part limit. The upload session takes the ZIP filename, size in bytes, and hex MD5 of the exact ZIP. The transfer uses that filename in `Content-Disposition` and the same digest in base64 for `Content-MD5`. For the file record, use category `main`, the component release version, `allow_mod_manager_download: false`, and `primary_mod_manager_download: false`. These values belong to the upload request and file record. [Nexus Mods API v3 documentation](https://api-docs.nexusmods.com/#section/Overview)

## GitHub Marketplace upload action

The Marketplace action `Nexus-Mods/upload-action` at `v1.0.0-beta.11` adds a version to an existing Nexus file. The first submission creates the mod page and main file through the website. After that, the file ID is available in the file’s **Advanced** details or on **Manage Files**. [Upload to Nexus Mods on GitHub Marketplace](https://github.com/marketplace/actions/upload-to-nexus-mods)

For a future stable release, provide the exact ZIP promoted from beta as `filename` and the seedeeps release version as `version`. The action accepts the ZIP as-is and uses multipart upload, so the single-part MD5 fields above do not apply. [Released action source](https://github.com/Nexus-Mods/upload-action/blob/v1.0.0-beta.11/src/index.ts)

Limakuu releases one component at a time. In any shared release workflow, select the component by its catalog ID, such as `mods/seedeeps`, and resolve that component’s promoted ZIP, version, and Nexus file ID together. Keep separate Nexus mod and file IDs for each component so a release updates the intended listing.

| Action input | Value for seedeeps |
| --- | --- |
| `api_key` | A GitHub Actions secret for the Nexus API key |
| `file_id` | The existing Nexus main file ID |
| `filename` | Runner path to the promoted manual-install ZIP |
| `version` | The seedeeps component release version |
| `display_name` | `seedeeps - Manual Install` |
| `category` | `main` |
| `allow_mod_manager_download` | `false` |
| `primary_mod_manager_download` | `false` |
| `show_requirements_pop_up` | `true` |
| `update_mod_version` | `true` for the stable main file |

To publish release notes with the file update, pass the component changelog entry as `changelog` and the Nexus mod page ID as `mod_id`. The action returns the new file version ID as `version_id`. [Released action inputs and outputs](https://github.com/Nexus-Mods/upload-action/blob/v1.0.0-beta.11/action.yml)
