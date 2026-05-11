# OpenFlowCast

OpenFlowCast is a native macOS prototype for casting local video files to a TV-like receiver. The project is intentionally built as a real Swift/SwiftUI app, not a wrapped web app.

This repository is a solid MVP foundation rather than a fake finished Cast product. Google documents native sender SDKs for iOS and Web Sender integrations for compatible browsers; this project does not assume an official native macOS Google Cast sender SDK. The Cast layer is isolated behind `CastTransportProtocol` so different transport strategies can be added without coupling the UI, media inspection, streaming, and playback state to one fragile implementation.

## Current MVP

- Open local video files with a button or drag and drop.
- Inspect local media through `ffprobe`, with a limited AVFoundation fallback when `ffprobe` is missing.
- Display container, codecs, bitrate, duration, resolution, subtitle presence, and track count.
- Discover Google Cast Bonjour services on the local network.
- Distinguish the development `Mock Receiver` from real Bonjour-discovered Cast devices.
- Decide between Direct Play and Transcoding with explicit compatibility reports.
- Expose local media through a minimal HTTP server with byte-range support, stream-friendly headers, and LAN URL validation.
- Start an HLS transcode pipeline through `ffmpeg` when needed, with job state, progress parsing, cancellation, and cleanup.
- Detect sidecar `.srt` subtitle files matching the selected media basename and record WebVTT conversion needs for a future Cast adapter.
- Provide Play, Pause, Stop, Seek, and Volume controls through a transport boundary with observable session state, capabilities, buffering, and errors.
- Include an experimental real `ChromecastTransport` that connects to a Bonjour-discovered Cast device, launches the Default Media Receiver, and loads the app's prepared HTTP/HLS stream URL.
- Keep `MockCastTransport` available for development, fallback, and testing without physical hardware.
- Log the main steps in an in-app console with timestamps, categories, and levels.

## Project Structure

```text
OpenFlowCast.xcodeproj
OpenFlowCast/
  App/
    OpenFlowCastApp.swift
    Info.plist
  Features/
    Main/
      MainView.swift
      MainViewModel.swift
      PreviewData.swift
  Core/
    DI/
    Errors/
    State/
  Services/
    CastTransport/
    DeviceDiscovery/
    HTTPStreaming/
    Logging/
    MediaInspector/
    PlaybackControl/
    PlaybackSession/
    StreamPreparation/
    Subtitle/
    System/
    Transcoding/
  Models/
  Utilities/
  Resources/
    Tools/
Docs/
  Architecture.md
  CastStrategy.md
  Distribution.md
  NextSteps.md
```

## Requirements

- macOS 14 or newer.
- Xcode 15 or newer. The project was verified with Xcode 26.4.1.
- Apple Silicon Mac is the priority target.
- `ffmpeg` and `ffprobe` available either from the app bundle or from the local system/Homebrew installation.
- Local Network permission when macOS prompts for Bonjour discovery.
- A network configuration that allows the target receiver to reach the Mac over HTTP.

Recommended for distribution:

- place executable `ffmpeg` and `ffprobe` binaries in `OpenFlowCast/Resources/Tools/`
- Xcode copies that folder into the `.app` bundle through Copy Bundle Resources

Optional fallback for development:

```sh
brew install ffmpeg
```

The app remains usable when these tools are missing:

- without `ffprobe`, file selection still works with limited AVFoundation metadata;
- without `ffmpeg`, Direct Play can still be prepared, but transcoding decisions cannot be cast until `ffmpeg` is installed.

At runtime, OpenFlowCast resolves tools in this order:

1. bundled `ffmpeg` / `ffprobe` in the app resources;
2. bundled `Tools/ffmpeg` / `Tools/ffprobe`;
3. system paths and common Homebrew locations.

Open and run:

```sh
open OpenFlowCast.xcodeproj
```

Command-line build:

