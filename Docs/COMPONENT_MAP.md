# Quran Component Map

This document maps the main views, components, pages, models, services, and utilities in the app.

## App entry points

| Platform | File | Role |
|---|---|---|
| iOS | `Sources/iOS/QuranIOSApp.swift` | iOS app entry point |
| iOS Live Activity | `Sources/iOS/QuranRecordingActivity.swift` | Recording Live Activity bridge |
| iOS Live Activity attributes | `Sources/iOS/QuranRecordingAttributes.swift` | Shared with the widget extension |
| macOS | `Sources/macOS/QuranApp.swift` | macOS app entry point |
| Widget extension | `Sources/RecordingWidget/QuranRecordingWidget.swift` | Live Activity widget UI |

## Reader feature

### Reader screen and navigation

| Component | File | Notes |
|---|---|---|
| `QuranReaderView` | `Sources/Shared/Features/Reader/QuranReaderView.swift` | Root reader screen, sidebar, sheets, page viewer, page-swipe fallback, macOS toolbar |
| `QuranReadingPage` | `Sources/Shared/Features/Reader/Pages/QuranReadingPage.swift` | Full-bleed Quran page canvas, vertical scrolling, selection/correction gestures |
| `HideTopScrollEdgeEffect` / reader modifiers | `Sources/Shared/Features/Reader/Utilities/ReaderViewModifiers.swift` | Disables the iOS 26 top scroll-edge blur |
| `QuranPageNavigation` | `Sources/Shared/Features/Reader/Utilities/QuranPageNavigation.swift` | Shared RTL page/slider mapping: rightward swipe advances, leftward goes back |
| `MacTrackpadPageSwipeMonitor` | `Sources/Shared/Features/Reader/Components/MacTrackpadPageSwipeMonitor.swift` | macOS trackpad horizontal swipe monitor |

### Reader chrome

| Component | File | Notes |
|---|---|---|
| `ReaderGradientScrims` | `Sources/Shared/Features/Reader/Components/ReaderGradientScrims.swift` | Top/bottom readability gradients over the full-bleed page |
| `QuranReaderTopBar` | `Sources/Shared/Features/Reader/Components/QuranReaderTopBar.swift` | Settings gear button, centred surah chip, right navigation/list button |
| `QuranReaderBottomBar` | `Sources/Shared/Features/Reader/Components/QuranReaderBottomBar.swift` | Bottom recitation bar, search button, page slider, next/arrow button; swaps to playback dock during recording |
| `QuranRecitationBar` | `Sources/Shared/Features/Reader/Components/QuranRecitationBar.swift` | Persistent recitation player bar with play/pause and reciter name |
| `ReciterSelectionView` | `Sources/Shared/Features/Reader/Components/ReciterSelectionView.swift` | Reciter selection sheet opened from the recitation bar |
| `QuranPageSlider` | `Sources/Shared/Features/Reader/Components/QuranPageSlider.swift` | Glass page-number drag scrubber with live destination preview |
| `AyahMarkersOverlay` / `AyahMarkerView` | `Sources/Shared/Features/Reader/Components/AyahMarkerView.swift` | App-owned end-of-ayah markers overlaid on the page canvas |
| `QuranAyahMarkerStyle` | `Sources/Shared/DesignSystem/AyahMarkerStyle.swift` | Central marker size, opacity, ring and numeral style |
| `SurahHeadersOverlay` / `SurahBannerView` | `Sources/Shared/Features/Reader/Components/SurahBannerView.swift` | App-owned ornamental surah banners placed at engine-reported surah header rows |
| `SurahBannerStyle` | `Sources/Shared/DesignSystem/SurahBannerStyle.swift` | Central banner sizing, border, opacity, and title formatting constants |
| `ReaderPlaybackDock` | `Sources/Shared/Features/Reader/Components/ReaderPlaybackDock.swift` | Recording/correction playback dock wrapper |
| `IdleControls` | `Sources/Shared/Features/Reader/Components/ReaderPlaybackDock.swift` | Idle-state microphone control inside the playback dock |
| `ReaderRecordingControls` components | `Sources/Shared/Features/Reader/Components/ReaderRecordingControls.swift` | `RecorderCard`, `RecordingDecisionControls`, `WaveformView` |
| `CorrectionControls` | `Sources/Shared/Features/Reader/Components/ReaderCorrectionControls.swift` | Correction playback, brushing, ayah-marker controls |
| `AyahAudioTrack` | `Sources/Shared/Features/Reader/Components/AyahAudioTrack.swift` | Waveform, ayah boundaries, playhead and seek gestures |

### iOS page curl

| Component | File | Notes |
|---|---|---|
| `QuranCoreImagePageCurl` | `Sources/iOS/Reader/QuranCoreImagePageCurl.swift` | Interactive Core Image page-curl controller, snapshots, pan handling, page commitment |
| `CurlRenderView` | `Sources/iOS/Reader/PageCurlRenderView.swift` | Metal-backed `CIFilter.pageCurlTransition()` display, with UIImageView fallback |
| `PageCurlContainerController` | `Sources/iOS/Reader/PageCurlRenderView.swift` | Hosts the live page and curl overlay |
| `PageCurlPageHost` | `Sources/iOS/Reader/PageCurlPageHost.swift` | Live page SwiftUI host and UIKit long-press word selection |

## Design system

