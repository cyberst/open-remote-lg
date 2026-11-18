import Foundation
import Testing
@testable import OpenRemote

@MainActor
struct ReviewPromptPolicyTests {
    private let start = Date(timeIntervalSince1970: 1_800_014_400)
    private let day: TimeInterval = 24 * 60 * 60

    private func withPolicy(_ body: (ReviewPromptPolicy, UserDefaults, Calendar) -> Void) {
        let suite = "ReviewPromptPolicyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        body(ReviewPromptPolicy(defaults: defaults, calendar: calendar), defaults, calendar)
    }

    private func recordThreeDays(_ policy: ReviewPromptPolicy) {
        for offset in 0..<3 { policy.recordUse(now: start.addingTimeInterval(Double(offset) * day)) }
    }

    @Test func firstUseAndElapsedTimeAloneDoNotPrompt() {
        withPolicy { policy, _, _ in
            #expect(!policy.isEligible(version: "1.0", now: start))
            policy.recordUse(now: start)
            #expect(!policy.isEligible(version: "1.0", now: start.addingTimeInterval(30 * day)))
        }
    }

    @Test func repeatedConnectionsOnOneDayDoNotCountAsMultipleDays() {
        withPolicy { policy, _, _ in
            for hour in 0..<6 { policy.recordUse(now: start.addingTimeInterval(Double(hour) * 60 * 60)) }
            policy.recordUse(now: start.addingTimeInterval(7 * day))
            #expect(!policy.isEligible(version: "1.0", now: start.addingTimeInterval(7 * day)))
        }
    }

    @Test func requiresThreeDaysOfUseAndOneWeek() {
        withPolicy { policy, _, _ in
            recordThreeDays(policy)
            #expect(!policy.isEligible(version: "1.0", now: start.addingTimeInterval(7 * day - 1)))
            #expect(policy.isEligible(version: "1.0", now: start.addingTimeInterval(7 * day)))
        }
    }

    @Test func eligibilitySurvivesAppRelaunch() {
        withPolicy { policy, defaults, calendar in
            recordThreeDays(policy)
            let relaunched = ReviewPromptPolicy(defaults: defaults, calendar: calendar)
            #expect(relaunched.isEligible(version: "1.0", now: start.addingTimeInterval(7 * day)))
        }
    }

    @Test func requestIsNotRepeatedForSameVersionEvenAfterCooldown() {
        withPolicy { policy, _, _ in
            recordThreeDays(policy)
            policy.recordRequest(version: "1.0", now: start.addingTimeInterval(7 * day))
            #expect(!policy.isEligible(version: "1.0", now: start.addingTimeInterval(200 * day)))
        }
    }

    @Test func newVersionMustStillWaitNinetyDays() {
        withPolicy { policy, _, _ in
            recordThreeDays(policy)
            let requested = start.addingTimeInterval(7 * day)
            policy.recordRequest(version: "1.0", now: requested)
            #expect(!policy.isEligible(version: "1.1", now: requested.addingTimeInterval(90 * day - 1)))
            #expect(policy.isEligible(version: "1.1", now: requested.addingTimeInterval(90 * day)))
        }
    }

    @Test func stopsRecordingUsageAfterThreeDays() {
        withPolicy { policy, defaults, _ in
            recordThreeDays(policy)
            let before = defaults.dictionaryRepresentation()
            policy.recordUse(now: start.addingTimeInterval(100 * day))
            #expect(NSDictionary(dictionary: defaults.dictionaryRepresentation()).isEqual(to: before))
        }
    }

    @Test func missingVersionOrBackwardClockDoesNotPrompt() {
        withPolicy { policy, _, _ in
            recordThreeDays(policy)
            #expect(!policy.isEligible(version: "", now: start.addingTimeInterval(7 * day)))
            #expect(!policy.isEligible(version: "1.0", now: start.addingTimeInterval(-day)))
        }
    }
}
