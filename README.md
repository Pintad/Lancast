# OpenFlowCast MVP

Projet Swift macOS (SwiftUI) pour démontrer un pipeline local de casting:

1. chargement d'un fichier vidéo local
2. analyse codecs via `ffprobe`
3. décision direct play vs transcodage
4. transcodage local via `ffmpeg` si nécessaire
5. exposition HTTP locale (`/video`)
6. cast simulé avec transport mock
7. fallback de lecture locale avec `AVPlayer`

## Arborescence principale

- `OpenFlowCast/App`: entrée app + état global
- `OpenFlowCast/Models`: modèles média
- `OpenFlowCast/Services`: services injectables
- `OpenFlowCast/ViewModels`: logique orchestration UI
- `OpenFlowCast/Views`: écran principal SwiftUI

## Prérequis

- macOS récent
- Xcode 15+
- `ffprobe` et `ffmpeg` accessibles dans le PATH

## Flux attendu

- Drag & drop d'un MKV
- Analyze
- affichage des pistes / codecs
- décision playback mode
- Cast sur device mock
- contrôle play/pause/seek mock

