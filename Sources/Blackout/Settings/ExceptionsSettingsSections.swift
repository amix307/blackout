import BlackoutCore
import BlackoutPresentation
import SwiftUI

struct ExceptionsSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsExceptionsTitle, subtitle: loc.settingsExceptionsSubtitle) {
            Toggle(loc.settingsVideoToggle, isOn: $controller.settings.videoExceptionEnabled)
            CaptionText(loc.settingsVideoCaption)

            Divider()

            Toggle(loc.settingsCallsToggle, isOn: $controller.settings.callExceptionEnabled)
            CaptionText(loc.settingsCallsCaption)

            Divider()

            Toggle(loc.settingsScreenShareToggle, isOn: $controller.settings.screenShareExceptionEnabled)
            CaptionText(loc.settingsScreenShareCaption)

            Divider()

            Toggle(loc.settingsSelectedAppsToggle, isOn: $controller.settings.selectedAppsExceptionEnabled)
            CaptionText(loc.settingsSelectedAppsCaption)

            selectedAppsList(localization: loc)

            HStack {
                Button(loc.settingsAddApplication) {
                    controller.addSelectedAppFromPanel()
                }
                Spacer()
            }
        }
    }

    @ViewBuilder
    private func selectedAppsList(localization: Localization) -> some View {
        if !controller.settings.selectedApps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach($controller.settings.selectedApps) { $rule in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rule.name).font(.callout.weight(.medium))
                            Text(rule.bundleIdentifier).font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle(localization.settingsOn, isOn: $rule.enabled)
                            .labelsHidden()
                            .accessibilityLabel(
                                Text(localization.settingsSelectedAppEnabledAccessibility(name: rule.name)))
                        Picker("", selection: $rule.mode) {
                            ForEach(AppExceptionMode.allCases, id: \.self) { mode in
                                Text(mode.title(using: localization)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 210)
                        .accessibilityLabel(Text(localization.settingsSelectedAppModeAccessibility(name: rule.name)))
                        Button(localization.settingsRemove) {
                            controller.removeSelectedApp(id: rule.id)
                        }
                        .buttonStyle(.borderless)
                        .foregroundColor(.red)
                    }
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                    )
                }
            }
        }
    }
}

struct AutoWakeSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsAutoWakeTitle, subtitle: loc.settingsAutoWakeSubtitle) {
            if controller.displayService.supportsProgrammaticEnable {
                Picker(loc.settingsAutoWakeMode, selection: $controller.settings.autoWakeMode) {
                    ForEach(AutoWakeMode.allCases, id: \.self) { mode in
                        Text(mode.title(using: loc)).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
                CaptionText(loc.settingsAutoWakeCaption)
            } else {
                Text(loc.settingsAutoWakeUnavailable)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct LoginSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsLoginTitle) {
            Toggle(
                loc.settingsLoginToggle,
                isOn: Binding(
                    get: { controller.launchAtLoginEnabled },
                    set: { controller.setLaunchAtLogin($0) }
                ))
            CaptionText(loc.settingsLoginCaption(agentPath: controller.launchAgentPath))
        }
    }
}

struct SettingsFooter: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        VStack(alignment: .leading, spacing: 4) {
            Text(loc.settingsStorageCaption(path: controller.store.directoryURL.path))
            Text(loc.settingsFooterCaption)
        }
        .font(.caption2)
        .foregroundColor(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 2)
    }
}
