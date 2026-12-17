import AppKit
import BlackoutCore
import BlackoutPresentation
import SwiftUI

struct SettingsView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                LanguageSettingsSection(controller: controller)
                ManualSettingsSection(controller: controller)
                OrdinaryIdleSettingsSection(controller: controller)
                NightIdleSettingsSection(controller: controller)
                StrictScheduleSettingsSection(controller: controller)
                ExceptionsSettingsSection(controller: controller)
                AutoWakeSettingsSection(controller: controller)
                LoginSettingsSection(controller: controller)
                SettingsFooter(controller: controller)
            }
            .padding(20)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 680, idealWidth: 760, minHeight: 520, idealHeight: 860)
    }

    private var header: some View {
        let loc = controller.localization
        return VStack(alignment: .leading, spacing: 5) {
            Text("Blackout").font(.title2.weight(.bold))
            Text(loc.settingsHeaderSubtitle)
                .font(.callout)
                .foregroundColor(.secondary)
            Text(controller.monitorStatusLine())
                .font(.callout.weight(.medium))
                .padding(.top, 3)
            Text(controller.lastCommandLine())
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = controller.hotKeyRegistrationError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notice = controller.notice {
                Text(notice)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let controller: AppController

    init(controller: AppController) {
        self.controller = controller
        let hostingView = NSHostingView(rootView: SettingsView(controller: controller))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 840),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = controller.localization.settingsWindowTitle
        window.contentView = hostingView
        window.minSize = NSSize(width: 680, height: 480)
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("BlackoutSettingsWindow")
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Called after the interface language changes: SwiftUI re-renders itself, the window title does not.
    func languageDidChange(_ localization: Localization) {
        window?.title = localization.settingsWindowTitle
    }
}
