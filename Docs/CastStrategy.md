# Cast Strategy

OpenFlowCast keeps Cast integration behind `CastTransportProtocol`. The project does not assume or invent a first-party native macOS Google Cast sender SDK.

## Current Strategy

The app now has two transports:

- `MockCastTransport` for development, UI testing, and fallback.
- `ChromecastTransport`, an experimental Cast V2 transport isolated under `Services/CastTransport`.

`CastTransportFactory` chooses the transport from the selected `PlaybackDevice`:

- `developmentMock` devices use the mock transport.
- Bonjour `_googlecast._tcp` devices use the Chromecast V2 transport.

## Chromecast V2 Scope

`ChromecastTransport` opens a TLS connection to the discovered device endpoint, sends length-prefixed protobuf Cast V2 messages, launches the Default Media Receiver app (`CC1AD845`), and loads the HLS or direct-play URL published by OpenFlowCast.

Implemented commands:

- connect
- disconnect
- load
- play
- pause
- stop
- seek
- volume

Implemented state:

- connection state
- Cast session state
- media session id
- receiver/player status when reported by the device

## Important Limitations

This is an experimental adapter, not an official Google Cast macOS SDK integration.

- TLS certificate verification is relaxed in this MVP transport so local Cast devices can be reached during development.
- Receiver status parsing is intentionally minimal.
- Media track selection is handled before streaming; alternate audio/subtitle track switching on the receiver is not implemented yet.
- Embedded subtitles are detected by the media pipeline but are not injected into the Cast load request yet.
- Device-specific behavior can vary and needs real hardware testing.

If the transport fails, the local preview and prepared stream remain usable, and the mock receiver remains available for development.

## Non-goals

- Pretending the Cast V2 adapter is an official native macOS Google Cast SDK.
- Leaking Cast protocol packets, receiver IDs, or socket details into SwiftUI or session orchestration.
- Making the app depend on a single fragile Cast strategy.
