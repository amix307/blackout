import AppKit
import BlackoutCore
import SwiftUI

final class HotKeyRecorderNSView: NSView {
    var config: HotKeyConfig? {
        didSet {
            needsDisplay = true
            refreshAccessibility()
        }
    }
    var allowsClear = false
    var label = "Hotkey"
    var localization = Localization(language: .russian)
    var onRecord: ((HotKeyConfig?) -> Void)?
    private(set) var isRecording = false {
        didSet {
            needsDisplay = true
            refreshAccessibility()
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 190, height: 26) }
    override var isOpaque: Bool { false }

    override func accessibilityLabel() -> String? { label }

    override func accessibilityValue() -> Any? {
        if isRecording {
            return localization.t("запись сочетания", "recording shortcut")
        }
        if let config {
            return config.display(using: localization)
        }
        return localization.t("не задана", "not set")
    }

    override func accessibilityHelp() -> String? {
        localization.t(
            "Нажмите, затем введите сочетание клавиш. Escape — отмена.",
            "Press, then type a keyboard shortcut. Escape cancels."
        )
    }

    override func accessibilityPerformPress() -> Bool {
        window?.makeFirstResponder(self)
        isRecording = true
        return true
    }

    func refreshAccessibility() {
        setAccessibilityLabel(label)
        setAccessibilityValue(accessibilityValue())
        setAccessibilityHelp(accessibilityHelp())
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        // Escape cancels recording.
        if event.keyCode == 53 {
            isRecording = false
            return
        }
        // Delete/forward-delete clears optional hotkeys.
        if event.keyCode == 51 || event.keyCode == 117, allowsClear {
            isRecording = false
            onRecord?(nil)
            return
        }

        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let carbon = HotKeyFormatting.carbonModifiers(from: flags)
        guard HotKeyDisplay.isUsableGlobalModifier(carbon) else {
            NSSound.beep()
            return
        }
        let keyCode = UInt32(event.keyCode)
        let hotKey = HotKeyConfig(keyCode: keyCode, modifiers: carbon)
        isRecording = false
        onRecord?(hotKey)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        if isRecording {
            NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
        } else {
            NSColor.controlBackgroundColor.setFill()
        }
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 2 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if isRecording {
            text =
                allowsClear
                ? localization.t("Нажмите сочетание… (Delete — очистить)", "Press a shortcut… (Delete to clear)")
                : localization.t("Нажмите сочетание…", "Press a shortcut…")
            color = .labelColor
        } else if let config {
            text = config.display(using: localization)
            color = .labelColor
        } else {
            text = localization.t("не задана", "not set")
            color = .secondaryLabelColor
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let textRect = NSRect(x: 6, y: (bounds.height - size.height) / 2, width: bounds.width - 12, height: size.height)
        (text as NSString).draw(in: textRect, withAttributes: attributes)
    }
}

struct HotKeyRecorder: NSViewRepresentable {
    var config: HotKeyConfig?
    var allowsClear: Bool
    var label: String
    var localization: Localization
    var onChange: (HotKeyConfig?) -> Void

    func makeNSView(context: Context) -> HotKeyRecorderNSView {
        let view = HotKeyRecorderNSView()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        configure(view)
        return view
    }

    func updateNSView(_ nsView: HotKeyRecorderNSView, context: Context) {
        configure(nsView)
    }

    private func configure(_ view: HotKeyRecorderNSView) {
        view.allowsClear = allowsClear
        view.label = label
        view.localization = localization
        view.onRecord = { onChange($0) }
        if view.config != config {
            view.config = config
        } else {
            view.refreshAccessibility()
        }
    }
}
