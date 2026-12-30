import Foundation

/// The time a due date gets when only a day was given: the end of the working day.
public enum DueDateDefaults {
    public static let hour = 17

    /// `day` at ``hour``.
    public static func endOfWorkday(on day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.startOfDay(for: day)) ?? day
    }
}

/// A part of a quick-add text that was understood.
public struct QuickAddToken: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case dueDate
        case priority
        case label
        case project
    }

    public let kind: Kind
    /// The words as typed, e.g. "morgen 9 Uhr".
    public let text: String
}

/// What ``QuickAddParser`` read from a text.
public struct QuickAddResult: Equatable, Sendable {
    /// The text without the recognized parts.
    public var title: String
    public var dueDate: Date?
    public var priority: TaskPriority?
    /// Label names as they are spelled in the known labels.
    public var labelNames: [String]
    /// The project name as it is spelled in the known projects.
    public var projectName: String?
    public var tokens: [QuickAddToken]
}

/// Reads due dates, priorities, labels and a project from a task title typed in one line, in
/// German and English at the same time:
///
/// | Typed | Means |
/// |---|---|
/// | `heute`, `today`, `morgen`, `tomorrow`, `übermorgen` | that day |
/// | `Montag` … `Sonntag`, `monday` … `sunday` (also with `am`, `on`, `nächsten`, `next`) | the next such day after today |
/// | `nächste Woche`, `next week` | Monday of next week |
/// | `in 3 Tagen`, `in 2 weeks`, `in 1 Monat` | that many days, weeks or months from today |
/// | `24.12.`, `24.12.2026`, `2026-12-24` | that date (without a year: the next such date) |
/// | `9 Uhr`, `um 9`, `at 9`, `9:30`, `14h`, `9am`, `9 pm` | that time; alone it means today, or tomorrow once it has passed |
/// | `!1` … `!4`, `!dringend`/`!urgent`, `!hoch`/`!high`, `!mittel`/`!medium`, `!niedrig`/`!low` | priority (`!1` is urgent) |
/// | `#Label` | a known label, ignoring case |
/// | `@Projekt` | a known project; spaces in its name are left out, a unique beginning is enough |
///
/// A day without a time is due at ``DueDateDefaults/hour``. Labels and projects that are not
/// known stay in the title, so nothing typed gets lost. The parser is pure: it depends only on
/// its arguments.
public struct QuickAddParser: Sendable {
    public let now: Date
    public let calendar: Calendar
    public let projectNames: [String]
    public let labelNames: [String]

    public init(now: Date, calendar: Calendar, projectNames: [String] = [], labelNames: [String] = []) {
        self.now = now
        self.calendar = calendar
        self.projectNames = projectNames
        self.labelNames = labelNames
    }

    public func parse(_ text: String) -> QuickAddResult {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var result = QuickAddResult(title: "", dueDate: nil, priority: nil, labelNames: [], projectName: nil, tokens: [])
        var titleWords: [String] = []
        var day: Date?
        var time: DateComponents?
        var dateWords: [String] = []

        var index = 0
        while index < words.count {
            let rest = Array(words[index...])
            if let (count, value) = matchDay(rest), day == nil {
                day = value
                dateWords += rest.prefix(count)
                index += count
            } else if let (count, value) = matchTime(rest), time == nil {
                time = value
                dateWords += rest.prefix(count)
                index += count
            } else if let priority = matchPriority(rest[0]), result.priority == nil {
                result.priority = priority
                result.tokens.append(QuickAddToken(kind: .priority, text: rest[0]))
                index += 1
            } else if let label = matchLabel(rest[0]) {
                if !result.labelNames.contains(label) { result.labelNames.append(label) }
                result.tokens.append(QuickAddToken(kind: .label, text: rest[0]))
                index += 1
            } else if let project = matchProject(rest[0]), result.projectName == nil {
                result.projectName = project
                result.tokens.append(QuickAddToken(kind: .project, text: rest[0]))
                index += 1
            } else {
                titleWords.append(rest[0])
                index += 1
            }
        }

        result.dueDate = combine(day: day, time: time)
        if result.dueDate != nil {
            result.tokens.insert(QuickAddToken(kind: .dueDate, text: dateWords.joined(separator: " ")), at: 0)
        }
        result.title = titleWords.joined(separator: " ")
        return result
    }

    // MARK: Combining day and time

