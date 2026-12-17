import BlackoutCore
import BlackoutPresentation
import SwiftUI

struct LanguageSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsLanguageTitle, subtitle: loc.settingsLanguageSubtitle) {
            Picker("", selection: $controller.settings.language) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.title(using: loc)).tag(language)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 440)
            .accessibilityLabel(Text(loc.settingsLanguageTitle))
        }
    }
}

struct ManualSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsManualTitle) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc.settingsTurnOffTitle)
                    CaptionText(loc.settingsTurnOffCaption)
                }
                Spacer()
                HotKeyRecorder(
                    config: controller.settings.offHotKey,
                    allowsClear: false,
                    label: loc.hotkeyRecorderOffLabel,
                    localization: loc
                ) { newValue in
                    if let newValue { controller.settings.offHotKey = newValue }
                }
                .frame(width: 190, height: 26)
            }

            Divider()

            if controller.displayService.supportsProgrammaticEnable {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc.settingsTurnOnTitle)
                        CaptionText(loc.settingsTurnOnCaption)
                    }
                    Spacer()
                    HotKeyRecorder(
                        config: controller.settings.enableHotKey,
                        allowsClear: true,
                        label: loc.hotkeyRecorderOnLabel,
                        localization: loc
                    ) { newValue in
                        controller.settings.enableHotKey = newValue
                    }
                    .frame(width: 190, height: 26)
                }
                CaptionText(loc.settingsMechanismCaption(mechanismName: controller.displayService.mechanismName ?? "—"))
            } else {
                Text(loc.settingsTurnOnUnavailableText)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
