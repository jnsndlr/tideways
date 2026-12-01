# CI and TestFlight delivery

## Pull request verification

Run `bash tools/fast_ci.sh` at the repository root with Godot 4.7.2 on PATH, or set GODOT_BIN to the editor executable. The script imports the project, runs focused rules tests and launches the game headlessly. Its exit status includes script and resource errors from Godot's output. GitHub Actions runs this same command on ready PRs, including stacked PRs, and again on merged main. Drafts skip the job. **Run workflow** starts the longer traffic checks. Check **Godot fast check** on the commit you intend to merge.

For changes to boarding or navigation, run the relevant diagnostics on the same commit and seed.

    python3 tools/check_road_traffic.py -- --seed=123 --frames=6000
    godot --headless --path . --fixed-fps 30 --script tests/traffic/vessel_soak_test.gd -- --seed=123 --frames=20000

The road check allows ten minutes and 8 MiB per log. Use its `--script PATH` option for a comparison probe that prints the same test pass marker.

Record overlap, grounding and stall results and compare with main. For touch, frame pacing or device-specific changes, record the physical iPad, build and observed behavior on the PR. See the [team workflow](workflow.md) for merge decisions.

## Cold-reopen evidence for a release

When a candidate changes company saves, loading, or the ferry and terminal states a save must preserve, attach a physical-iPad cold-reopen result to the release ticket before distribution. For other changes, keep the usual installed-build launch check. Use the same commit as the archive. The normal TestFlight build uses its ordinary game entry point.

Run `bash tools/stage_reopen_review.sh COMMIT company` to create a temporary project from that exact Git tree. Import the printed project with the release Godot version and export **iPad Playtest** as a Release build. The temporary project contains only the playtest preset. Use the existing playtest slot. Retain the ordinary player build for restoration, and back up its save and settings if present before installing the review build. The probes use a separate company slot.

| Changed behavior | Staging argument | Environment for the case | Launch phases |
| --- | --- | --- | --- |
| Crossing or paid onboard traffic | `company` | Opening map | record, resume |
| Edited three-stop route | `company` | `TIDEWAYS_REOPEN_ADD_GULLROCK=1` | record, resume |
| Second ferry operating | `company` | `TIDEWAYS_REOPEN_BUY_FERRY=1` | record, resume |
| Purchased ferry under tow | `company` | `TIDEWAYS_REOPEN_INBOUND_TOW=1` | record, resume, delivered |
| Ferry sold under tow | `outbound-sale` | `TIDEWAYS_REOPEN_OUTBOUND_SALE=1` | record, resume, departed |
| Lay Up ordered through ferry Operations | `lay-up` | `TIDEWAYS_REOPEN_LAY_UP=1` | record, resume, tied |
| Automatic tie-up between scheduled sailings (candidates containing the scheduled probe) | `scheduled-lay-up` | Opening map | record, resume |
| Shared-slip reassignment | `slip-reassignment` | Opening map | record, resume |

Set `TIDEWAYS_REOPEN_MAP=opening` for each row. Choose a fresh identifier for `TIDEWAYS_REOPEN_RUN` and keep it across all phases of that case. Launch with `--fixed-fps 30` and the listed `TIDEWAYS_REOPEN_PHASE`. For example, the first crossing launch on the release Mac is:

    xcrun devicectl device process launch --device "$DEVICE" --terminate-existing \
      --environment-variables '{"TIDEWAYS_REOPEN_RUN":"release_example","TIDEWAYS_REOPEN_MAP":"opening","TIDEWAYS_REOPEN_PHASE":"record"}' \
      com.paulhise.tideways.godot.playtest -- --fixed-fps 30

Before starting the next process, retrieve its report from the playtest app's data container. For the example recording:

    xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
      --domain-identifier com.paulhise.tideways.godot.playtest \
      --source Documents/reopen-release_example-opening-record.json --destination record.json

A completed report has `status` equal to `passed`. Match the run, map and phase, and check that each launch has a different process ID. Record the candidate SHA, iPad model and OS, phases, and observed ferry, traffic and ledger outcomes on the release ticket. Keep full player data local. Restore the ordinary playtest and compare the player's save and settings with the backup. The installed TestFlight launch check below still applies to the distributed build.

## Manual TestFlight delivery

Either Jon or Paul owns a delivery from archive through tester availability. Open a release ticket with the intended main commit, changes and tester group.

The shared game continues the existing **Tideways 3D** app (Apple ID `6829315477`, bundle `com.paulhise.tideways3d.graphicslab`, team `BC6278S7RY`). The TestFlight preset supports iPhone and iPad. The development app in [PR #6](https://github.com/jnsndlr/Tideways/pull/6) uses a separate identity.

1. On the release Mac, use Godot 4.7.2 with its matching iOS templates and Xcode with the team's signing account. In Godot's **Project → Export → TestFlight**, set the App Store team ID on this Mac. Godot stores it in the ignored local export credentials. Check the marketing version and choose an unused build number in App Store Connect. Keep generated files outside the game checkout.

       mkdir -p /tmp/tideways-release
       godot --headless --editor --path . --import
       godot --headless --path . --export-release TestFlight /tmp/tideways-release/Tideways.xcodeproj
       xcodebuild -project /tmp/tideways-release/Tideways.xcodeproj -scheme Tideways -configuration Release -destination 'generic/platform=iOS' -archivePath /tmp/tideways-release/Tideways.xcarchive -allowProvisioningUpdates archive

2. Open the archive in Xcode Organizer. Verify its identity, version, build and supported devices. Xcode archives with Apple Development under automatic signing and uses Apple Distribution for the App Store package. Choose **Validate App** for a rehearsal. If Organizer offers to create an app record, recheck the bundle and selected team. Record the validation result and any warnings. Use **Distribute App** for an authorized delivery.
3. Wait for processing, complete any required build metadata, and assign the processed build to the intended TestFlight group. For external testing, check beta review status when applicable.
4. Confirm the exact build is available to the group and install it through TestFlight for a launch smoke check. Record commit, version/build, group and result on the release ticket. Close the ticket after availability is confirmed.

If the candidate fails, record the failure and keep the previous usable build available. Ship a corrected candidate with a new build number. The hosted PR check covers code validation. Signing, uploading and tester distribution are manual.
