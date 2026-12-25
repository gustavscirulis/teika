# Changes

Meaningful changes are recorded here in the same PR as their implementation.
IDs are permanent. Release manifests snapshot entries; do not delete entries after
submission. `./run.sh changes` distinguishes pending, prepared, submitted, and
distributed work. This is the complete audit trail. Public notes are authored
separately, combine related work, and focus on benefits customers care about.

This ledger starts after public **1.0.3 (5)**, whose source baseline is
`f420a77886a2a07e14a32298c83fae1787762c84`. Saved-note editing already shipped
in that version and is not an unreleased change. The initial backfill was checked
against `f420a77..d5344f9` (PR #9).

## Added

- [automatic-task-exports] Optionally turn each new voice note into a task in Things or Apple Reminders; existing notes and later edits are not exported.
- [task-export-settings] Choose Off, Things, or Apple Reminders in Notes Settings, with Things Inbox/Today and Reminders list and No date/Today controls.
- [persistent-task-delivery] Keep delivery progress for iPhone and Watch notes, with background Watch notes waiting until Teika is open and idle.
- [watch-corner-recording-complication] Start a recording from a corner complication on your Apple Watch face.
- [obsidian-vault-export] Optionally save each new note into an Obsidian vault folder as its own Markdown file, named and filled from the vault's Unique note creator and template settings; edits in Teika update the file until it is changed in Obsidian.

## Changed

- [veil-orb-site] Show the app's new voice-reactive orb on the website and in its social preview image.
- [veil-recording-orb] The new particle orb on iPhone and iPad moves gently at rest and ripples with your voice while recording.

- [obsidian-destination-picker] Choose Obsidian from the same Add notes to picker as Apple Reminders and Things, with vault setup shown when Obsidian is selected.
- [concise-note-task-site-copy] Shorten the homepage's combined saved-note and task-export description.
- [current-release-site-copy] Describe submitted features in the present tense and combine clipboard, saved-note editing, and optional task exports into one homepage step; make this the default release copy policy.
- [obsidian-export-privacy] Document optional transcript writes to a chosen Obsidian vault folder, the files Teika reads there, its storage-provider sync, and the locally stored bookmark and file details.
- [obsidian-export-site-help] Explain Obsidian vault setup, overrides, edits, and disconnecting on the website and in the README.
- [reminders-first-release-presentation] Lead with Apple Reminders in release notes, store and website descriptions, and the first integration screenshot on iPhone and iPad.
- [task-export-privacy] Document optional note-text transfers to Things and Apple Reminders, their sync services, permissions, and local delivery tracking.
- [task-export-site-help] Explain task integrations, delivery recovery, and destination choices on the website and in support documentation.

## Fixed

- [durable-watch-recording-handoff] Recover interrupted Apple Watch transfers and keep tracking queued recordings so Teika can report failures.
- [recover-unsaved-phone-transcripts] Show when an iPhone note could not be saved and let people retry or copy the text.
- [preserve-current-dictation-clipboard] Keep a fresh iPhone dictation on the clipboard when an older Watch note finishes during recording.
- [reduce-recording-and-library-work] Decode Watch audio off the main thread and reduce work when revealing, searching, editing, and exporting notes.

- [store-description-and-screenshot-order] Explain saved-note editing and optional Apple Reminders or Things tasks in the main App Store description, and show Settings last in the iPhone and iPad screenshot sets.

- [task-delivery-recovery] Recover failed deliveries with Retry or Skip, and require confirmation before retrying an unconfirmed task to avoid duplicates.
- [task-description-content] Avoid repeating a complete task title in its description while preserving extra lines, truncated titles, and a marked excerpt for transcripts beyond Things' limit.

## Internal

- [pin-release-test-simulator] Allow a specific available simulator for native validation and run tests serially to limit memory use.
- [ipad-recording-capture] Include the recording screen first in the iPad App Store screenshot set.

- [veil-dialkit-defaults] Apply the tuned Veil cloud scale, density, dispersion, drift, falloff and glow defaults in the iPhone Debug Orb panel.
- [veil-recording-dynamics] Give Veil separate idle and recording speeds, smoother phrase movement and faster syllable response in the iPhone Debug build.

- [procedural-orb-fields] Replace the first Debug orb studies with three denser, audio-responsive Metal particle fields and adjustable filament glow.
- [local-debug-build-inputs] Build from a local copy of synced Debug inputs, keep build logs, and defer the iPhone connection to installation.
- [run-picker-wireless-refresh] Keep the run picker within terminal bounds and add a longer wireless device scan on refresh.
- [detect-debug-signing-team] Automatically select a single local Apple Development team for physical-device Debug builds, preserving explicit overrides.
- [direct-run-destination-discovery] List simulators and physical devices independently with timeouts, skipping duplicate simulator records that would incorrectly require signing.
- [orb-motion-studies] Compare three monochrome iPhone orb designs and preview voice response in Debug DialKit.

- [stabilize-destination-ui-tests] Wait for Notes navigation to settle before opening Settings and run the connected vault test with isolated fixture data.
- [noninteractive-destination-test-input] Isolate destination tests from Terminal input so the remembered-device test can run unattended.

- [prefer-standard-validation-runtimes] Run release tests on standard iOS and watchOS simulator runtimes when available to avoid stalling on device-specific variants.
- [obsidian-export-regression-coverage] Run the Obsidian export tests in the macOS export test package, including a concurrent edit during an update and a relaunch after Teika is killed mid-create.
- [reuse-upload-validation-for-site] Reuse the uploaded build's exact passed native validation before website publication, checking source, resolved dependencies, Xcode, and positive iOS/Watch counts without resolving packages again.
- [single-command-release-guidance] Recommend the combined publish command in CLI help, upload completion, timeout recovery, and the normal-Terminal fallback so releases do not require separate upload and submit commands.
- [submit-before-release-publication] Require verified App Store review submission before merging the release PR or deploying the website, while preserving resumable submission records if website publication fails.
- [app-store-screenshot-display-type] Use Apple's supported iPhone screenshot display identifier, including when resuming already-reviewed plans, without changing captured images or upload receipts.
- [opaque-store-screenshot-export] Export fully opaque simulator PNGs as RGB for App Store screenshots, verifying identical pixels and dimensions and rejecting real transparency.
- [compatible-screenshot-simulators] Fall back to a compatible simulator model and runtime when the newest runtime rejects an App Store screenshot device.
- [settings-navigation-ui-test] Locate the system back control by its identifier so Settings navigation validation also works when iOS places it in a separate toolbar.
- [export-regression-coverage] Add regression coverage and a macOS validation command for Things/Reminders exports, note persistence, and migration.
- [autonomous-release-workflow] Track changes and release assignments, author grouped customer-facing notes separately from the full ledger, preserve resumable release evidence, automate App Store metadata and review submission, capture screenshots, and publish website updates through the existing Git deployment.

## Releases

See `releases/<version>/release.json` for the exact selected changes and Apple
submission/distribution state. Website publication is recorded independently.
