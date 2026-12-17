import BlackoutCore
import Foundation

public enum DateFormats {
    public static func time(_ date: Date, localization: Localization) -> String {
        let formatter = DateFormatter()
        formatter.locale = localization.locale
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    public static func full(_ date: Date, localization: Localization) -> String {
        let formatter = DateFormatter()
        formatter.locale = localization.locale
        formatter.dateFormat = localization.t("dd.MM.yyyy HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss.SSS")
        return formatter.string(from: date)
    }

    public static func relative(_ date: Date, now: Date, localization: Localization) -> String {
        let calendar = Calendar.autoupdatingCurrent
        let timeFormatter = DateFormatter()
        timeFormatter.locale = localization.locale
        timeFormatter.dateFormat = "HH:mm"
        let timeText = timeFormatter.string(from: date)

        if calendar.isDate(date, inSameDayAs: now) {
            return localization.t("сегодня в \(timeText)", "today at \(timeText)")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
            calendar.isDate(date, inSameDayAs: tomorrow)
        {
            return localization.t("завтра в \(timeText)", "tomorrow at \(timeText)")
        }
        let dayFormatter = DateFormatter()
        dayFormatter.locale = localization.locale
        dayFormatter.dateFormat = localization.t("EEE, d MMM", "EEE, MMM d")
        let day = dayFormatter.string(from: date)
        return localization.t("\(day) в \(timeText)", "\(day) at \(timeText)")
    }

    public static func duration(_ seconds: TimeInterval, localization: Localization) -> String {
        let total = max(1, Int(ceil(seconds)))
        if total >= 3600 {
            let hours = total / 3600
            let minutes = (total % 3600) / 60
            if minutes > 0 { return localization.t("\(hours) ч \(minutes) мин", "\(hours) h \(minutes) min") }
            return localization.t("\(hours) ч", "\(hours) h")
        }
        if total >= 60 {
            let minutes = total / 60
            let remainder = total % 60
            if remainder > 0 { return localization.t("\(minutes) мин \(remainder) с", "\(minutes) min \(remainder) s") }
            return localization.t("\(minutes) мин", "\(minutes) min")
        }
        return localization.t("\(total) с", "\(total) s")
    }

    public static func hhmm(_ minuteOfDay: Int) -> String {
        let minute = Schedule.normalizedMinute(minuteOfDay)
        return String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    public static func utcOffset(_ date: Date) -> String {
        let seconds = TimeZone.current.secondsFromGMT(for: date)
        let sign = seconds >= 0 ? "+" : "-"
        let value = abs(seconds)
        return String(format: "%@%02d:%02d", sign, value / 3600, (value % 3600) / 60)
    }
}
