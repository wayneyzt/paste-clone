import Foundation

enum DateFilter: String, CaseIterable, Identifiable {
    case all
    case today
    case week
    case month
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "任意时间"
        case .today: "今天"
        case .week: "最近 7 天"
        case .month: "最近 30 天"
        case .custom: "自定义"
        }
    }

    func startDate(now: Date = Date()) -> Date? {
        switch self {
        case .all:
            return nil
        case .today:
            return Calendar.current.startOfDay(for: now)
        case .week:
            return Calendar.current.date(byAdding: .day, value: -7, to: now)
        case .month:
            return Calendar.current.date(byAdding: .day, value: -30, to: now)
        case .custom:
            return nil
        }
    }
}
