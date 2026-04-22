# RELEASE

## Checklist release
- [ ] Version app (CFBundleShortVersionString) mise à jour.
- [ ] Build number (CFBundleVersion) incrémenté.
- [ ] Tests unitaires passants.
- [ ] Vérification manuelle session cast nominale.
- [ ] Vérification fallback transcodage.
- [ ] Vérification erreurs utilisateur (UI) et logs techniques.
- [ ] Vérification export diagnostics.
- [ ] Signature Developer ID valide.
- [ ] Notarisation et stapling effectués.

## Export .app
1. Archive Xcode en Release.
2. Organizer > Distribute App.
3. Choisir `Developer ID` pour distribution hors App Store.
4. Exporter l'app signée.

## Validation finale
- Ouvrir l'app sur machine de test vierge.
- Confirmer lancement sans alerte Gatekeeper après notarization+staple.
