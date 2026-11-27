import Foundation
import CoreFoundation

struct Visit: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var day: String
    var start: Int
    var end: Int?

    enum CodingKeys: String, CodingKey { case id, day, start, end }
    init(id: String = UUID().uuidString, day: String, start: Int, end: Int?) {
        self.id = id; self.day = day; self.start = start; self.end = end
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        day = try c.decode(String.self, forKey: .day)
        start = try c.decode(Int.self, forKey: .start)
        guard c.contains(.end) else { throw WorktimeError.invalid("备份缺少出闸时间字段") }
        end = try c.decodeIfPresent(Int.self, forKey: .end)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(day, forKey: .day)
        try c.encode(start, forKey: .start)
        if let end { try c.encode(end, forKey: .end) }
        else { try c.encodeNil(forKey: .end) }
    }
}

struct Rules: Codable, Hashable {
    var anchor: Int = 26
    var weekends: Bool = true
}

struct Archive: Codable {
    var version: Int = 1
    var visits: [Visit] = []
    var rules: Rules = Rules()
    var excluded: [String] = []

    enum CodingKeys: String, CodingKey { case version, anchor, weekends, excluded, visits }
    init(version: Int = 1, visits: [Visit] = [], rules: Rules = Rules(), excluded: [String] = []) {
        self.version = version; self.visits = visits; self.rules = rules; self.excluded = excluded
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        rules = Rules(anchor: try c.decode(Int.self, forKey: .anchor), weekends: try c.decode(Bool.self, forKey: .weekends))
        excluded = try c.decode([String].self, forKey: .excluded)
        visits = try c.decode([Visit].self, forKey: .visits)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(rules.anchor, forKey: .anchor)
        try c.encode(rules.weekends, forKey: .weekends)
        try c.encode(Array(Set(excluded)).sorted(), forKey: .excluded)
        try c.encode(visits.sorted { ($0.day, $0.start, $0.id) < ($1.day, $1.start, $1.id) }, forKey: .visits)
    }
}

struct WorkPeriod { let start: String; let end: String }
struct PeriodSummary {
    let totalSeconds: Int
    let averageSeconds: Int?
    let countedDays: [String]
    let anomalyDays: [String]
}

enum WorktimeError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}

enum Worktime {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "en_US_POSIX")
        c.timeZone = .autoupdatingCurrent
        return c
    }
    static func dayString(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func date(_ day: String) -> Date? {
        guard day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, p[0] >= 1, p[0] <= 9999, p[1] >= 1, p[1] <= 12, p[2] >= 1, p[2] <= 31,
              let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)), dayString(d) == day else { return nil }
        return calendar.startOfDay(for: d)
    }
    static func seconds(_ date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return c.hour! * 3600 + c.minute! * 60 + c.second!
    }
    static func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }
    static func parseClock(_ text: String) -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: #"^\d{2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil else { return nil }
        let p = value.split(separator: ":").compactMap { Int($0) }
        guard (2...3).contains(p.count), (0...23).contains(p[0]), (0...59).contains(p[1]), p.count == 2 || (0...59).contains(p[2]) else { return nil }
        return p[0] * 3600 + p[1] * 60 + (p.count == 3 ? p[2] : 0)
    }
    static func duration(_ seconds: Int) -> String {
        clock(max(0, seconds))
    }
    static func validate(_ archive: Archive) throws {
        guard archive.version == 1 else { throw WorktimeError.invalid("不支持此备份版本") }
        guard (1...31).contains(archive.rules.anchor) else { throw WorktimeError.invalid("每月起算日应为 1–31") }
        guard archive.excluded.allSatisfy({ date($0) != nil }) else { throw WorktimeError.invalid("排除日期无效") }
        var ids = Set<String>()
        for v in archive.visits {
            guard !v.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ids.insert(v.id).inserted else { throw WorktimeError.invalid("记录编号重复") }
            guard date(v.day) != nil else { throw WorktimeError.invalid("日期无效") }
            guard (0...86399).contains(v.start) else { throw WorktimeError.invalid("进闸时间无效") }
            if let end = v.end, !(end > v.start && end <= 86399) { throw WorktimeError.invalid("出闸必须晚于进闸，并且在同一天") }
        }
        for visits in Dictionary(grouping: archive.visits, by: \.day).values {
            let sorted = visits.sorted { $0.start < $1.start }
            for i in sorted.indices.dropFirst() {
                if sorted[i].start < (sorted[i - 1].end ?? 86400) {
                    throw WorktimeError.invalid("同一天的时段不能重叠，请检查未出闸记录")
                }
            }
        }
    }
    static func encode(_ archive: Archive) throws -> Data {
        try validate(archive)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(archive)
    }
    static func decode(_ data: Data) throws -> Archive {
        let object = try JSONSerialization.jsonObject(with: data)
        func integer(_ value: Any?) -> Bool {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
            return !["f", "d"].contains(String(cString: number.objCType))
        }
        guard let object = object as? [String: Any], integer(object["version"]), integer(object["anchor"]),
              let visits = object["visits"] as? [[String: Any]],
              visits.allSatisfy({ integer($0["start"]) && ($0["end"] is NSNull || integer($0["end"])) }) else {
            throw WorktimeError.invalid("备份格式或记录无效")
        }
        let archive = try JSONDecoder().decode(Archive.self, from: data)
        try validate(archive)
        return archive
    }
    static func period(containing date: Date, anchor: Int, offset: Int = 0) -> WorkPeriod {
        let cal = calendar, a = min(31, max(1, anchor))
        let components = cal.dateComponents([.year, .month], from: date)
        var month = cal.date(from: components)!
        func boundary(_ m: Date) -> Date {
            cal.date(byAdding: .day, value: min(a, cal.range(of: .day, in: .month, for: m)!.count) - 1, to: m)!
        }
        if cal.startOfDay(for: date) < boundary(month) { month = cal.date(byAdding: .month, value: -1, to: month)! }
        month = cal.date(byAdding: .month, value: offset, to: month)!
        let next = cal.date(byAdding: .month, value: 1, to: month)!
        return WorkPeriod(start: dayString(boundary(month)), end: dayString(cal.date(byAdding: .day, value: -1, to: boundary(next))!))
    }
    static func completedSeconds(_ visits: [Visit]) -> Int {
        visits.reduce(0) { sum, v in sum + max(0, (v.end ?? v.start) - v.start) }
    }
    static func totalSeconds(_ visits: [Visit], on day: String, now: Date, includeRunning: Bool) -> Int {
        visits.filter { $0.day == day }.reduce(0) { sum, v in
            if let end = v.end { return sum + max(0, end - v.start) }
            return sum + (includeRunning && day == dayString(now) ? max(0, seconds(now) - v.start) : 0)
        }
    }
    static func summary(visits: [Visit], rules: Rules, excluded: Set<String>, from: String, through: String, today: String) -> PeriodSummary {
        let groups = Dictionary(grouping: visits.filter { $0.day >= from && $0.day <= through }, by: \.day)
        var total = 0, counted: [String] = [], anomalies: [String] = []
        for day in groups.keys.sorted() {
            guard let items = groups[day] else { continue }
            if items.contains(where: { $0.end == nil }) { anomalies.append(day); continue }
            guard !excluded.contains(day), let d = date(day), rules.weekends || !calendar.isDateInWeekend(d) else { continue }
            total += completedSeconds(items); counted.append(day)
        }
        return PeriodSummary(totalSeconds: total, averageSeconds: counted.isEmpty ? nil : total / counted.count, countedDays: counted, anomalyDays: anomalies)
    }
}
