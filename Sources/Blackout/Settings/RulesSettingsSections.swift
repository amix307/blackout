import BlackoutCore
import BlackoutPresentation
import SwiftUI

struct OrdinaryIdleSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsDayIdleTitle, subtitle: loc.settingsDayIdleSubtitle) {
            Toggle(loc.settingsDayIdleToggle, isOn: $controller.settings.idleEnabled)
            MinuteStepper(
                title: loc.settingsDayIdleTimeout,
                value: $controller.settings.idleTimeoutMinutes,
                range: 1...720,
                localization: loc
            )
            CaptionText(loc.settingsDayIdleCaption)
        }
    }
}

struct NightIdleSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsNightIdleTitle, subtitle: loc.settingsNightIdleSubtitle) {
            Toggle(loc.settingsNightIdleToggle, isOn: $controller.settings.nightIdleEnabled)
            HStack(spacing: 12) {
                Text(loc.settingsNightInterval)
                Text(loc.settingsFrom)
                DatePicker(
                    "", selection: $controller.settings.nightStartMinute.asMinuteOfDayDate,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .accessibilityLabel(Text(loc.settingsNightStartAccessibility))
                Text(loc.settingsTo)
                DatePicker(
                    "", selection: $controller.settings.nightEndMinute.asMinuteOfDayDate,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .accessibilityLabel(Text(loc.settingsNightEndAccessibility))
                Spacer()
            }
            MinuteStepper(
                title: loc.settingsNightTimeout,
                value: $controller.settings.nightTimeoutMinutes,
                range: 1...720,
                localization: loc
            )
            if controller.settings.nightIdleEnabled,
                Schedule.normalizedMinute(controller.settings.nightStartMinute)
                    == Schedule.normalizedMinute(controller.settings.nightEndMinute)
            {
                Text(loc.settingsNightEmptyInterval)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            CaptionText(loc.settingsNightIdleCaption)
        }
    }
}

struct StrictScheduleSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        let loc = controller.localization
        SettingsSection(loc.settingsScheduleTitle, subtitle: loc.settingsScheduleSubtitle) {
            Toggle(loc.settingsScheduleToggle, isOn: $controller.settings.scheduleEnabled)
            HStack(spacing: 12) {
                Text(loc.settingsScheduleTime)
                DatePicker(
                    "", selection: $controller.settings.scheduleMinuteOfDay.asMinuteOfDayDate,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .accessibilityLabel(Text(loc.settingsScheduleTimeAccessibility))
                Spacer()
            }
            HStack(spacing: 6) {
                Text(loc.settingsScheduleDays)
                ForEach(1...7, id: \.self) { day in
                    Toggle(
                        loc.weekdayShortNames[day - 1],
                        isOn: Binding(
                            get: { controller.settings.scheduleWeekdays.contains(day) },
                            set: { isOn in
                                if isOn {
                                    controller.settings.scheduleWeekdays.insert(day)
                                } else {
                                    controller.settings.scheduleWeekdays.remove(day)
                                }
                            }
                        )
                    )
                    .toggleStyle(.button)
                }
            }
            if controller.settings.scheduleEnabled {
                if let next = controller.nextScheduleDescription() {
                    Text(loc.settingsScheduleNext(relative: next))
                        .font(.callout.weight(.medium))
                } else {
                    Text(loc.settingsScheduleNotFiring)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            CaptionText(loc.settingsScheduleCaption)
        }
    }
}