```sh
xcodebuild -project OpenFlowCast.xcodeproj \
  -scheme OpenFlowCast \
  -configuration Debug \
  -derivedDataPath /tmp/OpenFlowCastDerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

## Architecture

OpenFlowCast uses MVVM with simple dependency injection in `AppContainer`.

The main View owns presentation only. `MainViewModel` coordinates user actions and delegates media-session orchestration to `PlaybackSessionManager`. Core services are protocol-backed:

- `PlaybackSessionManaging`
- `MediaInspectorProtocol`
- `SubtitleServiceProtocol`
- `DeviceDiscoveryServiceProtocol`
- `CastTransportProtocol`
- `StreamPreparationServiceProtocol`
- `TranscodingServiceProtocol`
- `PlaybackControlServiceProtocol`
- `LoggingServiceProtocol`

Cast transports are created by `CastTransportFactory`. Mock devices use `MockCastTransport`; Bonjour-discovered Google Cast devices use the experimental `ChromecastTransport`.

`PlaybackSessionManager` uses a small `PlaybackSessionStateMachine` to keep the user-facing lifecycle predictable:

```text
idle -> preparing -> ready -> casting -> paused -> stopped -> failed
```

Invalid transitions are rejected, duplicate stream preparation is blocked, and shutdown cleans up the HTTP server plus any active ffmpeg job.

## Testing The Current Flow

1. Open `OpenFlowCast.xcodeproj` in Xcode.
2. Run the `OpenFlowCast` scheme.
3. Open Diagnostics if needed. The Dependencies section shows whether the app is using `Bundled ffmpeg`, `System ffmpeg`, or a missing dependency state.
4. Open or drop a local video file.
5. Select `Mock Receiver` for a deterministic local test, or select a real Cast device discovered through Bonjour.
6. If the compatibility report says `Direct Play`, press Cast and use Play/Pause/Seek/Volume.
7. If it says `Transcode Video`, `Transcode Audio`, or `Transcode Audio + Video`, install `ffmpeg` before pressing Cast.
8. Watch Diagnostics for the selected transport, connection state, media URL, dependency source, and errors.

With `ffmpeg` and `ffprobe` absent, the best end-to-end path is to verify file selection, fallback metadata, dependency warnings, mock receiver discovery, and logs. Full HTTP stream preparation for transcoding requires `ffmpeg`.

## Chromecast Strategy

The app currently ships two transport implementations behind `CastTransportProtocol`:

- `MockCastTransport` remains the safe development/fallback transport.
- `ChromecastTransport` is an experimental Cast V2 adapter for real Bonjour-discovered devices.

The real adapter opens a TLS connection to the device endpoint, sends Cast V2 messages, launches the Default Media Receiver (`CC1AD845`), and loads the prepared HTTP/HLS media URL. It supports connect, disconnect, load, play, pause, stop, seek, and volume commands.

This is intentionally documented as an experimental adapter, not an official native macOS Google Cast SDK. The implementation is confined to `Services/CastTransport`, and the rest of the app continues to depend only on protocol boundaries.

Current limitations:

- TLS certificate verification is relaxed for the local Cast V2 connection during MVP development.
- Cast receiver status parsing is minimal.
- Embedded subtitle injection and receiver-side audio/subtitle track switching are not implemented.
- Real device behavior needs testing across Chromecast generations, Google TV devices, and network setups.

## Media And Streaming

When available, `FFprobeMediaInspector` runs:

```sh
ffprobe -v error -show_format -show_streams -print_format json <file>
```

`PlaybackCompatibilityAnalyzer` then evaluates explicit MVP rules:

- H264/AVC video plus AAC audio in an MP4-family container is Direct Play.
- HEVC/H265 is transcoded for the MVP.
- Non-standard audio is transcoded to AAC.
- Containers outside the MP4 family require remux/transcode preparation.
- High 4:2:2 / 4:4:4 H264 profiles are treated as not direct-play safe.
- Embedded subtitles are logged as ignored by the MVP; sidecar `.srt` is detected and exposed separately.

Direct Play files are exposed as a local HTTP URL. Files that need conversion are transcoded to HLS through `ffmpeg` and exposed through the same local HTTP server.

## Bundled FFmpeg And FFprobe

OpenFlowCast can be distributed as a standalone `.app` with bundled command-line tools.

Recommended layout in the repository:

```text
OpenFlowCast/Resources/Tools/ffmpeg
OpenFlowCast/Resources/Tools/ffprobe
```

Before building, ensure both files are executable:

```sh
chmod +x OpenFlowCast/Resources/Tools/ffmpeg
chmod +x OpenFlowCast/Resources/Tools/ffprobe
```

The project already includes `Resources/Tools` in Copy Bundle Resources, so the folder is copied into the built app bundle automatically. The app will prefer bundled binaries before any Homebrew or system fallback.

See [Distribution.md](Docs/Distribution.md) for the packaging workflow and licensing notes.

Sidecar subtitles are discovered when files like these sit next to the movie:

```text
Movie.mkv
Movie.en.srt
Movie.fr.srt
```

The MVP exposes subtitle files separately. Subtitle track metadata for a future real Cast transport belongs in the Cast adapter, not in SwiftUI views.

## Local Network Notes

The stream URL uses the Mac's primary LAN IPv4 address. OpenFlowCast does not publish loopback-only Cast URLs because a physical receiver cannot load `localhost` from the Mac. If stream preparation fails or a receiver cannot load the stream, check:

- macOS Local Network permission;
- that the first launch prompt for Local Network access was accepted, or that `OpenFlowCast` is enabled in System Settings > Privacy & Security > Local Network;
- firewall settings;
- VPN or isolated Wi-Fi client mode;
- whether the receiver and Mac are on the same subnet;
- whether the media URL shown in the Stream panel is reachable from another device.

## License

MIT. See `LICENSE`.

Bundling `ffmpeg` or `ffprobe` may add LGPL/GPL obligations depending on the binaries you ship and how they were built. Review the FFmpeg license for the exact binaries you include, and include the appropriate notices in any distributed build.

## Next Steps

1. Add unit tests for `PlaybackCompatibilityAnalyzer`, `FFprobeMediaInspector` parsing, subtitle discovery, and HTTP range handling.
2. Test `ChromecastTransport` against real devices and harden receiver status handling.
3. Add secure Cast TLS verification strategy suitable for distribution.
4. Add a preferences screen for compatibility rules, ffmpeg paths, transcode quality, and preferred audio/subtitle language.
5. Add security-scoped bookmarks before enabling App Sandbox for signed distribution.
6. Add test controls or a developer menu for mock network failure and device-loss scenarios.
7. Add subtitle conversion/injection and receiver track metadata mapping.
8. Add release signing, notarization, and a documented distribution workflow.
