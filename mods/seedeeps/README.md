# seedeeps

**Planned** · `mods/seedeeps` · UE4SS folder `LimakuuSeedeeps`

seedeeps is a party DPS meter for Goobies 2. It will show each player’s current DPS, highest DPS and kill count using the game’s own values and reset rules. The solo HUD will stay unchanged.

## First test

Use the Windows retail build and UE4SS v4.0.0 as the initial test target. There is no installable script yet. Record the game build, HUD settings and loader version for each test.

1. Find the values feeding the local statistics widget. Compare them with the native display during a burst, an idle interval and a kill.
2. In a private test with a host and two guests, compare every player's readout with what the other two machines can see. Test guest-to-guest visibility explicitly. A visible roster alone does not prove that stats replicate.
3. Check a portal, death, revival and a second run. Verify that zero stays distinct from a missing field and that a peak between samples is preserved.

Use a local HUD extension only if all three values are available to each viewer. If any are missing, record which fields and roles are affected before proposing a separate synchronization mechanism. Never substitute team totals or estimate peak DPS from periodic samples.

Keep diagnostic output under the ignored `local-storage/` directory. Use synthetic names and numbers in fixtures. Keep developer probes separate from distributable scripts.

## License

Copyright © Lumikeiju. Licensed under the [GNU Affero General Public License, version 3 or later](../../LICENSES/AGPL-3.0-or-later.txt).
