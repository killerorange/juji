import Foundation

/// 每日统计流水（规格 §4）：只记普通笔记，私密不计；
/// 删笔记不回扣历史；M3 之前的过去没有流水，不编造、不补记。
struct DailyStat: Codable, Equatable {
    /// 自然日标识 yyyy-MM-dd（本地时区）
    var day: String
    /// 当天活跃字数：新建+编辑带来的正文非空白字符增量（删字不回扣）
    var wordDelta: Int = 0
    /// 当天新建并写出内容的笔记数
    var createdCount: Int = 0
    /// 当天编辑过的笔记 ID（去重计数用）
    var editedNoteIDs: [UUID] = []
    /// 当天待办完成净变化（勾选 +1、取消勾选 -1）
    var todoDelta: Int = 0

    var hasActivity: Bool {
        wordDelta > 0 || createdCount > 0 || !editedNoteIDs.isEmpty || todoDelta != 0
    }
}

/// stats.json 整体结构。
struct StatsFile: Codable {
    var days: [DailyStat] = []
    /// 已计入「新建」的笔记 ID，防止清空重写重复计数
    var countedCreationIDs: [UUID] = []
}

enum StatsRange: String, CaseIterable {
    case day, week, month, year, all
    var label: String {
        switch self {
        case .day: return "日"
        case .week: return "周"
        case .month: return "月"
        case .year: return "年"
        case .all: return "全部"
        }
    }
}

/// 柱状图一根柱子。
struct StatBar: Identifiable {
    let id: Int
    let label: String
    let detailLabel: String
    let words: Int
}

enum StatsMath {
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(fromDayKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// 某范围在 offset 期（0=本期，-1=上一期）的区间；全部返回 nil 区间语义用极大区间。
    static func interval(range: StatsRange, offset: Int, now: Date = Date(),
                         calendar: Calendar = .current) -> DateInterval {
        switch range {
        case .all:
            return DateInterval(start: .distantPast, end: .distantFuture)
        case .day, .week, .month, .year:
            let component: Calendar.Component = range == .day ? .day
                : range == .week ? .weekOfYear
                : range == .month ? .month : .year
            let reference = calendar.date(byAdding: component, value: offset, to: now) ?? now
            return calendar.dateInterval(of: component, for: reference)
                ?? DateInterval(start: reference, duration: 86400)
        }
    }

    static func periodLabel(range: StatsRange, interval: DateInterval) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        switch range {
        case .day: f.dateFormat = "M月d日"
        case .week: f.dateFormat = "M月d日起一周"
        case .month: f.dateFormat = "yyyy年M月"
        case .year: f.dateFormat = "yyyy年"
        case .all: return "全部"
        }
        return f.string(from: interval.start)
    }

    /// 分桶：日=当天一根、周/月按天、年按月、全部按年。
    /// 标签口径（用户定版）：周标周几、月柱不标日期、年标月份。
    static func bars(range: StatsRange, interval: DateInterval,
                     days: [DailyStat], calendar: Calendar = .current) -> [StatBar] {
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        func words(on date: Date) -> Int { byDay[dayKey(for: date, calendar: calendar)]?.wordDelta ?? 0 }

        switch range {
        case .day:
            let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日"
            return [StatBar(id: 0, label: "今日", detailLabel: f.string(from: interval.start),
                            words: words(on: interval.start))]
        case .week, .month:
            var result: [StatBar] = []
            var cursor = calendar.startOfDay(for: interval.start)
            let weekday = DateFormatter(); weekday.locale = Locale(identifier: "zh_CN"); weekday.dateFormat = "E"
            let full = DateFormatter(); full.locale = Locale(identifier: "zh_CN"); full.dateFormat = "M月d日"
            var index = 0
            while cursor < interval.end {
                result.append(StatBar(
                    id: index,
                    label: range == .week ? weekday.string(from: cursor) : "",
                    detailLabel: full.string(from: cursor),
                    words: words(on: cursor)))
                guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
                index += 1
            }
            return result
        case .year:
            var sums: [Int: Int] = [:]
            for stat in days {
                guard let date = date(fromDayKey: stat.day, calendar: calendar),
                      interval.contains(date) else { continue }
                sums[calendar.component(.month, from: date), default: 0] += stat.wordDelta
            }
            return (1...12).map {
                StatBar(id: $0, label: "\($0)月", detailLabel: "\($0)月", words: sums[$0] ?? 0)
            }
        case .all:
            var sums: [Int: Int] = [:]
            for stat in days {
                guard let date = date(fromDayKey: stat.day, calendar: calendar) else { continue }
                sums[calendar.component(.year, from: date), default: 0] += stat.wordDelta
            }
            if sums.isEmpty {
                let year = calendar.component(.year, from: Date())
                return [StatBar(id: year, label: "\(year)", detailLabel: "\(year)年", words: 0)]
            }
            return sums.keys.sorted().map {
                StatBar(id: $0, label: "\($0)", detailLabel: "\($0)年", words: sums[$0] ?? 0)
            }
        }
    }

    static func totalWords(days: [DailyStat], interval: DateInterval,
                           calendar: Calendar = .current) -> Int {
        days.reduce(0) { sum, stat in
            guard let date = date(fromDayKey: stat.day, calendar: calendar),
                  interval.contains(date) else { return sum }
            return sum + stat.wordDelta
        }
    }
}
