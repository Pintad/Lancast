# OpenFlowCast

OpenFlowCast est une application macOS native (Swift + SwiftUI) qui fournit une base open source pour un sender vidéo local inspiré d'Airflow, avec architecture modulaire et transport Cast remplaçable.

## MVP couvert

- Ouverture de fichier local (bouton + drag & drop)
- Inspection média via `ffprobe`
- Affichage des métadonnées (container, codecs, durée, bitrate, résolution, pistes)
- Découverte d'appareils sur LAN via Bonjour (`_googlecast._tcp`)
- Sélection d'appareil cible
- Décision Direct Play vs Transcoding
- Préparation stream HTTP local minimal
- Contrôles Play/Pause/Stop/Volume
- Sous-titres externes `.srt`
- Journalisation détaillée

> ⚠️ Aucun SDK Google Cast natif officiel macOS n'est supposé. Le transport est abstrait avec `CastTransportProtocol` et une implémentation `MockCastTransport` est fournie pour rendre le reste de l'app exploitable.

## Prérequis

- macOS récent (priorité Apple Silicon)
- Xcode 15+
- Swift 5.10+
- `ffmpeg` et `ffprobe` installés localement et disponibles dans le `PATH`
- Autorisations réseau local macOS (pour discovery/stream local)

Installation ffmpeg (exemple Homebrew):

```bash
brew install ffmpeg
```

## Ouvrir le projet

1. Ouvrir `Package.swift` avec Xcode (`File > Open...`)
2. Sélectionner le schéma `OpenFlowCast`
3. Build/Run

## Arborescence

```text
OpenFlowCast/
  App/
  Features/
    Main/
  Core/
  Services/
    MediaInspector/
    Subtitle/
    DeviceDiscovery/
    CastTransport/
    StreamPreparation/
    Transcoding/
    PlaybackControl/
    Logging/
  Models/
  Utilities/
  Resources/
  Docs/
```

## Architecture

- MVVM
- Services métier derrière protocoles
- Injection simple via `AppContainer`
- Erreurs dédiées (`AppErrors`)
- UI SwiftUI sans logique métier lourde
- Cast isolé derrière `CastTransportProtocol`

## Limites actuelles

- `MockCastTransport` ne parle pas au protocole Cast réel
- Serveur HTTP local MVP: fichier complet, pas de range requests
- Pipeline transcodage encore simplifié

## Next Steps (priorités)

1. Implémenter un transport Cast réel (ou passerelle Web Sender) sans casser `CastTransportProtocol`.
2. Ajouter HTTP Range + chunked streaming pour compatibilité device.
3. Superviser `ffmpeg` (progrès, retry, cancellation fine).
4. Ajouter règles de compatibilité device-driven (profils codecs/containers).
5. Ajouter tests unitaires (services, décisions, parsing `ffprobe`) et tests UI.
6. Renforcer sécurité réseau local et gestion permissions.
7. Préparer notarization/signing/distribution `.app`.

