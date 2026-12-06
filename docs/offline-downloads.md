# Offline Downloads & Data Management Architecture

This document centralizes all upstream Swiftfin discussions, issues, historical pull requests, community feedback, cross-client patterns, and the end-to-end architecture for Swiftfin's offline download system.

---

## 1. Centralized Literature & Prior Art

### 1.1 Swiftfin GitHub Issues & Discussions

| Source | Status | Key Takeaways & Requirements |
| --- | --- | --- |
| [#57 — Local Downloads](https://github.com/jellyfin/Swiftfin/issues/57) | Open (Epic) | Master tracking issue since 2021. Highlights user demand for in-app offline playback, downloaded checkmark/arrow badges on posters, Finamp-style Offline Mode toggle, Plex-style auto-download of latest TV episodes, server-transcoded lower resolution downloads (e.g. 4K → 720p/480p), and offline watch-state synchronization back to Jellyfin. |
| [Discussion #364 — Downloading/Offline Mode Roadmap](https://github.com/jellyfin/Swiftfin/discussions/364) | Open | `@LePips`'s original multi-stage roadmap: basic download/offline/local-first playback → series/season hierarchy & size/ETA stats → multi-version media source selection & external subtitle downloads → alternate transcoded qualities & localization. Also clarifies Jellyfin's firm no-DRM stance: adhere to server `enableContentDownloading` / `canDownload` permissions and keep downloads user-accessible via Files.app. |
| [#1784 — `DownloadManager` and Metadata Storage](https://github.com/jellyfin/Swiftfin/issues/1784) | Open | Queue from `BaseItemDto` (single items and containers with children), capture parent metadata & artwork (Episode → Season → Series), pause/resume/delete, persist queue state across restarts in `SwiftfinStore` (CoreStore), store metadata & images locally for offline views & `FilterViewModel`, logical folder hierarchy. Community fork `Braypolk/Swiftfin` demonstrated human-readable folders, service separation, and exponential backoff retry. |
| [#1785 — `DownloadManager` Download Options](https://github.com/jellyfin/Swiftfin/issues/1785) | Open | Separate direct (original) vs. transcoded download flows; `DownloadOptions` capturing quality/bitrate, `DeviceProfile`, and selected `MediaSource` (selected version on `ItemView`, default/first for batch/container downloads); persist `DownloadOptions` with metadata; support re-downloading with new options; playable in Swiftfin's player. |
| [#1787 — `ItemView` Download UI & Options](https://github.com/jellyfin/Swiftfin/issues/1787) | Open | State-reactive download control in `ItemView` showing live progress and state-appropriate menu actions: Not Downloaded (quality selection) → Downloading (Pause/Cancel) → Paused (Resume/Cancel) → Failed (Retry/Cancel) → Completed (Delete/Manage). Must match native Swiftfin design language. |
| [#1788 — `DownloadManager` Advanced Management & Edge Cases](https://github.com/jellyfin/Swiftfin/issues/1788) | Open | Background `URLSession` persistence & app restart/reboot recovery; ordered queue with configurable concurrency limit (default 2–3); automatic policy gating for Wi-Fi-only / cellular restrictions, Low Power Mode / battery, and low disk space; transient retry with backoff; structured event logging with item ID, status, and error; startup storage integrity checks (missing files auto-requeue online / marked missing offline, server-deleted cleanup, corrupt file detection); public `pauseAll`, `resumeAll`, and recovery APIs. |
| [#1789 — Downloads `ItemView` & `PagingLibraryView`](https://github.com/jellyfin/Swiftfin/issues/1789) | Open | Reuse Swiftfin's existing `ItemView` and `PagingLibraryView` / `ItemLibrary` for offline browsing, local filtering/sorting, local images, and offline playback; hide server-dependent actions (metadata editing, subtitle upload/search, refresh, server delete); route to Downloads automatically when offline and downloads exist. |
| [#1810 — `ItemViewable` Protocol](https://github.com/jellyfin/Swiftfin/issues/1810) | Closed | Superseded by the `ContentGroup` / `ItemContentGroupProvider` architecture (from PR #1752), allowing `BaseItemDto` + `ItemStore` to power `ItemView` directly without duplicating views. |
| [#1654 — `CoreStore` vs `SwiftData`](https://github.com/jellyfin/Swiftfin/issues/1654) | Closed | Confirms Swiftfin stays on CoreStore (`SwiftfinStore`) rather than SwiftData. Explicitly notes marking local download directories with `isExcludedFromBackup = true` so offline media is never uploaded to iCloud Backup. |
| [jellyfin-meta #66 — Transcoded Downloads](https://github.com/jellyfin/jellyfin-meta/discussions/66) | Discussion | Explains server-side constraints: `/Items/{itemId}/Download` serves raw original files; transcoded downloads use existing playback info / progressive non-HLS stream endpoints. Notes MKV SeekHead issues on ExoPlayer vs. MPV's ability to handle both MKV/MP4 and the importance of progressive MP4/H.264/AAC profiles for universal playability. |
| [r/JellyfinCommunity (`1m0bk1w`)](https://www.reddit.com/r/JellyfinCommunity/comments/1m0bk1w/does_swiftfin_allow_downloading_items/) | Community | Confirms downloads remain the #1 gap causing users to rely on Streamyfin, Jellyfin Mobile, Infuse, or VLC on iOS. |

### 1.2 Historical Swiftfin Pull Requests

| PR | Outcome | Lessons Incorporated |
| --- | --- | --- |
| [#362](https://github.com/jellyfin/Swiftfin/pull/362) | Closed (2022) | Early pre-alpha proof of concept; highlighted need for clean local-vs-online player separation and relational parent/child lifecycle (comment by Finamp author `@UnicornsOnLSD`). |
| [#999](https://github.com/jellyfin/Swiftfin/pull/999) & [#1065](https://github.com/jellyfin/Swiftfin/pull/1065) | Closed (2024–2025) | Demonstrated risks of duplicating `ItemView` hierarchies and bypassing `BaseItemDto` / `UserSession` scoping. |
| [#1674](https://github.com/jellyfin/Swiftfin/pull/1674) | Closed (2025) | Feedback from `@LePips`: match Swiftfin's native UI style instead of ad-hoc floating cards; split clean service boundaries. |
| [#2012](https://github.com/jellyfin/Swiftfin/pull/2012) | Closed (Aug 2026) | Written by `@JPKribs` against Swiftfin's modern `ContentGroup` / `ItemLibrary` / `MediaPlayerManager` architecture. Demonstrated `StoredValues` persistence, local `FilterViewModel` filtering, companion subtitle/image/trickplay downloads, local playback resolution, and local `UserData` updates. Noted gap: server does not set `canDownload = true` on container items (`Series`, `Season`, `BoxSet`, `Playlist`, `Folder`), which Jellyfin Web handles via `user.policy.enableContentDownloading`. |
| [#2286](https://github.com/jellyfin/Swiftfin/pull/2286) | Merged (Sep 2026) | Removed legacy pre-alpha download stubs, leaving a clean slate plus `FileManager.availableStorage`, `URL.sizeOnDisk`, `BaseItemDto.canBeDownloaded`, and `Info.plist` `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace`. |

### 1.3 Cross-Client Inspiration

- **Jellyfin Web (`jellyfin/jellyfin-web`)**:
  - Uses `GET /Items/{itemId}/Download` for raw direct files.
  - Defines `DOWNLOAD_ALL_TYPES = [BoxSet, MusicAlbum, Season, Series]` gated on `user.Policy.EnableContentDownloading`, resolving child episodes/items recursively and filtering by `item.CanDownload`.
- **Jellyfin iOS (`jellyfin/jellyfin-ios`)**:
  - Transforms playback `DeviceProfile` via `toDownloadProfile` (stripping `.hls` transcoding profiles so Jellyfin returns a single progressive downloadable file).
  - Calls `reportPlaybackStopped` with the transcode `playSessionId` after transcoded download completion/cancellation so the server cleans up temporary transcode files.
  - Stores downloads in `Documents/Downloads/...` exposed to Files.app and prunes empty parent directories on deletion.
- **Streamyfin (`streamyfin/streamyfin`)**:
  - Uses native background `URLSession` for resilient downloads across app suspension.
  - Implements per-user `OfflineProgressSync` queue flushed automatically on reconnect and foregrounding so offline watch progress never leaks between accounts or sits unsynced.
- **Finamp (`jmshrv/finamp`)**:
  - Explicit **Offline Mode** switch and parent-child dependency tracking so removing one container never deletes media still referenced by another container or manual pin.
- **Spotify (UI/UX & Smart Data Management)**:
  - **Circular download state/progress button**: outline arrow (idle) → circular progress ring with stop/pause center (active) → solid filled checkmark circle (downloaded) → amber/muted badge (waiting for Wi-Fi / paused) → red retry badge (failed).
  - **Wi-Fi only by default** with an explicit cellular guardrail confirmation (*"Queue for Wi-Fi"* vs. *"Download Now on Cellular"*).
  - **Container-level Auto-Download toggle**: subscribe to any library, directory/folder (e.g. a Jellyseerr "Requested" folder), collection, playlist, or series so newly arriving items download automatically.
  - **Automated retention & storage management**: segmented storage bar (Downloads vs. Other vs. Free), configurable age-based auto-purge (e.g. 90 days), watched auto-purge, storage quota, and explicit Offline Mode toggle.

---

## 2. Current Swiftfin Codebase Baseline

Modern `main` differs significantly from older issues:
- **Platform targets**: iOS 18.6+, tvOS 26.1+, Xcode 26+, `PBXFileSystemSynchronizedRootGroup`.
- **Playback engines**: `MPVMediaPlayer` (`MPVUI`, default) and `AVMediaPlayer` (VLCKit was removed). Both natively play local `file://` URLs; `MPVMediaPlayer` supports MKV/MP4/MOV/TS/WebM, multi-track audio, embedded subtitles, and external sidecar subtitles.
- **UI architecture**: Unified `ItemView` + `ItemContentGroupProvider` + `ContentGroup` + `ItemActionButton` + `PagingLibrary` (`ItemLibrary`, `UserViewLibrary`) + `MainTabView` (`TabItem`) + `NavigationCoordinator` / `@Router`.
- **Persistence**: CoreStore V3 (`SwiftfinStore` `AnyData` SQLite key-value store) exposed through `StoredValues` (`.sql` on iOS, `.defaults` on tvOS) + per-user/app `Defaults` (`SwiftfinDefaults.swift`).
- **Concurrency & State**: `@Observable`, `@MainActor`, FactoryKit DI (`Container.shared`).

---

## 3. System Architecture

```mermaid
flowchart TD
    UI["SwiftUI Views (iOS)\nDownloadsHubView · ItemView · ItemLibrary · DownloadSettingsView"]
    DM["DownloadManager (@MainActor @Observable)\nFactoryKit Container.shared.downloadManager"]
    SM["DownloadStateMachine\nValidated lifecycle transitions"]
    PG["DownloadPolicyGate\nNWPathMonitor · Wi-Fi · Low Power · Storage"]
    BG["BackgroundDownloadSession\nWi-Fi-only + Cellular URLSessions & BGAppRefreshTask"]
    AD["AutoDownloadPlanner & Sync\nLibraries · Folders · Collections · Playlists · Series"]
    RE["DownloadRetentionEngine\n90-Day Age · Watched · Storage Quota · Pin Protection"]
    FS["DownloadFileLayout & Storage\nDocuments/Downloads/<user>/ (iCloud backup excluded)"]
    DB["CoreStore V3 (StoredValues)\nRecords · AutoDownloadRules · OfflineProgressQueue"]
    PL["Offline Playback & Sync\nMediaPlayerItemResolver · MediaProgressReporter · Local Images/Subtitles"]

    UI --> DM
    DM --> SM
    DM --> PG
    DM --> BG
    DM --> AD
    DM --> RE
    DM --> FS
    DM --> DB
    PL <--> DM
```

### 3.1 Core Components

1. **State Machine (`Shared/Objects/Downloads/DownloadState.swift`)**:
   - `DownloadTaskState`: `.queued`, `.waiting(DownloadWaitReason)`, `.downloading(progress:bytesWritten:totalBytes:)`, `.paused(progress:bytesWritten:totalBytes:)`, `.processing`, `.completed(completedAt:)`, `.missing`, `.failed(DownloadError, retryCount:nextRetryAt:)`.
   - `DownloadStateMachine.transition(from:event:)` enforces valid transitions across queueing, starting, progress updates, policy waiting, user pause/resume, completion, integrity failure, retries, and deletion.

2. **Options, Quality & URL/Profile Building (`DownloadOptions.swift`)**:
   - `DownloadQuality`: `.original` (direct file download via `/Items/{id}/Download` or static direct stream for specific multi-version `mediaSourceID`), `.high1080p` (10 Mbps), `.medium720p` (4 Mbps), `.low480p` (1.5 Mbps), `.saver360p` (720 Kbps).
   - `DownloadProfileBuilder`: generates a non-HLS progressive MP4 (H.264/HEVC + AAC) `DeviceProfile` capped at `quality.maxBitrate` so transcoded downloads work smoothly in both `MPVMediaPlayer` and `AVMediaPlayer`.
   - Transcoded downloads capture `playSessionID` and call `Paths.reportPlaybackStopped` when finished or cancelled to avoid orphaned server transcode temp files.

3. **Storage & File Layout (`DownloadFileLayout.swift`)**:
   - Stores media under `Documents/Downloads/<sanitizedUserID>/` in human-readable folders (`Movies/`, `Series/<Show>/Season <N>/<Episode>/`, `Collections/`, `Playlists/`, `Other/`), accessible in Apple's Files.app.
   - Persists **only relative paths** in CoreStore so iOS container UUID changes across upgrades/restarts never break file resolution.
   - Marks `Documents/Downloads` with `URLResourceValues.isExcludedFromBackup = true`.
   - Downloads companion assets (`.primary`, `.backdrop`, `.logo`, `.thumb` images, external text subtitles `.srt`/`.vtt`/`.ass`, optional trickplay/chapters) alongside media and prunes empty parent directories on delete.

4. **Network, Battery & Storage Policy Gate (`DownloadPolicyGate.swift`, `DownloadNetworkMonitor.swift`)**:
   - **Wi-Fi Only by default** (`Defaults[.Downloads.wifiOnly] = true`).
   - Monitors `NWPathMonitor` (`wifi`, `cellular`, `wired`, `offline`, `isExpensive`, `isConstrained`) and `ProcessInfo.isLowPowerModeEnabled`.
   - Uses dual background `URLSession`s (`allowsCellularAccess = false` for Wi-Fi-only tasks; `allowsCellularAccess = true` for cellular-permitted tasks) so iOS honors Wi-Fi constraints natively even while backgrounded.
   - Enforces concurrency limit (default 2, configurable 1–4), minimum free disk space floor (default 1 GB), optional storage budget, and exponential retry backoff (15s / 60s / 240s, max 3 retries).

5. **Auto-Download Rules Engine (`AutoDownloadRule.swift`)**:
   - Users can subscribe to any **Library**, **Folder / Directory** (e.g., a Jellyseerr "Requested" folder), **Collection (BoxSet)**, **Playlist**, **Series**, or **Season**.
   - Supports scopes: `.allItems`, `.unwatchedOnly`, and `.latestUnwatched(limit:)`.
   - Tracks `excludedItemIDs` so manually deleting an auto-downloaded item prevents the next sync from re-downloading it.
   - Sync runs on session start/foreground (when Wi-Fi policy allows), manually via "Sync Now", and via `BGAppRefreshTask` (`org.jellyfin.swiftfin.downloads.autosync`).

6. **Retention & Auto-Purge Engine (`DownloadRetentionEngine.swift`)**:
   - Default age-based auto-purge: **90 days** (configurable: Never, 7, 14, 30, 60, 90, 180 days, or 1 year globally and per download rule).
   - Optional delete-after-watched policy (`Never`, `Immediately`, `After 24 Hours`, `After 7 Days`).
   - Optional storage cap (`Unlimited`, `5 GB`, `10 GB`, `25 GB`, `50 GB`, `100 GB`) with deterministic LRU eviction prioritizing non-pinned auto-downloaded items first.
   - Manual **Pin / Keep Forever** flag protects specific movies/episodes from all automated purging.

7. **Offline Playback, Images, Subtitles & Two-Way Progress Sync (`OfflineProgressSyncQueue.swift`)**:
   - `BaseItemDto.imageSource` checks `DownloadManager.localImageURL` so posters, backdrops, and logos render instantly offline via Nuke.
   - `MediaStream.url(with:)` recognizes `file://` delivery URLs so `MPVMediaPlayer` loads local sidecar subtitles seamlessly.
   - `MediaPlayerItemResolver` resolves completed local downloads directly from disk without network calls when offline or when `preferLocalPlayback` is enabled.
   - `MediaProgressReporter` records progress/stop updates locally for downloaded items and enqueues per-user `OfflineProgressMutation`s (playback position, played, favorite), automatically flushing to Jellyfin when connectivity returns.

8. **Spotify-Inspired UI (`Swiftfin/Views/Downloads/`, `ItemActionButton.download`, `PosterIndicatorsOverlay`)**:
   - **Downloads Tab** (`DownloadsHubView`): Inline header title aligned with trailing controls (Offline Mode toggle and menu with Sort, Purge Queue, Auto-Download Rules, Manage Storage, and Download Settings), policy banners ("Waiting for Wi-Fi"), active transfer queue with Pause All / Resume All / Purge Queue / Retry / Cancel and isolated per-item live progress indicators, searchable flat list of all downloaded files reusing `ItemView`, and segmented storage breakdown footer (`DownloadStorageView`).
   - **ItemView & Library Integration**: Spotify-style circular download state/progress menu button (`DownloadActionButton`) with cellular guardrail prompt, container-level "Auto-Download" menu in `ItemLibrary` and `UserViewLibrary` context menus, and subtle downloaded checkmark badge on posters (`PosterIndicatorsOverlay`).
   - **Download Settings (`DownloadSettingsView`)**: Quality, Wi-Fi-only & cellular controls, concurrency, companion assets, 90-day / watched / storage-cap retention settings, Auto-Sync / Subscription Rules (`AutoDownloadRulesView`) + manual Sync Now trigger, pending progress sync status, and storage repair/cleanup actions.

---

## 4. Local Simulator Build & Testing

Upstream CI (`.github/workflows/ci.yml`) targets **Xcode 27.1 (Swift 6.4 / iOS 27 SDK)**.

- **On Xcode 27.1+**: Build and run the `Swiftfin` scheme directly in Xcode (`Cmd+R`) or run unit tests (`Cmd+U` / `xcodebuild test -scheme Swiftfin -only-testing:SwiftfinTests`).
- **On Xcode 26.6 (iOS 26.5 SDK)**: Install the pinned tools in `mise.toml` (`swift@6.4.3`, `swiftformat@0.64.7`, `swiftlint@0.65.1`) with `mise install`, then build or test with the opt-in `-DXCODE26_SDK_COMPAT` shim (compiled out on Xcode 27+):

```sh
mise exec -- xcodebuild test \
  -project Swiftfin.xcodeproj \
  -scheme Swiftfin \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:SwiftfinTests \
  -skipMacroValidation \
  SWIFT_EXEC="$(mise where swift)/usr/bin/swiftc" \
  'OTHER_SWIFT_FLAGS=$(inherited) -DXCODE26_SDK_COMPAT -Xfrontend -enable-cross-import-overlays'
```

Macro package tests:

```sh
cd SwiftfinMacros && swift test
```

## 5. Related & Addressed Issues

- Resolves / addresses: `#57`, `#1784`, `#1785`, `#1787`, `#1788`, `#1789`
- Context & superseded references: Discussion `#364`, `#1810`, `#1654`, `jellyfin-meta#66`, PRs `#362`, `#999`, `#1065`, `#1674`, `#2012`, `#2286`

