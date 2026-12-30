# Changelog

[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) · [Semantic Versioning](https://semver.org/) · [Conventional Commits](https://www.conventionalcommits.org/).

## [v0.4.0] (2026-12-29)

### Added

- Added direct Steam sharing between every pair of teammates, with automatic reconnection during runs.
- Added Total DMG for each player.

### Changed

- Moved everyone’s stats into a top-left table independent of the player cards.
- Kept sharing enabled between runs with the same party.
- Updated the installer to clean up old pairing files during Update and Uninstall.

### Removed

- Removed Magic Wormhole, the background companion, and invite codes.

## [v0.3.0] (2026-12-26)

### Added

- Added a right-side stats panel for when teammate health bars were unavailable.
- Added diagnostics for stalled or ended sharing.

### Changed

- Fixed HUD refresh crashes and incorrect teammate names. Removed duplicate names below a single health bar.
- Preserved pairing during run startup and began sampling before the HUD loaded.
- Paused and resumed sharing through brief interruptions, cleared stale readings, and reported timeouts.
- Stopped the Windows companion from flashing a command window.

## [v0.2.0] (2026-12-26)

### Added

- Added a banner image.

### Changed

- Renamed seedeeps to DPS Meter and updated the installer to back up and replace earlier betas.
- Cleared stale pairing status and invite codes when players re-enabled sharing.
- Preserved the sharing selection in the lobby and hid pairing controls in submenus.
- Adopted Goobies 2’s native button and text styles for pairing.
- Simplified the installation and pairing instructions and moved verification and data-sharing details to the supporting docs.

## [v0.1.1] (2026-12-26)

### Changed

- Fixed UE4SS setup on clean installations.
- Kept startup errors visible until players pressed Enter and documented how to unblock the ZIP before extraction.

## [v0.1.0] (2026-12-26)

### Added

- Released the first seedeeps beta.

## [v0.0.1] (2026-12-25)

### Changed

- Initialized the project.