    private func combine(day: Date?, time: DateComponents?) -> Date? {
        switch (day, time) {
        case (nil, nil):
            return nil
        case (let day?, nil):
            return DueDateDefaults.endOfWorkday(on: day, calendar: calendar)
        case (let day?, let time?):
            return at(time, on: day)
        case (nil, let time?):
            // A time alone means the next time it is that late.
            guard let today = at(time, on: now) else { return nil }
            if today > now { return today }
            return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)).flatMap { at(time, on: $0) }
        }
    }

    private func at(_ time: DateComponents, on day: Date) -> Date? {
        calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: calendar.startOfDay(for: day))
    }

    // MARK: Days

    private static let relativeDays: [String: Int] = [
        "heute": 0, "today": 0, "morgen": 1, "tomorrow": 1, "übermorgen": 2, "uebermorgen": 2,
    ]

    /// Weekday numbers of `Calendar` (1 is Sunday).
    private static let weekdays: [String: Int] = [
        "sonntag": 1, "sunday": 1, "montag": 2, "monday": 2, "dienstag": 3, "tuesday": 3,
        "mittwoch": 4, "wednesday": 4, "donnerstag": 5, "thursday": 5, "freitag": 6, "friday": 6,
        "samstag": 7, "sonnabend": 7, "saturday": 7,
    ]

    private static let dayPrefixes: Set<String> = ["am", "on", "bis", "by", "until"]
    private static let nextWords: Set<String> = ["nächste", "nächsten", "nächster", "naechste", "naechsten", "next"]
    private static let weekWords: Set<String> = ["woche", "week"]

    private static let units: [String: Calendar.Component] = [
        "tag": .day, "tage": .day, "tagen": .day, "day": .day, "days": .day,
        "woche": .weekOfYear, "wochen": .weekOfYear, "week": .weekOfYear, "weeks": .weekOfYear,
        "monat": .month, "monate": .month, "monaten": .month, "month": .month, "months": .month,
    ]

    /// A day at the start of `words`: how many words it took and the day.
    private func matchDay(_ words: [String]) -> (Int, Date)? {
        let first = Self.normalized(words[0])
        // "am Montag", "on 24.12."
        if Self.dayPrefixes.contains(first), words.count > 1, let (count, day) = matchDay(Array(words.dropFirst())) {
            return (count + 1, day)
        }
        let today = calendar.startOfDay(for: now)
        if let offset = Self.relativeDays[first] {
            return calendar.date(byAdding: .day, value: offset, to: today).map { (1, $0) }
        }
        if let weekday = Self.weekdays[first] {
            return nextDay(weekday: weekday).map { (1, $0) }
        }
        if Self.nextWords.contains(first), words.count > 1 {
            let second = Self.normalized(words[1])
            if Self.weekWords.contains(second) {
                return nextDay(weekday: calendar.firstWeekday, skippingThisWeek: true).map { (2, $0) }
            }
            if let weekday = Self.weekdays[second] {
                return nextDay(weekday: weekday).map { (2, $0) }
            }
        }
        if first == "in", words.count > 2, let amount = Int(words[1]), amount > 0, amount <= 999,
           let unit = Self.units[Self.normalized(words[2])] {
            return calendar.date(byAdding: unit, value: amount, to: today).map { (3, $0) }
        }
        return date(from: first).map { (1, $0) }
    }

    /// The next `weekday` after today. With `skippingThisWeek`, the first such day of next week.
    private func nextDay(weekday: Int, skippingThisWeek: Bool = false) -> Date? {
        let today = calendar.startOfDay(for: now)
        var start = today
        if skippingThisWeek, let week = calendar.dateInterval(of: .weekOfYear, for: today) {
            start = calendar.date(byAdding: .day, value: -1, to: week.end) ?? today
        }
        return calendar.nextDate(after: start, matching: DateComponents(weekday: weekday), matchingPolicy: .nextTime)
    }

    private func date(from word: String) -> Date? {
        if let match = word.wholeMatch(of: #/(\d{4})-(\d{1,2})-(\d{1,2})/#) {
            return makeDate(year: Int(match.1), month: Int(match.2), day: Int(match.3))
        }
        // The final dot may already be gone ("24.12." is normalized to "24.12").
        if let match = word.wholeMatch(of: #/(\d{1,2})\.(\d{1,2})(?:\.(\d{2}|\d{4})?)?/#) {
            let year = match.3.flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
            if let year {
                return makeDate(year: year, month: Int(match.2), day: Int(match.1))
            }
            // Without a year: this year, or next year once the day has passed.
            let thisYear = calendar.component(.year, from: now)
            guard let date = makeDate(year: thisYear, month: Int(match.2), day: Int(match.1)) else { return nil }
            return date < calendar.startOfDay(for: now) ? makeDate(year: thisYear + 1, month: Int(match.2), day: Int(match.1)) : date
        }
        return nil
    }

    /// A valid calendar date; `nil` for "31.02.".
    private func makeDate(year: Int?, month: Int?, day: Int?) -> Date? {
        guard let year, let month, let day else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day], from: date) == DateComponents(year: year, month: month, day: day) else {
            return nil
        }
        return date
    }

    // MARK: Times

    private static let timePrefixes: Set<String> = ["um", "at", "gegen"]

    private func matchTime(_ words: [String]) -> (Int, DateComponents)? {
        let first = Self.normalized(words[0])
        if Self.timePrefixes.contains(first), words.count > 1 {
            let second = Self.normalized(words[1])
            if let time = Self.time(hour: second, marker: words.count > 2 ? Self.normalized(words[2]) : nil) {
                return (2 + time.extraWords, time.components)
            }
            if let components = Self.clockTime(second, requiresMarker: false) {
                return (2, components)
            }
            return nil
        }
        if let time = Self.time(hour: first, marker: words.count > 1 ? Self.normalized(words[1]) : nil, requiresMarker: true) {
            return (1 + time.extraWords, time.components)
        }
        if let components = Self.clockTime(first, requiresMarker: true) {
            return (1, components)
        }
        return nil
    }

    /// "9 Uhr", "9 am": a number followed by a marker word.
    private static func time(hour word: String, marker: String?, requiresMarker: Bool = false) -> (components: DateComponents, extraWords: Int)? {
        guard let hour = Int(word), (0...23).contains(hour) else { return nil }
        switch marker {
        case "uhr", "h":
            return (DateComponents(hour: hour, minute: 0), 1)
        case "am" where hour <= 12, "pm" where hour <= 12:
            return (DateComponents(hour: twelveHour(hour, isPM: marker == "pm"), minute: 0), 1)
        default:
            return requiresMarker ? nil : (DateComponents(hour: hour, minute: 0), 0)
        }
    }

    /// "9:30", "14h", "9am", "9:30pm" in one word. Without a marker only "h:mm" counts as a time,
    /// so plain numbers in a title ("Call 3 customers") are kept.
    private static func clockTime(_ word: String, requiresMarker: Bool) -> DateComponents? {
        if let match = word.wholeMatch(of: #/(\d{1,2}):(\d{2})(am|pm)?/#),
           let hour = Int(match.1), let minute = Int(match.2), (0...59).contains(minute) {
            if let suffix = match.3 {
                guard (1...12).contains(hour) else { return nil }
                return DateComponents(hour: twelveHour(hour, isPM: suffix == "pm"), minute: minute)
            }
            return (0...23).contains(hour) ? DateComponents(hour: hour, minute: minute) : nil
        }
        if let match = word.wholeMatch(of: #/(\d{1,2})(h|uhr|am|pm)/#), let hour = Int(match.1) {
            switch match.2 {
            case "am", "pm":
                return (1...12).contains(hour) ? DateComponents(hour: twelveHour(hour, isPM: match.2 == "pm"), minute: 0) : nil
            default:
                return (0...23).contains(hour) ? DateComponents(hour: hour, minute: 0) : nil
            }
        }
        if !requiresMarker, let hour = Int(word), (0...23).contains(hour) {
            return DateComponents(hour: hour, minute: 0)
        }
        return nil
    }

    private static func twelveHour(_ hour: Int, isPM: Bool) -> Int {
        (hour % 12) + (isPM ? 12 : 0)
    }

    // MARK: Priority, labels, projects

    private static let priorities: [String: TaskPriority] = [
        "1": .urgent, "2": .high, "3": .medium, "4": .low,
        "dringend": .urgent, "urgent": .urgent, "hoch": .high, "high": .high,
        "mittel": .medium, "medium": .medium, "normal": .medium, "niedrig": .low, "low": .low,
    ]

    private func matchPriority(_ word: String) -> TaskPriority? {
        guard word.hasPrefix("!") else { return nil }
        return Self.priorities[Self.normalized(String(word.dropFirst()))]
    }

    private func matchLabel(_ word: String) -> String? {
        guard word.hasPrefix("#"), word.count > 1 else { return nil }
        let name = Self.trimmingPunctuation(String(word.dropFirst()))
        return labelNames.first { $0.compare(name, options: [.caseInsensitive]) == .orderedSame }
    }

    private func matchProject(_ word: String) -> String? {
        guard word.hasPrefix("@"), word.count > 1 else { return nil }
        let key = Self.projectKey(Self.trimmingPunctuation(String(word.dropFirst())))
        if let exact = projectNames.first(where: { Self.projectKey($0) == key }) {
            return exact
        }
        let candidates = projectNames.filter { Self.projectKey($0).hasPrefix(key) }
        return candidates.count == 1 ? candidates[0] : nil
    }

    private static func projectKey(_ name: String) -> String {
        name.filter { !$0.isWhitespace }.folding(options: [.caseInsensitive], locale: nil)
    }

    /// Lowercased, without punctuation a sentence might put after a word ("morgen," "9 Uhr.").
    private static func normalized(_ word: String) -> String {
        trimmingPunctuation(word).lowercased()
    }

    private static func trimmingPunctuation(_ word: String) -> String {
        word.trimmingCharacters(in: CharacterSet(charactersIn: ",;!?").union(.whitespaces))
            .replacing(#/\.$/#) { _ in "" }
    }
}
