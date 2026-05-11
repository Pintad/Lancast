# Architecture

OpenFlowCast is organized around MVVM and protocol-backed services.

## Layers

```text
SwiftUI Views
  -> MainViewModel
    -> PlaybackSessionManager
    -> Service Protocols
      -> Concrete Services
        -> Process, Bonjour, Network, AVFoundation, filesystem
```

Views do not inspect media, run processes, manage Cast sessions, or decide compatibility. They bind to `MainViewModel` state and trigger user intents. `PlaybackSessionManager` owns the selected file, inspection result, subtitle choice, subtitle preparation result, compatibility report, prepared stream, active transcoding job, dependency state, and high-level session state.

## Dependency Injection

`AppContainer` creates concrete services, injects them into `PlaybackSessionManager`, and then injects the session manager plus playback/discovery services into `MainViewModel`. This keeps orchestration out of SwiftUI while avoiding a heavy dependency framework.

## Session State

The app-level state is represented by `AppSessionState`:

- `idle`
- `preparing`
- `ready`
- `casting`
- `paused`
- `stopped`
- `failed(String)`

Transport-specific playback state is represented separately by `PlaybackStatus`, so UI state and transport state can evolve independently.

`PlaybackSessionStateMachine` guards transitions and blocks invalid lifecycle moves. This keeps double preparation, cast without a prepared URL, and stale async inspection results from leaking into the UI.

## Service Responsibilities

`PlaybackSessionManaging`
: Orchestrates file selection, inspection, subtitle discovery, compatibility analysis, stream preparation, transcode progress, dependency state, and high-level session state.

`MediaInspectorProtocol`
: Runs media inspection and returns `MediaMetadata`.

`SubtitleServiceProtocol`
: Discovers and validates external `.srt` subtitle tracks. Subtitle compatibility and future WebVTT conversion needs are represented as models, not view logic.

`DeviceDiscoveryServiceProtocol`
: Publishes available playback devices. The MVP combines Bonjour discovery with a development mock receiver.

`StreamPreparationServiceProtocol`
: Starts the local HTTP server, registers direct media files, or starts transcoding. It also exposes transcoding progress from the underlying service.

`TranscodingServiceProtocol`
: Owns `ffmpeg` process lifecycle, state, progress output parsing, cancellation, and cleanup.

`CastTransportProtocol`
: Owns transport-specific connection, load, playback commands, device capabilities, media metadata, and session state. The protocol intentionally does not imply an official native macOS Google Cast SDK.

`PlaybackControlServiceProtocol`
: Gives the ViewModel a stable playback API while hiding transport details. `PlaybackControlService` uses `CastTransportFactory` so mock and real transports can be selected per device.

`LoggingServiceProtocol`
: Publishes human-readable logs for the UI and debugging.

## Cast Boundary

The only module allowed to know how a Cast transport works is `Services/CastTransport`. A real Cast implementation should not leak protocol packets, receiver application IDs, socket details, or browser bridge details into SwiftUI views, models, or stream preparation.

`MockCastTransport` remains the development fallback. It simulates connection latency, media loading, buffering, playback progression, volume, seek, network failure, and device loss.

`ChromecastTransport` is the current real transport spike. It implements a small Cast V2 adapter for Bonjour-discovered devices, launches the Default Media Receiver, and loads the prepared HTTP/HLS URL. It is intentionally isolated in `Services/CastTransport` because it is not backed by an official native macOS Google Cast SDK.

## Error Boundary

Errors conform to `AppError` where useful. Domain errors are split into `MediaError`, `NetworkError`, `CastError`, `TranscodingError`, and `SessionError`. Each error provides a short user-facing message plus technical details for logs.
