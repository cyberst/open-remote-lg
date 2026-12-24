import Foundation

enum SupportProduct: String, CaseIterable, Identifiable {
    case espresso = "support.espresso"
    case cappuccino = "support.cappuccino"
    case cake = "support.coffeeandcake"
    case breakfast = "support.breakfast"

    var id: String { rawValue }
    var name: String {
        switch self {
        case .espresso: "Espresso"
        case .cappuccino: "Cappuccino"
        case .cake: "Coffee & Cake"
        case .breakfast: "Breakfast on Me"
        }
    }

    var symbol: String {
        switch self {
        case .espresso: "☕️"
        case .cappuccino: "☕️"
        case .cake: "🍰"
        case .breakfast: "🥐"
        }
    }

    var thanks: String {
        switch self {
        case .espresso: "Thanks for the espresso!"
        case .cappuccino: "Thanks for the cappuccino!"
        case .cake: "You brought cake, too!"
        case .breakfast: "Thanks for treating me to breakfast!"
        }
    }
}

/// A snapshot of verified, current non-consumables. Repeat tips must never replace these dates.
struct SupportHistory: Equatable {
    private(set) var dates: [SupportProduct: Date] = [:]
    var since: Date? { dates.values.min() }

    mutating func record(_ tier: SupportProduct, on date: Date) {
        dates[tier] = min(dates[tier] ?? date, date)
    }
}
