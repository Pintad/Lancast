# BUILD

## Debug
- `swift build`
- `swift test`

## Release (CLI)
- `swift build -c release`

## Xcode (recommandé pour app macOS)
1. Ouvrir le projet/Package dans Xcode.
2. Vérifier Product Name: `OpenFlowCast`.
3. Vérifier Bundle Identifier cohérent (`com.yourorg.openflowcast`).
4. Vérifier configurations `Debug` / `Release`.
5. Archive via `Product > Archive`.

## Contrôles pré-build
- Dépendances `ffmpeg`/`ffprobe` valides.
- Entitlements conformes au besoin réseau local et fichiers.
- Icône app et versioning renseignés.
