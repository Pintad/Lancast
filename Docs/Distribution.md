# Distribution

## Goal

OpenFlowCast can be packaged as a self-contained macOS `.app` that uses bundled `ffmpeg` and `ffprobe` instead of relying on Homebrew or Terminal setup.

## Bundled Tool Layout

Place the binaries here before building:

```text
OpenFlowCast/Resources/Tools/ffmpeg
OpenFlowCast/Resources/Tools/ffprobe
```

The project includes `Resources/Tools` in Copy Bundle Resources, so Xcode copies the folder into the app bundle automatically.

## Executable Permissions

Both binaries must be executable before building:

```sh
chmod +x OpenFlowCast/Resources/Tools/ffmpeg
chmod +x OpenFlowCast/Resources/Tools/ffprobe
```

If bundled files are present but not executable, OpenFlowCast will ignore them and continue searching system/Homebrew paths.

## Runtime Resolution Order

OpenFlowCast resolves tools in this order:

1. `Bundle.main.url(forResource: "ffmpeg", withExtension: nil)`
2. `Bundle.main.url(forResource: "ffmpeg", withExtension: nil, subdirectory: "Tools")`
3. the same lookup for `ffprobe`
4. system `PATH`
5. common development paths such as `/opt/homebrew/bin`

Diagnostics shows whether each tool is coming from:

- `Bundled ffmpeg`
- `Bundled ffprobe`
- `System ffmpeg`
- `System ffprobe`
- `Missing`

## Build And Verify

1. Place the binaries in `OpenFlowCast/Resources/Tools/`.
2. Confirm they are executable.
3. Build the app in Xcode or with `xcodebuild`.
4. Launch the built app.
5. Open Diagnostics and verify the dependency source is `Bundled ...`.

## Licensing Notes

FFmpeg licensing depends on how the binaries were built.

- LGPL builds are generally easier to redistribute.
- GPL-enabled builds can impose stricter redistribution requirements.
- If you distribute bundled FFmpeg binaries, include the corresponding license text and attribution.

Before shipping a public build, verify:

- the exact FFmpeg license of the binaries you bundle;
- whether any enabled codecs or libraries change your obligations;
- whether you need to provide source or written offer terms for those binaries.
