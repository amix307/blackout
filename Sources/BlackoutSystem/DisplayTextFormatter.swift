import BlackoutCore
import Foundation

/// Shared human-readable display description for the app diagnostics and `blackoutctl`.
public enum DisplayTextFormatter {
    public static func describe(_ display: DisplayDescriptor, using localization: Localization) -> String {
        let kind: String
        if display.isBuiltin {
            kind = localization.t("встроенный", "built-in")
        } else if display.isVirtual {
            kind = localization.t("виртуальный fallback", "virtual fallback")
        } else {
            kind = localization.t("внешний", "external")
        }
        let name = display.name.isEmpty ? localization.t("«без имени»", "“unnamed”") : display.name
        let mainSuffix = display.isMain ? " main" : ""
        return "id=\(display.id) \(name) [\(kind)] uuid=\(display.uuid) vendor=\(display.vendorID) "
            + "model=\(display.modelID) serial=\(display.serialNumber) \(display.width)x\(display.height)\(mainSuffix)"
    }
}
