import Foundation

/// Local reminder scheduling only: no identifiers, event history, analytics or network requests.
/// StoreKit decides whether an eligible request actually displays a prompt.
@MainActor
struct ReviewPromptPolicy {
    private let defaults: UserDefaults
    private let calendar: Calendar
    private static let day: TimeInterval = 24 * 60 * 60

    private enum Key {
        static let firstUse = "reviewPrompt.firstUse"
        static let lastUseDay = "reviewPrompt.lastUseDay"
        static let useDays = "reviewPrompt.useDays"
        static let lastRequest = "reviewPrompt.lastRequest"
        static let lastVersion = "reviewPrompt.lastVersion"
    }

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    /// Called only while connected to a real TV. Reconnects and repeated launches on one day count once.
    func recordUse(now: Date = .now) {
        guard defaults.integer(forKey: Key.useDays) < 3 else { return }
        if defaults.object(forKey: Key.firstUse) == nil { defaults.set(now, forKey: Key.firstUse) }
        let today = calendar.startOfDay(for: now)
        if let previous = defaults.object(forKey: Key.lastUseDay) as? Date, today <= previous { return }
        defaults.set(today, forKey: Key.lastUseDay)
        // Once eligible, there is no reason to keep accumulating usage counts.
        defaults.set(min(3, defaults.integer(forKey: Key.useDays) + 1), forKey: Key.useDays)
    }

    func isEligible(version: String, now: Date = .now) -> Bool {
        guard !version.isEmpty,
              defaults.integer(forKey: Key.useDays) >= 3,
              let firstUse = defaults.object(forKey: Key.firstUse) as? Date,
              now.timeIntervalSince(firstUse) >= 7 * Self.day,
              defaults.string(forKey: Key.lastVersion) != version else { return false }
        if let last = defaults.object(forKey: Key.lastRequest) as? Date,
           now.timeIntervalSince(last) < 90 * Self.day { return false }
        return true
    }

    /// Record the attempt even if StoreKit suppresses the UI; never retry repeatedly in the same version.
    func recordRequest(version: String, now: Date = .now) {
        defaults.set(version, forKey: Key.lastVersion)
        defaults.set(now, forKey: Key.lastRequest)
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
