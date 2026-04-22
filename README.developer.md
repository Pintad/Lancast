# OpenFlowCast - Developer README

## Modules
- `OpenFlowCastCore`: préférences, dépendances, erreurs, logs, restauration session, nettoyage runtime.
- `OpenFlowCastApp`: point d'entrée exécutable minimal.

## Principes
- Types métiers explicites (`AppPreferences`, `DependencyStatus`, `AppError`).
- Services testables injectables (`PreferencesStoring`).
- Séparation message technique/log vs message utilisateur (`ErrorPresenter`).

## Tests
- `swift test`

## Prochaines étapes techniques
- Raccorder les ViewModels à une app SwiftUI macOS complète (`Settings`, `Logs`, `Session`).
- Ajouter tests UI (XCTest UI) côté Xcode project quand disponible.
