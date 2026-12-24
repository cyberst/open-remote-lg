import Foundation
import Observation
import StoreKit

@MainActor @Observable
final class SupportManager {
    static let shared = SupportManager()
    private(set) var history = SupportHistory()
    private(set) var products: [SupportProduct: Product] = [:]
    private(set) var loading = false
    private(set) var busy = false
    var message: String?
    var letter: SupportProduct?
    var skipNextReview = false
    @ObservationIgnored private var revision = 0

    /// Start once for the lifetime of the app, including approvals received outside Settings.
    private init() {
        Task {
            for await result in Transaction.updates {
                await accept(result)
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        revision += 1
        let request = revision
        var snapshot = SupportHistory()
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil, transaction.productType == .nonConsumable,
                  let tier = SupportProduct(rawValue: transaction.productID) else { continue }
            snapshot.record(tier, on: transaction.originalPurchaseDate)
        }
        guard request == revision, !Task.isCancelled else { return }
        history = snapshot
    }

    func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let catalog = try await Product.products(for: SupportProduct.allCases.map(\.id))
            var available: [SupportProduct: Product] = [:]
            for product in catalog where product.type == .nonConsumable {
                if let tier = SupportProduct(rawValue: product.id) { available[tier] = product }
            }
            products = available
        } catch {
            // Keep any previously loaded prices. Missing products have an inline retry action.
        }
    }

    func purchase(_ tier: SupportProduct) async {
        guard !busy, history.dates[tier] == nil,
              let product = products[tier] else { return }
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                await accept(result)
                if case .verified = result { Haptics.success() }
            case .pending:
                // StoreKit reports approvals through Transaction.updates, but never reports declines.
                if history.dates[tier] == nil {
                    message = "Request sent. If approved, your purchase will appear automatically."
                }
            case .userCancelled: break
            @unknown default: message = "Please try again later."
            }
        } catch StoreKitError.userCancelled {
        } catch {
            message = "Couldn’t complete the purchase. Please try again later."
        }
    }

    private func accept(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else {
            message = "The purchase couldn’t be verified. Try Restore Purchases."
            return
        }
        guard let tier = SupportProduct(rawValue: transaction.productID),
              transaction.productType == .nonConsumable else { return }
        if transaction.revocationDate == nil {
            revision += 1
            history.record(tier, on: transaction.originalPurchaseDate)
            skipNextReview = true
            letter = tier
        }
        await transaction.finish()
        await refresh()
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = history.since == nil ? "No support purchases found for this Apple Account." : "Supporter status restored. Thank you!"
        } catch StoreKitError.userCancelled {
        } catch {
            message = "Couldn’t restore purchases. Check your connection and try again."
        }
    }
}
