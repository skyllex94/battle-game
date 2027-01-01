import Foundation

/// Diamond economy tuning. One table, no magic numbers in views:
/// free drip stays small, sinks stay meaningful, repeats pay less.
enum Economy {
    /// Repeat clears pay a fraction (anti-farm).
    static let repeatPayout: Double = 0.3

    /// Victory clear reward: base scales with level + star bonus.
    /// L1 ≈ 12+stars … L15 ≈ 68+stars.
    static func clearReward(levelId: Int, stars: Int, isRepeat: Bool) -> Int {
        let base = 8 + 4 * levelId + 2 * stars
        return isRepeat ? Int((Double(base) * repeatPayout).rounded(.down)) : base
    }

    /// Unspent war gold auto-converts on victory (gold resets every run,
    /// so this is the only way leftover money survives the battle).
    static func leftoverReward(gold: Int) -> Int {
        max(0, gold / 150)
    }

    /// Diamond revive cost: one revive per run, pricier deeper in.
    /// L1 = 15 … L4 = 30 … L15 = 85.
    static func reviveDiamondCost(levelId: Int) -> Int {
        10 + 5 * levelId
    }

    /// War-chest rate (phase 2): diamonds buy starting gold. Deliberately
    /// worse than the sell rate (150g → 1💎) so there's no arbitrage loop.
    static let goldPerDiamond: Int = 50

    /// Loadout slot prices (slot 1 is free; slot 2 is bought or granted
    /// free at Level 5; slots 3…6 are serious diamond sinks). Steadily
    /// escalating: each slot costs clearly more than the last, and a full
    /// 6-slot bar runs 10,100 — whale territory, since slots multiply
    /// every gun you own.
    static func slotCost(_ slot: Int) -> Int {
        switch slot {
        case 2: return 100
        case 3: return 700
        case 4: return 1500
        case 5: return 2800
        case 6: return 5000
        default: return 0
        }
    }

    /// Hero upgrade tier prices (per track: HP/SPD/DMG I/II/III). One track
    /// maxes at 370; all three core tracks on one hero total 1110 — about
    /// a third of a full F2P campaign's lifetime diamonds.
    static func heroUpgradeCost(_ tier: Int) -> Int {
        switch tier {
        case 1: return 40
        case 2: return 110
        case 3: return 220
        default: return 0
        }
    }

    /// SHIELD tier prices (I/II/III). Deliberately the priciest upgrade
    /// track (~5-6x a core track, 2100 to max): 100/200/300 rechargeable
    /// energy HP more than doubles most heroes' survivability, so it is
    /// sold as the premium defensive line.
    static func heroShieldCost(_ tier: Int) -> Int {
        switch tier {
        case 1: return 350
        case 2: return 650
        case 3: return 1100
        default: return 0
        }
    }

    /// Health-booster tier prices (75/150/300 HP packs, one use per run).
    /// Mid-priced consumable power: meaningful every attempt, but it never
    /// stacks like permanent tracks, so it stays below shield/droid.
    static func heroBoosterCost(_ tier: Int) -> Int {
        switch tier {
        case 1: return 80
        case 2: return 200
        case 3: return 450
        default: return 0
        }
    }

    /// Battle-droid tier prices (scout/gunship/elite). The premium add-on:
    /// a permanent extra gun that never misses its paycheck, so tier III
    /// sits above every gun but Oblivion. Maxing the droid on one hero
    /// costs 2400 — a whale signature, and it repeats per hero.
    static func heroDroidCost(_ tier: Int) -> Int {
        switch tier {
        case 1: return 300
        case 2: return 700
        case 3: return 1400
        default: return 0
        }
    }
}
