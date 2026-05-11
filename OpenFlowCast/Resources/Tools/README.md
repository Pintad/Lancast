# Bundled Tools

Place executable copies of `ffmpeg` and `ffprobe` in this folder when preparing a distributable OpenFlowCast `.app`.

Expected filenames:

- `OpenFlowCast/Resources/Tools/ffmpeg`
- `OpenFlowCast/Resources/Tools/ffprobe`

Important:

- Keep the filenames exactly `ffmpeg` and `ffprobe`.
- Ensure both files are executable before building:

```sh
chmod +x OpenFlowCast/Resources/Tools/ffmpeg
chmod +x OpenFlowCast/Resources/Tools/ffprobe
```

This folder is copied into the application bundle through Xcode resources, so bundled binaries are available at runtime without requiring Homebrew or Terminal access from end users.
