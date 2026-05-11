# Next Steps

## Priority 1: Verification

- Add unit tests for compatibility decisions.
- Add fixture-based tests for `ffprobe` JSON parsing.
- Add HTTP server tests for full-file and byte-range responses.
- Add tests for dependency-missing fallback states.
- Add UI smoke tests for file selection, device selection, and mock playback state transitions.
- Add tests for invalid session transitions and stale async selection results.

## Priority 2: Real Cast Transport Spike

- Choose one isolated strategy behind `CastTransportProtocol`.
- Keep `MockCastTransport` as the default development transport.
- Add transport-level logs and failure states.
- Validate loading local HTTP URLs on a physical receiver.
- Map `CastDeviceCapabilities` and `CastMediaMetadata` to the first real adapter shape.
- Decide whether sidecar `.srt` must be converted to WebVTT for the first real Cast adapter.

## Priority 3: Media Pipeline Hardening

- Add deeper ffmpeg stderr fixture tests for progress and failure parsing.
- Add retry behavior for temporary HTTP or Cast loading failures.
- Add configurable transcode presets.
- Add better codec/container rules stored in a resource file.

## Priority 4: Subtitles

- Add manual `.srt` selection.
- Implement SRT-to-WebVTT conversion for Cast-ready sidecar tracks.
- Map subtitle metadata into future real Cast media load requests.
- Decide when subtitles should be passed separately versus burned in during transcoding.

## Priority 5: Distribution

- Add App Sandbox with security-scoped bookmarks.
- Add entitlements for local network and user-selected files.
- Add Developer ID signing and notarization documentation.
- Add release packaging automation.
