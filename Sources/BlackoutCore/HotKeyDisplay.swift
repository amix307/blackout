import Foundation

/// Human-readable representation of a Carbon global hotkey (modifiers + virtual key code).
public enum HotKeyDisplay {
    /// A global hotkey needs at least one of Command, Option, or Control so it does not steal
    /// ordinary typing. Shift alone is not enough.
    public static func isUsableGlobalModifier(_ carbon: UInt32) -> Bool {
        let required = HotKeyConfig.modifierCommand | HotKeyConfig.modifierOption | HotKeyConfig.modifierControl
        return (carbon & required) != 0
    }

    public static func display(carbonModifiers: UInt32, keyCode: UInt32, localization: Localization) -> String {
        var result = ""
        if carbonModifiers & HotKeyConfig.modifierShift != 0 { result += "⇧" }
        if carbonModifiers & HotKeyConfig.modifierControl != 0 { result += "⌃" }
        if carbonModifiers & HotKeyConfig.modifierOption != 0 { result += "⌥" }
        if carbonModifiers & HotKeyConfig.modifierCommand != 0 { result += "⌘" }
        return result + keyName(for: keyCode, localization: localization)
    }

    public static func keyName(for keyCode: UInt32, localization: Localization) -> String {
        let names: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
            27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
            46: "M", 47: ".", 50: "`",
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 117: "⌦",
            115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            123: "←", 124: "→", 125: "↑", 126: "↓",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        return names[keyCode] ?? localization.t("код \(keyCode)", "key \(keyCode)")
    }
}
