# Post-MVP Roadmap

## 1) Cast transport strategy
- Investigate robust options:
  - Controlled browser-based Web Sender bridge process.
  - Community-backed protocol implementation with strict isolation.
- Keep compliance and portability by staying behind `CastTransportProtocol`.

## 2) Streaming robustness
- Implement HTTP range requests and seek-aware responses.
- Provide adaptive behavior based on network quality.

## 3) Transcoding quality
- Profile-based ffmpeg presets.
- Better subtitle burn-in or sidecar handling.
- Real-time metrics and backpressure handling.

## 4) Product hardening
- Unit/integration tests
- Error telemetry hooks
- Signed app pipeline + notarization checklist
