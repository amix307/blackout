import AppKit
import Combine
import UniformTypeIdentifiers
import BlackoutCore
import BlackoutPresentation
import BlackoutSystem

@MainActor
extension AppController {
    // MARK: - Settings and hotkeys

    func settingsChanged(from old: Settings) {
        let now = Date()
        engine.updateSettings(settings, now: now)
        let newLocalization = Localization(
            preference: settings.language,
            preferredLanguages: Locale.preferredLanguages
        )
        let languageChanged = newLocalization != localization
        if languageChanged {
            localization = newLocalization
            clearNotice()
            logger.log("LANGUAGE \(newLocalization.language.rawValue) preference=\(settings.language.rawValue)")
        }

        let hotKeysChanged = settings.offHotKey != old.offHotKey || settings.enableHotKey != old.enableHotKey
        var outcome: (offStatus: OSStatus?, onStatus: OSStatus?) = (nil, nil)
        if isStarted, hotKeysChanged || languageChanged {
            outcome = registerHotKeys()
        }
        if isStarted, hotKeysChanged {
            // Registration happens before saving: reject a shortcut that Carbon cannot register
            // and restore the previous setting, keeping UI, JSON and active hotkeys in sync.
            var reverted = settings
            if outcome.offStatus != nil, reverted.offHotKey != old.offHotKey {
                reverted.offHotKey = old.offHotKey
            }
            if outcome.onStatus != nil, reverted.enableHotKey != old.enableHotKey {
                reverted.enableHotKey = old.enableHotKey
            }
            if reverted != settings {
                logger.log("HOTKEY change rejected; previous shortcut restored")
                isApplyingSettingsRevert = true
                settings = reverted
                isApplyingSettingsRevert = false
                engine.updateSettings(reverted, now: now)
            }
        }

        do {
            try store.saveSettings(settings)
        } catch {
            logger.log("ERROR saving settings: \(error.localizedDescription)")
            setNotice(localization.settingsSaveFailed(detail: error.localizedDescription))
        }
        if settings.scheduleEnabled != old.scheduleEnabled || settings.autoWakeMode != old.autoWakeMode {
            logger.log("SETTINGS schedule=\(settings.scheduleEnabled) autoWake=\(settings.autoWakeMode.rawValue)")
        }
        if languageChanged {
            settingsWindowController?.languageDidChange(localization)
            diagnosticsWindowController?.languageDidChange(localization)
        }
        rescheduleTimerIfStarted()
        onStateChanged?()
    }

    @discardableResult
    func registerHotKeys() -> (offStatus: OSStatus?, onStatus: OSStatus?) {
        var errors: [String] = []
        var offStatus: OSStatus?
        var onStatus: OSStatus?
        if let status = hotKeys.installError {
            errors.append(localization.hotKeyHandlerInstallFailed(code: status))
        }
        let offHotKey = settings.offHotKey
        let offResult = hotKeys.register(
            id: HotKeyManager.offID, hotKey: offHotKey,
            action: { [weak self] in
                self?.requestManualOff()
            })
        if let (status, message) = registrationFailure(
            offResult, display: offHotKey.display(using: localization))
        {
            offStatus = status
            errors.append(message)
        }
        if let onHotKey = settings.enableHotKey, displayService.supportsProgrammaticEnable {
            let onResult = hotKeys.register(
                id: HotKeyManager.onID, hotKey: onHotKey,
                action: { [weak self] in
                    self?.requestManualOn()
                })
            if let (status, message) = registrationFailure(
                onResult, display: onHotKey.display(using: localization))
            {
                onStatus = status
                errors.append(message)
            }
        } else {
            hotKeys.unregister(id: HotKeyManager.onID)
        }
        hotKeyRegistrationError = errors.isEmpty ? nil : errors.joined(separator: "\n")
        if !errors.isEmpty {
            logger.log("HOTKEY ERROR \(errors.joined(separator: " | "))")
        }
        onStateChanged?()
        return (offStatus, onStatus)
    }

    private func registrationFailure(
        _ outcome: HotKeyRegistrationOutcome,
        display: String
    ) -> (OSStatus, String)? {
        switch outcome {
        case .registered:
            return nil
        case .previousRestored(let newStatus), .registrationFailed(let newStatus):
            return (
                newStatus,
                localization.hotKeyRegistrationFailed(display: display, code: newStatus)
            )
        case .rollbackFailed(let newStatus, let rollbackStatus):
            return (
                newStatus,
                localization.hotKeyRollbackFailed(
                    display: display,
                    code: newStatus,
                    rollbackCode: rollbackStatus
                )
            )
        }
    }

    // MARK: - Settings helpers

    func addSelectedAppFromPanel() {
        let loc = localization
        let panel = NSOpenPanel()
        panel.title = loc.addApplicationPanelTitle
        panel.message = loc.addApplicationPanelMessage
        panel.prompt = loc.addApplicationPanelPrompt
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let bundle = Bundle(url: url)
        guard let identifier = bundle?.bundleIdentifier, !identifier.isEmpty else {
            setNotice(loc.bundleIdentifierMissing)
            objectWillChange.send()
            onStateChanged?()
            return
        }
        if settings.selectedApps.contains(where: { $0.bundleIdentifier == identifier }) {
            setNotice(loc.applicationAlreadyAdded(identifier: identifier))
            objectWillChange.send()
            onStateChanged?()
            return
        }
        let displayName =
            (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        settings.selectedApps.append(SelectedAppRule(bundleIdentifier: identifier, name: displayName, mode: .active))
        logger.log("SELECTED APP added bundle=\(identifier) name=\(displayName)")
    }

    func removeSelectedApp(id: UUID) {
        settings.selectedApps.removeAll { $0.id == id }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginEnabled = enabled
        let previous = launchAtLoginTask
        launchAtLoginTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, self.isStarted else { return }
            await self.applyLaunchAtLogin(enabled)
        }
    }

    func applyLaunchAtLogin(_ enabled: Bool) async {
        do {
            try await launchManager.setEnabled(enabled)
            launchAtLoginEnabled = launchManager.isEnabled
            guard isStarted, !Task.isCancelled else { return }
            logger.log("LAUNCH AT LOGIN \(enabled ? "enabled" : "disabled") path=\(launchManager.plistURL.path)")
            setNotice(enabled ? localization.launchAtLoginEnabledNotice : localization.launchAtLoginDisabledNotice)
        } catch {
            launchAtLoginEnabled = launchManager.isEnabled
            guard isStarted, !Task.isCancelled else { return }
            logger.log("ERROR launch at login: \(error.localizedDescription)")
            setNotice(localization.launchAtLoginFailed(detail: error.localizedDescription))
        }
        objectWillChange.send()
        onStateChanged?()
    }

    func refreshLaunchAgentPathIfNeeded() async {
        do {
            if try await launchManager.refreshPathIfNeeded() {
                launchAtLoginEnabled = launchManager.isEnabled
                logger.log("LAUNCH AT LOGIN path updated=\(launchManager.plistURL.path)")
            }
        } catch {
            logger.log("ERROR launch at login path: \(error.localizedDescription)")
            setNotice(localization.launchAgentUpdateFailed(detail: error.localizedDescription))
            objectWillChange.send()
            onStateChanged?()
        }
    }

    var launchAgentPath: String { launchManager.plistURL.path }

    // MARK: - Windows

    func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(controller: self)
        }
        settingsWindowController?.show()
    }

    func showDiagnostics() {
        if diagnosticsWindowController == nil {
            diagnosticsWindowController = DiagnosticsWindowController(controller: self)
        }
        diagnosticsWindowController?.show()
    }
}
