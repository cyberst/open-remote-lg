import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import OpenRemote

@MainActor
struct SupportTests {
    @Test func earliestDateIsIndependentOfDeliveryOrder() {
        var history = SupportHistory()
        #expect(history.since == nil)
        let first = Date(timeIntervalSince1970: 100)
        history.record(.cake, on: first.addingTimeInterval(100))
        history.record(.espresso, on: first)
        history.record(.espresso, on: first.addingTimeInterval(200))
        #expect(history.since == first)
        #expect(history.dates.count == 2)
    }

    @Test func localPurchasesAndRefunds() async throws {
        let session = try SKTestSession(configurationFileNamed: "Products")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let store = SupportManager.shared
        for _ in 0..<4 {
            await store.load()
            if store.products.count == SupportProduct.allCases.count { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        #expect(store.products.count == 4)
        for tier in SupportProduct.allCases {
            let item = try #require(store.products[tier])
            #expect(item.type == .nonConsumable)
            #expect(item.displayName == tier.name)
        }
        await store.purchase(.espresso)
        let first = try #require(store.history.since)
        let count = session.allTransactions().count
        await store.purchase(.espresso)
        #expect(session.allTransactions().count == count)
        await store.purchase(.cake)
        await store.refresh()
        #expect(store.history.since == first)
        #expect(store.history.dates.count == 2)
        for transaction in session.allTransactions() {
            try session.refundTransaction(identifier: transaction.identifier)
        }
        await store.refresh()
        #expect(store.history.since == nil)

        session.askToBuyEnabled = true
        await store.purchase(.breakfast)
        #expect(store.history.since == nil)
        #expect(!store.busy)
        let request = try #require(session.allTransactions().first { $0.productIdentifier == SupportProduct.breakfast.id })
        try session.declineAskToBuyTransaction(identifier: request.identifier)
        store.message = nil

        // StoreKit sends no decline callback. The same tier must allow another request.
        session.askToBuyEnabled = false
        try await Task.sleep(for: .seconds(1))
        await store.purchase(.breakfast)
        #expect(store.history.dates[.breakfast] != nil)
        #expect(!store.busy)
    }
}
