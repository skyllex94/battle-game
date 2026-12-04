import Combine
import Foundation
import StoreKit

/// Central StoreKit 2 store: diamond consumables only.
/// Best-practice shape:
/// - single shared instance started once from the App entry
/// - one `Transaction.updates` listener for unfinished / interrupted buys
/// - every transaction verified with JWS check before granting
/// - `finish()` always called after handling (verified or not)
/// - UI never hardcodes prices — displayPrice comes from StoreKit
@MainActor
final class StoreService: ObservableObject {
    static let shared = StoreService()

    /// Must match Product.storekit + App Store Connect exactly.
    static let productIDs = [
        "emra.500.diamonds",
        "emra.1200.diamonds",
        "emra.3200.diamonds",
        "emra.6500.diamonds",
        "emra.15000.diamonds",
    ]

    /// Diamond grant per product. Consumables carry no quantity in the
    /// transaction itself, so this local table is the source of truth.
    static func diamonds(for productID: String) -> Int {
        switch productID {
        case "emra.500.diamonds": return 500
        case "emra.1200.diamonds": return 1_200
        case "emra.3200.diamonds": return 3_200
        case "emra.6500.diamonds": return 6_500
        case "emra.15000.diamonds": return 15_000
        default: return 0
        }
    }

    /// Bonus vs the $0.99 baseline (500 diamonds). Used for badges.
    /// 500 is the anchor; anything above its per-dollar rate shows +%.
    static func bonusPercent(for productID: String, priceUSD: Decimal?) -> Int? {
        let amount = diamonds(for: productID)
        guard amount > 500, let price = priceUSD, price > 0 else { return nil }
        let baseRate = Decimal(500) / Decimal(string: "0.99")!
        let rate = Decimal(amount) / price
        let bonus = (rate / baseRate - 1) * 100
        let rounded = NSDecimalNumber(decimal: bonus).intValue
        return rounded > 0 ? rounded : nil
    }

    @Published private(set) var products: [Product] = []
    @Published private(set) var isLoading = false
    @Published private(set) var purchasingProductID: String?
    @Published var lastError: String?
    /// Set briefly after a grant so the shop can flash confirmation.
    /// `bonus` is the daily-deal extra (0 when the pack isn't the deal).
    @Published private(set) var lastGrant: (productID: String, amount: Int, bonus: Int)?

    private var updateListener: Task<Void, Never>?
    private var started = false

    private init() {}

    /// Call once from the App entry (.task). Starts the listener, drains
    /// any unfinished transactions, then loads products.
    func start() {
        guard !started else { return }
        started = true
        updateListener = listenForTransactions()
        Task { await fetchProducts() }
    }

    func stop() {
        updateListener?.cancel()
        updateListener = nil
    }

    // MARK: - Catalogue

    func fetchProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await Product.products(for: Self.productIDs)
            // Keep canonical ladder order regardless of StoreKit order.
            let order = Self.productIDs
            products = fetched.sorted {
                (order.firstIndex(of: $0.id) ?? Int.max) <
                (order.firstIndex(of: $1.id) ?? Int.max)
            }
        } catch {
            lastError = "Couldn't load prices. Check connection and retry."
        }
    }

    // MARK: - Purchase

    /// Full purchase flow for one product. Handles cancel / pending /
    /// unverified without granting. Grants + finishes only verified buys.
    func purchase(_ product: Product) async {
        guard purchasingProductID == nil else { return }
        purchasingProductID = product.id
        lastError = nil
        defer { purchasingProductID = nil }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                await handle(verification)
            case .userCancelled:
                break // silent — no error banner for a deliberate cancel
            case .pending:
                lastError = "Purchase pending approval (Ask to Buy). Diamonds arrive once approved."
            @unknown default:
                lastError = "Purchase couldn't complete. Try again."
            }
        } catch {
            lastError = "Purchase failed. Try again."
        }
    }

    // MARK: - Transactions

    /// Background listener: picks up interrupted buys (app killed mid-buy,
    /// Ask-to-Buy approved later, unfinished transactions on next launch).
    private func listenForTransactions() -> Task<Void, Never> {
        Task.detached(priority: .background) { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
    }

    /// Verify → grant → finish. Never grants unverified transactions.
    private func handle(_ verification: VerificationResult<Transaction>) async {
        switch verification {
        case .unverified:
            // Fraud / tamper check failed: do NOT grant, but finish so a
            // bad transaction can't clog the queue forever.
            if case .unverified(let transaction, _) = verification {
                await transaction.finish()
            }
            lastError = "Purchase couldn't be verified. Contact support if charged."
                Haptics.purchaseFailed()
        case .verified(let transaction):
            let granted = Self.diamonds(for: transaction.productID)
            if granted > 0 {
                // Daily deal: buying today's featured pack adds the bonus
                // automatically — one grant, one wallet credit.
                let deal = DailyDealStore.deal(for: Date())
                let bonus = transaction.productID == deal.productID
                    ? granted * deal.bonusPercent / 100 : 0
                WalletStore.shared.earn(granted + bonus)
                lastGrant = (transaction.productID, granted + bonus, bonus)
                SoundEngine.shared.pickup()
                Haptics.purchaseSuccess()
            } else {
                lastError = "Unknown product: \(transaction.productID). Contact support."
                Haptics.purchaseFailed()
            }
            await transaction.finish()
        }
    }

    func clearGrant() {
        lastGrant = nil
    }
}