| Component | File | Notes |
|---|---|---|
| `GlassCircleButton` | `Sources/Shared/DesignSystem/GlassComponents.swift` | Explicit-diameter circular glass button with press-hold expansion in place and drag release bounds; used for settings, menu, search, next, etc. |
| `GlassIconButton` | `Sources/Shared/DesignSystem/GlassComponents.swift` | `GlassCircleButton` with an SF Symbol and accessibility label; slightly larger diameter/glyph via `GlassButtonMetrics` |
| `GlassActionButton` | `Sources/Shared/DesignSystem/GlassComponents.swift` | Text/icon glass or bordered action button |
| `QuranGlassPanel` | `Sources/Shared/DesignSystem/GlassComponents.swift` | Glass panel/pill container |
| `quranGlassSurface(in:)` | `Sources/Shared/DesignSystem/GlassComponents.swift` | Native liquid glass on iOS/macOS 26 with `.ultraThinMaterial` fallback |
| `quranGlassBubblePress` | `Sources/Shared/DesignSystem/GlassComponents.swift` | Shared anchored press/drag bubble expansion, brightness, lift, and spring-back for glass controls |
| Theme colors/helpers | `Sources/Shared/DesignSystem/QuranTheme.swift` | `quranAccent`, reader background, light paper, `Color.quranReaderInk`, `Color.quranReaderPaper` |

## Modals and secondary pages

| Component | File |
|---|---|
| `QuranLocatorView` | `Sources/Shared/Features/Locator/QuranLocatorView.swift` |
| `QuranSearchView` | `Sources/Shared/Features/Search/QuranSearchView.swift` |
| `QuranProgressView` | `Sources/Shared/Features/Progress/QuranProgressView.swift` |
| `StatsGrid` | `Sources/Shared/Features/Progress/StatsGrid.swift` |
| `AyahActionView` | `Sources/Shared/Features/AyahActions/AyahActionView.swift` |
| `NoteEditorView` | `Sources/Shared/Features/AyahActions/NoteEditorView.swift` |
| `CreditsView` | `Sources/Shared/Features/AyahActions/CreditsView.swift` |
| `RecitationsList` | `Sources/Shared/Features/Recitations/RecitationsList.swift` |
| `RecitationHistoryView` | `Sources/Shared/Features/Recitations/RecitationHistoryView.swift` |
| `QuranSettingsView` | `Sources/Shared/Features/Settings/QuranSettingsView.swift` |
| `SettingsSidebarDrawer` | `Sources/Shared/Features/Settings/SettingsSidebarDrawer.swift` |
| `SettingsIconTile` / `SettingsInfoRow` / `SettingsDetailRow` / `SettingsActionRow` | `Sources/Shared/Features/Settings/SettingsRows.swift` |

## Models

| File | Contents |
|---|---|
| `Sources/Shared/Models/QuranReaderModel.swift` | Core observable reader state, init, page loading/navigation, derived reader state, search selection entry |
| `Sources/Shared/Models/QuranReaderModel+Recording.swift` | Recording, reference audio playback, correction and mistake-brush flows |
| `Sources/Shared/Models/QuranReaderModel+Routine.swift` | Routine actions, sessions, bookmarks, notes, progress, sync hooks |
| `Sources/Shared/Models/QuranReaderModel+Canvas.swift` | Canvas/theme configuration, selection hit-testing and highlighting, persistence |
| `Sources/Shared/Models/QuranModels.swift` | Codable domain models and enums (`AyahReference`, `QuranStudyArchive`, markers, notes, sessions, etc.) |
| `Sources/Shared/Models/QuranReciter.swift` | Available reference reciter metadata |

## Services

| File | Role |
|---|---|
| `Sources/Shared/Services/QuranContentRepository.swift` | Bundled page data/atlas loading and bundle validation |
| `Sources/Shared/Services/QuranStorage.swift` | Storage paths and file location helpers |
| `Sources/Shared/Services/QuranDeviceSync.swift` | DeviceSyncDatabase-backed local Mac authority / iPhone replica sync coordinator |
| `Sources/Shared/Services/QuranSyncRecordMapper.swift` | Maps Quran study archive entities and recording audio assets to/from sync records |
| `Sources/Shared/Models/QuranReaderModel+DeviceSync.swift` | Applies received sync records to the reader archive and persists projections |
| `Sources/Shared/Services/QuranRoutineProvider.swift` | Productivity routine/provider integration |
| `Sources/Shared/Services/RecitationAudioService.swift` | Recording, playback, waveform, metering, and audio session handling |
| `Sources/Shared/Services/ReferenceAudioProvider.swift` | Reference recitation download/cache provider |

## Commands and terminal tooling

| File | Role |
|---|---|
| `Sources/Shared/App/QuranCommands.swift` | macOS menu commands (Next Page, Previous Page, etc.) |
| `justfile` | Build/test/run recipes for macOS and iOS Simulator |
| `tools/apple-app.sh` | Shared simulator/device/macOS build, install, and launch tooling |

### Simulator commands

```bash
just setup-sim                      # Boot and open Simulator.app
just sim-list                       # List available iPhone simulators
just run-sim                        # Build, install, launch QuranIOS
just sim                            # Alias for run-sim
just build-sim                      # Build for Simulator only
just test-sim                       # Run iOS tests on Simulator
IOS_SIMULATOR_NAME="iPhone 16 Pro" just run-sim
```
