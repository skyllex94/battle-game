import Combine
import Foundation

/// Daily deal: one pack per day grants bonus diamonds automatically.
/// Deterministic rotation (no server needed), device-local day tracking.
///
/// - Deal rotates over 3 mid packs so it stays fresh.
/// - Bonus is granted on top of the base pack in `StoreService`.
/// - Popup shows max once per calendar day (local time).
struct DailyDeal: Equatable {
    /// StoreKit product ID of today's featured pack.
    let productID: String
    /// Bonus percent applied on top of the base grant (e.g. 50 = +50%).
    let bonusPercent: Int
    /// Base diamonds of the featured pack.
    var baseDiamonds: Int { StoreService.diamonds(for: productID) }
    /// Bonus diamonds for the featured pack.
    var bonusDiamonds: Int { baseDiamonds * bonusPercent / 100 }
    /// Total the buyer receives today.
    var totalDiamonds: Int { baseDiamonds + bonusDiamonds }
}

@MainActor
final class DailyDealStore: ObservableObject {
    static let shared = DailyDealStore()

    /// Rotation: (pack, bonus). Mid packs only — starter stays the anchor,
    /// whales already have the best per-dollar rate without a deal.
    /// Bonuses cap at 30% so the deal never dwarfs the pack ladder.
    private static let rotation: [(productID: String, bonus: Int)] = [
        ("emra.1200.diamonds", 30),
        ("emra.3200.diamonds", 25),
        ("emra.6500.diamonds", 20),
    ]

    private static let popupKey = "dailydeal.lastPopupDay"
    private static let launchCountKey = "dailydeal.appLaunchCount"
    private static let refDay: Int = {
        var cal = Calendar.current
        cal.timeZone = .current
        let ref = cal.date(from: DateComponents(year: 2026, month: 1, day: 1)) ?? Date()
        return cal.ordinality(of: .day, in: .era, for: ref) ?? 0
    }()

    @Published private(set) var today: DailyDeal
    private var recordedLaunchThisSession = false

    private init() {
        today = Self.deal(for: Date())
    }

    /// Deal for a given date. Public so StoreService + previews agree.
    static func deal(for date: Date) -> DailyDeal {
        let cal = Calendar.current
        let day = cal.ordinality(of: .day, in: .era, for: date) ?? 0
        let idx = abs(day - refDay) % rotation.count
        let entry = rotation[idx]
        return DailyDeal(productID: entry.productID, bonusPercent: entry.bonus)
    }

    /// Refresh after midnight (called from views on appear / timers).
    func refresh() {
        let fresh = Self.deal(for: Date())
        if fresh != today { today = fresh }
    }

    /// Counts one app launch, even if the main menu reappears during the
    /// same session. The first launch is reserved for onboarding.
    func recordAppLaunch() {
        guard !recordedLaunchThisSession else { return }
        recordedLaunchThisSession = true
        let count = UserDefaults.standard.integer(forKey: Self.launchCountKey)
        UserDefaults.standard.set(count + 1, forKey: Self.launchCountKey)
    }

    // MARK: - Popup (once per calendar day)

    private static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.string(from: date)
    }

    var shouldShowPopup: Bool {
        guard UserDefaults.standard.integer(forKey: Self.launchCountKey) >= 2 else { return false }
        return UserDefaults.standard.string(forKey: Self.popupKey) != Self.dayString(Date())
    }

    func markPopupSeen() {
        UserDefaults.standard.set(Self.dayString(Date()), forKey: Self.popupKey)
    }

    // MARK: - Countdown

    /// Seconds until local midnight (deal expiry).
    static func secondsUntilMidnight(now: Date = Date()) -> Int {
        let cal = Calendar.current
        guard let midnight = cal.nextDate(after: now,
                                           matching: DateComponents(hour: 0, minute: 0, second: 0),
                                           matchingPolicy: .nextTime) else { return 0 }
        return max(0, Int(midnight.timeIntervalSince(now)))
    }

    static func countdownString(seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
}
