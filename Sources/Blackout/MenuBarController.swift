import AppKit
import BlackoutCore
import BlackoutPresentation

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let controller: AppController
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!

    init(controller: AppController) {
        self.controller = controller
        super.init()
    }

    func install() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel("Blackout")
        }

        menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        controller.onStateChanged = { [weak self] in
            self?.updateStatusIcon()
        }
        updateStatusIcon()
    }

    func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let isOff = controller.engine.monitorState.isSoftwareOff
        let symbolName = isOff ? "display.slash" : "display"
        let image =
            NSImage(systemSymbolName: symbolName, accessibilityDescription: "Blackout")
            ?? NSImage(systemSymbolName: "display", accessibilityDescription: "Blackout")
        image?.isTemplate = true
        button.image = image
        button.toolTip = "Blackout — \(controller.monitorStatusLine())"
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Refresh observed state right before showing the menu. This may schedule a due command.
        controller.pollNow(reason: "menu")
        rebuildMenu(menu)
    }

    private func rebuildMenu(_ menu: NSMenu) {
        let loc = controller.localization
        menu.removeAllItems()
        let now = Date()

        addInfo(controller.monitorStatusLine(), to: menu, color: .labelColor, weight: .semibold)
        addInfo(controller.lastCommandLine(), to: menu, color: .secondaryLabelColor)

        if let pauseLine = controller.pauseLine(at: now) {
            addInfo(pauseLine, to: menu, color: .systemOrange)
        }
        for exception in controller.engine.activeExceptions {
            addInfo(exception.menuReason(using: loc), to: menu, color: .systemOrange)
        }
        for line in controller.automationLines(at: now) {
            addInfo(line, to: menu, color: .secondaryLabelColor)
        }
        if let notice = controller.notice {
            addInfo(notice, to: menu, color: .systemRed)
        }

        menu.addItem(.separator())

        let offTitle = loc.turnOffMonitor(hotkey: controller.settings.offHotKey.display(using: loc))
        let offItem = NSMenuItem(title: offTitle, action: #selector(manualOff(_:)), keyEquivalent: "")
        offItem.target = self
        offItem.isEnabled = controller.engine.monitorState.isActive
        menu.addItem(offItem)

        if controller.displayService.supportsProgrammaticEnable {
            let onHotKey = controller.settings.enableHotKey?.display(using: loc)
            let onItem = NSMenuItem(
                title: loc.turnOnMonitor(hotkey: onHotKey),
                action: #selector(manualOn(_:)),
                keyEquivalent: ""
            )
            onItem.target = self
            onItem.isEnabled =
                controller.engine.monitorState.isSoftwareOff
                && controller.engine.persisted.softwareDisabledTarget != nil
            menu.addItem(onItem)
        } else if controller.engine.monitorState.isSoftwareOff {
            addInfo(loc.turnOnUnavailableInfo, to: menu, color: .secondaryLabelColor)
        }

        menu.addItem(.separator())

        let pauseItem = NSMenuItem(title: loc.pauseAutomation, action: nil, keyEquivalent: "")
        let pauseMenu = NSMenu()
        pauseMenu.autoenablesItems = false
        for minutes in [30, 60, 120, 240, 480] {
            addPauseItem(loc.pauseDuration(minutes: minutes), minutes: minutes, to: pauseMenu)
        }
        pauseMenu.addItem(.separator())
        let indefiniteItem = NSMenuItem(
            title: loc.pauseUntilResumed,
            action: #selector(pauseFromMenu(_:)),
            keyEquivalent: ""
        )
        indefiniteItem.target = self
        indefiniteItem.representedObject = nil
        pauseMenu.addItem(indefiniteItem)
        pauseItem.submenu = pauseMenu
        menu.addItem(pauseItem)

        let resumeItem = NSMenuItem(
            title: loc.resumeAutomation,
            action: #selector(resumeAutomation(_:)),
            keyEquivalent: ""
        )
        resumeItem.target = self
        resumeItem.isEnabled = controller.pauseLine(at: now) != nil
        menu.addItem(resumeItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: loc.menuSettings,
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        menu.addItem(settingsItem)

        let diagnosticsItem = NSMenuItem(
            title: loc.menuDiagnostics,
            action: #selector(openDiagnostics(_:)),
            keyEquivalent: ""
        )
        diagnosticsItem.target = self
        menu.addItem(diagnosticsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: loc.menuQuit,
            action: #selector(quit(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func addInfo(
        _ text: String,
        to menu: NSMenu,
        color: NSColor = .secondaryLabelColor,
        weight: NSFont.Weight = .regular
    ) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        item.attributedTitle = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: weight),
                .foregroundColor: color,
                .paragraphStyle: paragraph,
            ]
        )
        menu.addItem(item)
    }

    private func addPauseItem(_ title: String, minutes: Int, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: #selector(pauseFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = NSNumber(value: minutes)
        menu.addItem(item)
    }

    // MARK: - Actions

    @objc private func manualOff(_ sender: Any?) {
        controller.requestManualOff()
    }

    @objc private func manualOn(_ sender: Any?) {
        controller.requestManualOn()
    }

    @objc private func pauseFromMenu(_ sender: NSMenuItem) {
        let minutes = (sender.representedObject as? NSNumber)?.intValue
        controller.pauseAutomation(minutes: minutes)
    }

    @objc private func resumeAutomation(_ sender: Any?) {
        controller.resumeAutomation()
    }

    @objc private func openSettings(_ sender: Any?) {
        controller.showSettings()
    }

    @objc private func openDiagnostics(_ sender: Any?) {
        controller.showDiagnostics()
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}
