import Foundation

public enum Schedule {
    public static func normalizedMinute(_ minute: Int) -> Int {
        let m = minute % 1440
        return m < 0 ? m + 1440 : m
    }

    /// Half-open interval [start, end). Handles intervals crossing midnight.
    /// Equal start and end means an empty interval.
    public static func isMinute(_ minute: Int, inIntervalFrom start: Int, to end: Int) -> Bool {
        let s = normalizedMinute(start)
        let e = normalizedMinute(end)
        let m = normalizedMinute(minute)
        if s == e { return false }
        if s < e { return m >= s && m < e }
        return m >= s || m < e
    }

    /// ISO weekday: 1 = Monday ... 7 = Sunday.
    public static func isoWeekday(for date: Date, calendar: Calendar) -> Int {
        let weekday = calendar.component(.weekday, from: date)  // 1 = Sunday ... 7 = Saturday
        return ((weekday + 5) % 7) + 1
    }

    /// Wall-clock occurrence on the local calendar day containing `date`.
    /// Returns nil for a nonexistent local time (spring-forward DST gap).
    public static func occurrence(
        onLocalDayOf date: Date,
        minuteOfDay: Int,
        calendar: Calendar
    ) -> Date? {
        let normalized = normalizedMinute(minuteOfDay)
        let hour = normalized / 60
        let minute = normalized % 60
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = day.year, let month = day.month, let dayOfMonth = day.day else { return nil }

        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = dayOfMonth
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        comps.nanosecond = 0

        guard let candidate = calendar.date(from: comps) else { return nil }
        let got = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: candidate)
        let valid =
            got.year == year && got.month == month && got.day == dayOfMonth
            && got.hour == hour && got.minute == minute
        return valid ? candidate : nil
    }

    /// Stable wall-clock identity of a schedule occurrence. Lexicographically sortable.
    public static func occurrenceKey(for date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d-%02d-%02dT%02d:%02d",
            c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0
        )
    }

    /// Next scheduled wall-clock occurrence strictly after `reference`.
    public static func nextOccurrence(
        after reference: Date,
        minuteOfDay: Int,
        weekdays: Set<Int>,
        calendar: Calendar
    ) -> Date? {
        let days = weekdays.intersection(Set(1...7))
        guard !days.isEmpty else { return nil }
        let start = calendar.startOfDay(for: reference)
        // Two weeks cover "today's time already passed", a full week, and a weekly occurrence
        // skipped because its local time does not exist during a DST spring-forward day.
        for offset in 0...14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            guard let occurrence = occurrence(onLocalDayOf: day, minuteOfDay: minuteOfDay, calendar: calendar) else {
                continue
            }
            guard days.contains(isoWeekday(for: occurrence, calendar: calendar)) else { continue }
            if occurrence > reference { return occurrence }
        }
        return nil
    }

    /// Earliest scheduled occurrence in `(previous, now]` that the engine was continuously running for.
    /// Used for a once-only schedule trigger during normal polling.
    public static func dueOccurrence(
        previous: Date,
        now: Date,
        minuteOfDay: Int,
        weekdays: Set<Int>,
        calendar: Calendar
    ) -> Date? {
        guard previous < now else { return nil }
        let days = weekdays.intersection(Set(1...7))
        guard !days.isEmpty else { return nil }
        let base = calendar.startOfDay(for: now)
        var best: Date?
        for offset in -1...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: base) else { continue }
            guard let occurrence = occurrence(onLocalDayOf: day, minuteOfDay: minuteOfDay, calendar: calendar) else {
                continue
            }
            guard days.contains(isoWeekday(for: occurrence, calendar: calendar)) else { continue }
            if occurrence > previous, occurrence <= now {
                if let current = best {
                    if occurrence < current { best = occurrence }
                } else {
                    best = occurrence
                }
            }
        }
        return best
    }
}
