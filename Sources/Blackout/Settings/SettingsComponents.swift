import BlackoutCore
import SwiftUI

struct SettingsSection<Content: View>: View {
    let title: String
    let subtitle: String?
    let content: () -> Content

    init(_ title: String, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 1)
        )
    }
}

struct CaptionText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct MinuteStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let localization: Localization

    private var clampedValue: Binding<Int> {
        Binding(
            get: { value },
            set: { value = min(max($0, range.lowerBound), range.upperBound) }
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer()
            TextField("", value: clampedValue, format: .number)
                .frame(width: 58)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(Text(title))
            Stepper("", value: $value, in: range)
                .labelsHidden()
                .accessibilityLabel(Text(title))
            Text(localization.t("мин", "min"))
                .foregroundColor(.secondary)
                .frame(width: 30, alignment: .leading)
        }
    }
}

extension Binding where Value == Int {
    /// Bridges a "minutes since midnight" value to a time-only `DatePicker`.
    var asMinuteOfDayDate: Binding<Date> {
        Binding<Date>(
            get: {
                let calendar = Calendar.current
                let start = calendar.startOfDay(for: Date())
                return calendar.date(byAdding: .minute, value: Schedule.normalizedMinute(wrappedValue), to: start)
                    ?? start
            },
            set: { newDate in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                wrappedValue = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            }
        )
    }
}
