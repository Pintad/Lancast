# Distribution Guide (hors App Store)

## Entitlements recommandés
- `com.apple.security.network.client` (découverte/contrôle cast).
- `com.apple.security.network.server` (serveur HTTP local).
- Accès fichiers utilisateur via NSOpenPanel + security-scoped bookmarks si sandbox stricte.

## Sandbox
- Sandbox peut compliquer la lecture médias arbitraires + exécution de `ffmpeg` externe.
- Pour une distribution Developer ID hors Mac App Store, vous pouvez livrer sans sandbox stricte, mais documenter les implications sécurité.

## Signature Developer ID
1. Apple Developer Program actif.
2. Certificat `Developer ID Application` installé sur la machine de build.
3. Signing dans Xcode sur target app.

## Notarization (manuel/CI)
1. Archiver app signée.
2. Soumettre avec `xcrun notarytool submit ... --wait`.
3. Vérifier statut `Accepted`.
4. Stapler: `xcrun stapler staple OpenFlowCast.app`.
5. Vérifier: `spctl --assess --type execute -vv OpenFlowCast.app`.

## Points manuels Xcode/Apple
- Choix Team et certificat.
- Profil/signing settings.
- Capabilities / entitlements.
- App icon, bundle identifier, versioning.
