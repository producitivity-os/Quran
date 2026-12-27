# Quran — agent notes

SwiftUI multiplatform Quran reader: `Quran` (macOS) and `QuranIOS` (iOS). Both targets compile `Sources/Shared`; platform entrypoints live in `Sources/macOS/QuranApp.swift` and `Sources/iOS/QuranIOSApp.swift`. `Sources/Shared/QuranReaderModel.swift` is the single `@MainActor @Observable` app model (reader, study archive, recording, search, sync); views get it via `.environment(model)`.

## Build and test

Use `just` recipes from this directory. Every recipe regenerates the Xcode project with XcodeGen first.

- `just test-macos` — macOS unit tests (`QuranTests` only; scheme also builds `QuranTests`).
- `just test-sim` — builds/boots an iPhone simulator via `../../tools/apple-app.sh`, runs `QuranIOSTests` and `QuranIOSUITests` (UI test needs the simulator and bundled data).
- `just build-macos`, `just run-macos` (signed), `just build-sim`, `just run-sim`, `just release`, `just install-macos`.
- Device builds (`build-device`, `run-device`, `install-ios`) need a USB iPhone; override selection with `IOS_SIMULATOR_NAME`, `IOS_DEVICE_ID`, `APPLE_TEAM_ID`. Use `just install` / `just install macos` for macOS and `just install ios` for the USB iPhone.
- Single test: run `just generate`, then `xcodebuild -project Quran.xcodeproj -scheme Quran -configuration Debug -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode test CODE_SIGNING_ALLOWED=NO -only-testing:QuranTests/QuranStorageTests/<testName>`.

## Gotchas

- **`Quran.xcodeproj` is generated from `project.yml`.** Edit `project.yml` (sources are directory paths, so new files under `Sources/Shared` are picked up) and run `just generate`; do not hand-edit `project.pbxproj` or schemes.
- **`Resources/QuranData` is gitignored and required at runtime.** It must contain all 604 `NNN.qvp` pages, `NNN.words.json` sidecars, and `atlas.qva` (copied into the app bundle). Missing/incomplete data fails `QuranPageSource.validateBundle()` and tests that instantiate `QuranReaderModel`. It is not downloaded by any recipe.
- macOS is arm64-only with `CODE_SIGNING_ALLOWED=NO` for unsigned build/test; `run-macos`/`install-macos` use signed builds because the app is sandboxed (network client/server + app group entitlements in `Sources/macOS/Quran.entitlements`).
- `QuranEngine` is pinned to exact version 0.6.0 (provides `QvpKit`); `ProductivityRoutineKit` and `ProductivitySyncKit` are local packages in `../../packages`. Changes to routine provider metadata/catalog or sync lanes belong in those sibling packages, not here.

## Domain constraints

- Bundle data is loaded through `QuranPageSource` (`Sources/Shared/QuranContentRepository.swift`), which checks both `QuranData/` and the bundle root because test bundles lay resources out differently. Search builds its index lazily from every page's words JSON, folding Arabic diacritics.
- `QuranStudyArchive` (version 4) is decoded with `decodeIfPresent` defaults and `RecitationSession` keeps newer fields optional so older archives still load; the tests explicitly cover v2 archives and missing `ayahMarkers`. Preserve this backward-compatible decoding when adding fields. Legacy `recitations.json` is migrated idempotently into `study-state.json`.
- User deletions are tombstones (`archivedAt`), not physical removals. Sync (`QuranSyncSnapshot.merge`) resolves by `updatedAt`; `pendingRecording` is deliberately excluded from sync snapshots until saved. Keep tombstones and timestamps intact.
- Persistence is an actor (`QuranStudyStore`) writing `study-state.json` under `Application Support/Productivity OS/Quran`; `QuranReaderModel.schedulePersistAndSync` serializes saves and then triggers sync. Recordings live in `Recordings/`; reference audio is cached for 7 days from `verses.quran.foundation`.
- Device sync uses `ProductivitySyncKit.PairedDeviceSyncService` (`SuiteSyncApp.quran`), desktop role on macOS and phone role on iOS; it is disabled when `XCTestConfigurationFilePath` is set. Pairing UI exists only on iOS (`QuranSettingsView`).
- Routine integration uses provider id `com.productivitysuite.quran` from `ProductivityRoutineKit`'s catalog and URL scheme `productivity-quran`; the iOS Live Activity widget (`Sources/RecordingWidget`) links to `productivity-quran://recording` through `Sources/iOS/QuranRecordingAttributes.swift`, which is compiled into both the iOS app and widget extension.
- Tests in `Tests/` are shared by macOS and iOS test targets; use the existing `#if os(iOS) @testable import QuranIOS #else @testable import Quran #endif` pattern. `UITests/` targets only `QuranIOS`.
