import Foundation
import OpenFlowCastCore

let store = PreferencesStore()
let preferences = store.load()
print("OpenFlowCast bootstrap loaded. Preferred local port: \(preferences.preferredLocalPort)")
