import BlackoutCore
import Foundation

final class HotKeyDisplayTests: TestCase {
    private let ru = Localization(language: .russian)
    private let en = Localization(language: .english)

    @objc func testDefaultHotKeysDisplay() {
        XCTAssertEqual(HotKeyConfig.defaultOff.display(using: ru), "⌃⌥⌘M")
        XCTAssertEqual(HotKeyConfig.defaultOff.display(using: en), "⌃⌥⌘M")
        XCTAssertEqual(HotKeyConfig.defaultOn.display(using: ru), "⇧⌃⌥⌘M")
        XCTAssertEqual(HotKeyConfig.defaultOn.display(using: en), "⇧⌃⌥⌘M")
    }

    @objc func testDisplayIsDerivedFromKeyCodeAndModifiers() {
        let commandA = HotKeyConfig(keyCode: 0, modifiers: HotKeyConfig.modifierCommand)
        XCTAssertEqual(commandA.display(using: ru), "⌘A")
        let controlOptionF5 = HotKeyConfig(
            keyCode: 96, modifiers: HotKeyConfig.modifierControl | HotKeyConfig.modifierOption)
        XCTAssertEqual(controlOptionF5.display(using: en), "⌃⌥F5")
        XCTAssertEqual(HotKeyDisplay.keyName(for: 99, localization: ru), "F3")
        XCTAssertEqual(HotKeyDisplay.keyName(for: 999, localization: ru), "код 999")
        XCTAssertEqual(HotKeyDisplay.keyName(for: 999, localization: en), "key 999")
    }

    @objc func testUsableGlobalModifierRequiresCommandOptionOrControl() {
        XCTAssertTrue(HotKeyDisplay.isUsableGlobalModifier(HotKeyConfig.modifierCommand))
        XCTAssertTrue(HotKeyDisplay.isUsableGlobalModifier(HotKeyConfig.modifierOption))
        XCTAssertTrue(HotKeyDisplay.isUsableGlobalModifier(HotKeyConfig.modifierControl))
        XCTAssertFalse(HotKeyDisplay.isUsableGlobalModifier(HotKeyConfig.modifierShift))
        XCTAssertFalse(HotKeyDisplay.isUsableGlobalModifier(0))
    }

    @objc func testEncodedHotKeyDoesNotStoreDerivedDisplayString() {
        let data = try! JSONEncoder().encode(HotKeyConfig.defaultOff)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("display"))
        let decoded = try! JSONDecoder().decode(HotKeyConfig.self, from: data)
        XCTAssertEqual(decoded, .defaultOff)
        XCTAssertEqual(decoded.display(using: ru), "⌃⌥⌘M")
    }
}
