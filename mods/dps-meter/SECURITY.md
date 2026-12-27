# DPS Meter security review

## Trust and data flow

The UE4SS Lua code reads the local HUD and writes samples to a bridge under `%LOCALAPPDATA%/Limakuu/dps-meter`. The companion launches as the current Windows user. A private two- or three-player lobby supplies the party size and the game controller’s authority determines the host. Each player checks an initially unchecked box. Pairing still requires separately sharing and entering an invite for each guest. The host sends a distinct one-use invite to each guest.

Each invite contains a Magic Wormhole code, expected loopback target, party size, and independent authentication secret. The companion only accepts the single expected forward and authenticates each loopback endpoint before sending frames. The host routes messages to guests who have joined with distinct in-run player numbers and the same roster. Before the whole room is ready, hello frames contain only in-run routing numbers. Live frames carry the routing numbers and three counters. Local game names label rows and are never put in the wire format. Steam IDs, account credentials, saves, and chat are outside the wire format.

## Findings and controls

| Area | Control |
| --- | --- |
| Consent and audience | No rendezvous process starts until the checkbox is on and a host or guest starts pairing. A live local consent lease, the agreed party size, matching rosters, and fresh peer frames are required. A participant’s disconnect ends the room. Turning the checkbox off removes the lease and sends a cancellation signal. |
| Port binding and peer verification | The companion uses ephemeral IPv4 loopback ports. It checks the forwarding offer before confirming it. Each side proves possession of the invitation secret with HMAC-SHA-256 over fresh nonces, then authenticates frames with a link key, direction, and monotonic sequence. Magic Wormhole provides internet forwarding. |
| Input handling | The companion validates invite and clipboard input before passing an argument list to a child process. It caps child output, handshake waits, socket writes, frame size, and frames read per tick. Frames with invalid authentication, unexpected rosters, or a changed or duplicate sender slot close the room. Numeric display clamps invalid and unavailable readings to a dash. |
| Local privacy | The bridge is inside the current user’s local application data folder and uses a single companion lock. Expiring leases and tokens prevent old snapshots from being reused. Clean shutdown removes bridge state. The game does not persist consent. |
| Installation and dependencies | The helper checks package files against a manifest, checks the exact pinned third-party archive or binary with SHA-256, stages before swapping, and backs up the mod during update or removal. It limits writes to the dps-meter payload and the minimum loader files for a fresh UE4SS install, and rejects linked root directories. Existing UE4SS settings and sibling mods are preserved. Install and Update can fetch the two pinned prerequisite archives from GitHub. Hash verification precedes extraction. The helper preserves existing UE4SS files and keeps the shared loader on uninstall. |
| Automatic startup | The Lua lobby launches a bundled VBS wrapper. The wrapper selects the running game by executable path, and the companion checks the selected process again. The wrapper uses the process-level RemoteSigned policy and inherits Windows policy enforcement. The game controls the companion’s lifetime. |

## Residual risks

- Invite holders are trusted participants. Codes can be forwarded or read from clipboard history, and a paired host can see and relay both guests’ stats. The protocol authenticates invite possession and binds display to routing IDs. It does not prove which person is holding an invite or whether a peer is reporting truthful stats. Use a private lobby with known teammates.
- An administrator, same-user process, or someone with write access to the game installation can affect local files, processes, and game state. The ZIP manifest verifies internal file consistency. It is not a signature or proof of publisher identity. Abrupt termination can leave expired local bridge files, clipboard history, or a forwarding child until the peer disconnects or the process exits.
- The relay and rendezvous services see connection metadata. Magic Wormhole 0.8.1 is pinned and its upstream release reports two security fixes. This review covers the integration. It does not independently audit the Rust binary, UE4SS, or the game. [Magic Wormhole release notes](https://github.com/magic-wormhole/magic-wormhole.rs/releases/tag/0.8.1)
- Magic Wormhole may reject or time out a pairing. Transport readiness and display attribution depend on Goobies 2 exposing the same positive, unique `PlayerId` values across peers. The target build’s metadata marks the field as replicated. [Unreal PlayerState documentation](https://dev.epicgames.com/documentation/en-us/unreal-engine/API/Runtime/Engine/GameFramework/APlayerState)

## Release checks

- The [component tests](tests/) use Lua 5.4 and Windows PowerShell 5.1. The installer test needs the built ZIP. Offline coverage includes default-off consent, role selection, malformed input, authenticated three-player routing over loopback, consent withdrawal, and install, update, and uninstall.
- For solo HUD and lobby checks, create an empty `solo-preview.txt` in `LimakuuDpsMeter/Scripts` before launch. Preview uses sample data and leaves the companion stopped. Remove the file before pairing.
- The [replication probe](dev/probe.lua) checks game updates. Its UE4SS folder is `LimakuuDpsMeterValidation` with an empty `enabled.txt`, the probe as `Scripts/main.lua`, and `dps_meter_stats.lua` beside it. An empty `capture.txt` in `Scripts` requests a capture. Keep captures in `local-storage/`.
- Live verification of the packaged build is pending. It covers default-off consent, partial opt-in, separate guest invites, attribution of remote stats on both guests, disconnects, lobby and gameplay transitions, keyboard and controller focus, contrast, and narrow HUD layouts.

On Goobies 2 v1.1.1, the local parser matched 256 HUD samples in a two-player run. Remote pawn reads returned zero DPS and no kill entry. A separate two-player prototype exchanged nonzero stats in both directions.
