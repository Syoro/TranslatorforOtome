import Foundation
import AppKit

let defaults = UserDefaults.standard
let oldKey = "appearancePreferences.v1"
let newKey = "appearancePreferences.v2"
// This executable has its own defaults domain; it never uses the real app's bundle ID.
defaults.removeObject(forKey: oldKey)
defaults.removeObject(forKey: newKey)
defer {
    defaults.removeObject(forKey: oldKey)
    defaults.removeObject(forKey: newKey)
}
let initial = AppearancePreferences.load()
precondition(initial.backgroundOpacity == 0)
precondition(initial.translationFontSize == 22)
precondition(initial.outlineRGB.count == 3)
defaults.removeObject(forKey: newKey)
let legacy: [String: Any] = ["translationFontSize": 35, "backgroundOpacity": 0.8, "backgroundRGB": [0.2, 0.3, 0.4], "originalFontSize": 18]
defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: oldKey)
let migrated = AppearancePreferences.load()
precondition(migrated.translationFontSize == 35)
precondition(migrated.backgroundOpacity == 0)
precondition(migrated.backgroundRGB == [0.2, 0.3, 0.4])
var changed = migrated
changed.outlineRGB = [1, 0.2, 0.3]
changed.backgroundOpacity = 0.4
changed.translationFontSize = 30
changed.save()
let restored = AppearancePreferences.load()
precondition(restored.outlineRGB == changed.outlineRGB)
precondition(restored.translationFontSize == 30)
precondition(restored.backgroundOpacity == 0.4)
changed.backgroundOpacity = -1
changed.translationFontSize = 100
changed.outlineRGB = [3, -2, 0.5]
changed.save()
let clamped = AppearancePreferences.load()
precondition(clamped.backgroundOpacity == 0)
precondition(clamped.translationFontSize == 72)
precondition(clamped.outlineRGB == [1, 0, 0.5])
print("PASS: transparent defaults, v1 migration, color/font persistence and bounds")
