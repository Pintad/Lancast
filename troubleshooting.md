# Troubleshooting

## Chromecast non détecté
- Vérifier même réseau LAN.
- Vérifier firewall macOS.
- Redémarrer la découverte device.

## ffmpeg absent
- Installer via Homebrew (`brew install ffmpeg`).
- Renseigner les chemins custom dans les préférences.

## Fichier non compatible
- Vérifier parsing avec ffprobe.
- Basculer en preset transcodage `speed`.

## Transcodage lent
- Utiliser preset `speed`.
- Réduire qualité cible.
- Vérifier CPU/GPU disponibles.

## Pas de lecture TV
- Vérifier URL HTTP locale accessible.
- Vérifier que le device cible est encore connecté.

## Sous-titres non affichés
- Vérifier mode auto des sous-titres.
- Vérifier format sous-titre supporté.

## Port local bloqué
- Changer le port dans préférences.
- Vérifier conflits de port avec autre process.
