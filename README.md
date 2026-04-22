# OpenFlowCast

OpenFlowCast est une application macOS native (Swift/SwiftUI) pour caster des médias locaux vers un device Cast avec stratégie Direct Play puis transcodage si nécessaire.

## Vision
- Fournir une expérience macOS sobre, stable, et distribuable hors App Store.
- Rester modulaire: UI, session, streaming local, transcodage, Cast.

## Prérequis
- macOS 13+
- `ffmpeg` et `ffprobe` accessibles dans le PATH ou configurés dans les préférences.

## Installation (dev build)
1. Cloner le dépôt.
2. `swift build`
3. `swift run OpenFlowCastApp`

## Configuration ffmpeg/ffprobe
- Ouvrir les préférences et définir les chemins custom si nécessaire.
- Vérifier les dépendances au lancement (panel dédié).

## Flux utilisateur attendu
1. Choisir un fichier média.
2. Choisir un device Cast détecté.
3. Lancer la session.
4. Consulter les statuts (session/logs).

## Limites actuelles
- Dans ce snapshot, la couche UI SwiftUI complète n'est pas encore intégrée.
- La distribution notarized dépend d'une configuration Apple Developer manuelle (voir `distribution-guide.md`).

## Documentation
- Build: `BUILD.md`
- Release: `RELEASE.md`
- Distribution/signature/notarization: `distribution-guide.md`
- Support: `troubleshooting.md`
- Plan: `roadmap.md`
