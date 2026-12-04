import SwiftUI

/// HeroArmory — pro single-screen hero command bay. No scrolling anywhere:
/// the hero showcase stands on the LEFT, upgrades run down the RIGHT.
/// Stage arrows step through the full roster, locked heroes included
/// (locked ones preview with stats + buyout); the small SWITCH button
/// opens the full choosing screen. Unlocked heroes DEPLOY instantly
/// (persists immediately), locked ones preview with their unlock level
/// and deny with a shake.
struct HeroArmoryView: View {
    @Environment(\.dismiss) private var dismiss
    /// Deployed hero (persisted).
    @State private var selectedId: String = HeroRoster.selectedHeroId
    /// Hero under inspection (may be locked — preview only).
    @State private var previewId: String = HeroRoster.selectedHeroId
    @State private var deniedId: String?
    @State private var showRoster = false
    /// Upgrade purchase awaiting confirmation. Lives at the top level
    /// so the modal covers the whole screen.
    @State private var pendingBuy: PendingBuy?
    /// Locked hero awaiting buy confirmation (arrows showcase or roster
    /// card). Nothing is spent until the confirm card's BUY is tapped.
    @State private var pendingHeroBuy: HeroDef?
    /// Live backdrop switch: the animated Canvas only starts ticking once
    /// the push transition is done — a static gradient covers the flight
    /// in so opening never hitches mid-slide.
    @State private var fxReady = false
    /// Level-detail style load: the push carries cheap black, content
    /// builds after it lands, then fades into existence.
    @State private var contentReady = false
    @State private var contentOpacity = 0.0
    @ObservedObject private var wallet = WalletStore.shared

    private var unlockedCount: Int { HeroRoster.unlockedHeroes.count }
    private var previewHero: HeroDef {
        HeroRoster.heroes.first(where: { $0.id == previewId }) ?? HeroRoster.selectedHero
    }
    private var previewUnlocked: Bool { HeroRoster.isUnlocked(previewHero) }
    private var previewIsActive: Bool { previewId == selectedId }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 700
            let tight = geo.size.height < 430
            ZStack {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.03, green: 0.10, blue: 0.11),
                                            Color.black],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                    if fxReady {
                        TimelineView(.animation(minimumInterval: 1 / 10)) { tl in
                            Canvas { ctx, size in
                                HeroBayBackdrop.draw(ctx: &ctx, size: size,
                                                     t: tl.date.timeIntervalSinceReferenceDate)
                            }
                        }
                        .ignoresSafeArea()
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.6), value: fxReady)

                Group {
                    if contentReady {
                VStack(spacing: tight ? 6 : 8) {
                    ArmoryHeader(unlockedCount: unlockedCount,
                                 diamonds: wallet.diamonds) {
                        SoundEngine.shared.uiTap()
                        dismiss()
                    }
                    if wide {
                        // Landscape command split: hero LEFT, upgrades +
                        // add-ons stacked RIGHT.
                        HStack(alignment: .top, spacing: 12) {
                            ShowcaseColumn(hero: previewHero,
                                           isActive: previewIsActive,
                                           locked: !previewUnlocked,
                                           tight: tight,
                                           onPrev: stepPreview(-1),
                                           onNext: stepPreview(1),
                                            onSwitch: {
                                                SoundEngine.shared.uiTap()
                                                withAnimation { showRoster = true }
                                            },
                                            onBuy: { buyHero(previewHero) })
                                .frame(width: 300)
                            VStack(spacing: tight ? 6 : 8) {
                                UpgradeColumn(hero: previewHero,
                                              locked: !previewUnlocked,
                                              tight: tight) { buy in
                                    SoundEngine.shared.uiTap()
                                    pendingBuy = buy
                                }
                                .frame(maxHeight: .infinity)
                                AddonsPanel(hero: previewHero,
                                            locked: !previewUnlocked,
                                            tight: tight) { buy in
                                    SoundEngine.shared.uiTap()
                                    pendingBuy = buy
                                }
                                .frame(maxHeight: .infinity)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        // Narrow: same blocks, stacked compact — still
                        // no scrolling, just tighter staging.
                        ShowcaseColumn(hero: previewHero,
                                       isActive: previewIsActive,
                                       locked: !previewUnlocked,
                                       tight: true,
                                       onPrev: stepPreview(-1),
                                       onNext: stepPreview(1),
                                       onSwitch: {
                                           SoundEngine.shared.uiTap()
                                           withAnimation { showRoster = true }
                                       },
                                       onBuy: { buyHero(previewHero) })
                        UpgradeColumn(hero: previewHero,
                                      locked: !previewUnlocked,
                                      tight: true) { buy in
                            SoundEngine.shared.uiTap()
                            pendingBuy = buy
                        }
                        AddonsPanel(hero: previewHero,
                                    locked: !previewUnlocked,
                                    tight: true) { buy in
                            SoundEngine.shared.uiTap()
                            pendingBuy = buy
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, tight ? 6 : 10)
                .padding(.bottom, tight ? 8 : 12)

                // Choosing screen slides over the bay — full-bleed opaque
                // deck, so the bay never shows through.
                if showRoster {
                    RosterScreen(selectedId: selectedId,
                                 previewId: previewId,
                                 deniedId: deniedId,
                                 onPick: pick,
                                 onBuy: buyHero,
                                 onBack: {
                                     SoundEngine.shared.uiTap()
                                     withAnimation { showRoster = false }
                                 })
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.move(edge: .trailing))
                }

                // Buy confirmation over the WHOLE screen: dims everything
                // and asks for the diamond price before anything is spent.
                if let buy = pendingBuy, let cost = buyCost(buy) {
                    ZStack {
                        Color.black.opacity(0.65)
                            .ignoresSafeArea()
                            .onTapGesture {
                                SoundEngine.shared.uiTap()
                                pendingBuy = nil
                            }
                        BuyConfirmCard(icon: buyIcon(buy),
                                       itemTitle: buyTitle(buy),
                                       effectLine: buyEffect(buy),
                                       itemKind: buyKind(buy),
                                       cost: cost,
                                       onConfirm: {
                                           if buyPerform(buy) {
                                               SoundEngine.shared.pickup()
                                           }
                                           pendingBuy = nil
                                       },
                                       onCancel: {
                                           SoundEngine.shared.uiTap()
                                           pendingBuy = nil
                                       })
                            .frame(maxWidth: 340)
                            .padding(.horizontal, 24)
                    }
                    .transition(.opacity)
                }

                // Hero buyout over the WHOLE screen: full dossier + price.
                // Nothing is spent until BUY is tapped.
                if let hero = pendingHeroBuy {
                    ZStack {
                        Color.black.opacity(0.65)
                            .ignoresSafeArea()
                            .onTapGesture {
                                SoundEngine.shared.uiTap()
                                pendingHeroBuy = nil
                            }
                        HeroBuyConfirmCard(hero: hero,
                                           onConfirm: { confirmHeroBuy(hero) },
                                           onCancel: {
                                               SoundEngine.shared.uiTap()
                                               pendingHeroBuy = nil
                                           })
                            .frame(maxWidth: 340)
                            .padding(.horizontal, 24)
                    }
                    .transition(.opacity)
                }
                    }
                }
                .opacity(contentOpacity)
                if !contentReady {
                    BayLoaderView(tint: .blue, label: "LOADING")
                }
            }
        }
        .background(Color.black.ignoresSafeArea(edges: .all))
        .toolbar(.hidden, for: .navigationBar)
        .task {
            // Level-detail style: the push carries a cheap black cover,
            // content builds after it lands, then fades into existence.
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            contentReady = true
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.45)) { contentOpacity = 1 }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            fxReady = true
        }
    }

    /// Roster tap: unlocked heroes deploy on the spot and the choosing
    /// screen closes; locked ones deny with a shake and stay open.
    private func pick(_ hero: HeroDef) {
        if HeroRoster.isUnlocked(hero) {
            SoundEngine.shared.uiTap()
            previewId = hero.id
            selectedId = hero.id
            HeroRoster.selectedHeroId = hero.id
            withAnimation { showRoster = false }
        } else {
            deniedId = hero.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if deniedId == hero.id { deniedId = nil }
            }
        }
    }

    /// Roster buyout tap: opens the buy confirmation (info + price)
    /// instead of spending immediately. Broke taps can't happen (the
    /// roster price button is disabled when broke).
    private func buyHero(_ hero: HeroDef) {
        SoundEngine.shared.uiTap()
        pendingHeroBuy = hero
    }

    /// Confirm-card BUY: spend diamonds to claim the hero, deploy it on
    /// the spot, and close everything. Broke confirms shake (balance may
    /// have changed while the card was open).
    private func confirmHeroBuy(_ hero: HeroDef) {
        if HeroRosterClaims.buy(hero) {
            SoundEngine.shared.pickup()
            previewId = hero.id
            selectedId = hero.id
            HeroRoster.selectedHeroId = hero.id
            pendingHeroBuy = nil
            withAnimation { showRoster = false }
        } else {
            pendingHeroBuy = nil
            deniedId = hero.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if deniedId == hero.id { deniedId = nil }
            }
        }
    }

    /// Stage arrows: step through ALL heroes, locked included — locked
    /// ones preview veiled (gun-rack dim + lock) with full stats plus a
    /// buyout. Whatever unlocked hero lands on screen IS deployed (no
    /// separate deploy step); locked previews never touch the deployed
    /// hero.
    private func stepPreview(_ dir: Int) -> () -> Void {
        {
            let all = HeroRoster.heroes
            guard !all.isEmpty else { return }
            let idx = all.firstIndex(where: { $0.id == previewId }) ?? 0
            let next = all[(idx + dir + all.count) % all.count]
            SoundEngine.shared.uiTap()
            previewId = next.id
            if HeroRoster.isUnlocked(next) {
                selectedId = next.id
                HeroRoster.selectedHeroId = next.id
            }
        }
    }

    // MARK: - Pending purchase resolution (confirm card content + effect)

    /// Price for a pending buy, nil when it can't be bought (maxed/owned).
    /// The confirm card only appears while a price exists.
    private func buyCost(_ buy: PendingBuy) -> Int? {
        switch buy {
        case .track(let track):
            return HeroUpgrades.nextCost(heroId: previewId, track: track)
        case .booster:
            return HeroAddons.boosterCost(heroId: previewId)
        case .droid:
            return HeroAddons.droidCost(heroId: previewId)
        }
    }

    private func buyTitle(_ buy: PendingBuy) -> String {
        let name = previewHero.displayName.uppercased()
        switch buy {
        case .track(let track):
            let tier = HeroUpgrades.tier(heroId: previewId, track: track) + 1
            return "\(name) — \(track.label) \(roman(tier))"
        case .booster:
            let tier = HeroAddons.boosterTier(heroId: previewId) + 1
            return "\(name) — HEALTH BOOSTER \(roman(tier))"
        case .droid:
            let tier = HeroAddons.droidTier(heroId: previewId) + 1
            return "\(name) — BATTLE DROID \(roman(tier))"
        }
    }

    private func buyEffect(_ buy: PendingBuy) -> String {
        switch buy {
        case .track(let track):
            let tier = HeroUpgrades.tier(heroId: previewId, track: track) + 1
            return track.effect(tier: tier)
        case .booster:
            let tier = HeroAddons.boosterTier(heroId: previewId) + 1
            return HeroAddons.boosterEffect(tier: tier)
        case .droid:
            return "AUTO-TURRET BUDDY"
        }
    }

    private func buyKind(_ buy: PendingBuy) -> String {
        switch buy {
        case .track: return "upgrade"
        case .booster, .droid: return "add-on"
        }
    }

    /// Pixel icon for the confirm card's hero slot.
    private func buyIcon(_ buy: PendingBuy) -> AddonIconKind {
        switch buy {
        case .track(let track):
            switch track {
            case .hp: return .hp
            case .speed: return .speed
            case .shield:
                return shieldIcon(HeroUpgrades.tier(heroId: previewId, track: .shield))
            case .damage: return .damage
            }
        case .booster: return .booster
        case .droid:
            // Confirm card shows the prize: the NEXT evolution.
            let next = min(HeroAddons.droidMax,
                           HeroAddons.droidTier(heroId: previewId) + 1)
            return droidIcon(next)
        }
    }

    /// Executes the buy. Returns false when broke (balance untouched).
    private func buyPerform(_ buy: PendingBuy) -> Bool {
        switch buy {
        case .track(let track):
            return HeroUpgrades.buy(heroId: previewId, track: track)
        case .booster:
            return HeroAddons.buyBooster(heroId: previewId)
        case .droid:
            return HeroAddons.buyDroid(heroId: previewId)
        }
    }
}

// MARK: - Pending purchase

/// Anything the confirm card can sell: an upgrade track tier, a booster
/// tier, or the one-time battle droid.
private enum PendingBuy {
    case track(HeroUpgradeTrack)
    case booster
    case droid
}

private func roman(_ tier: Int) -> String {
    ["", "I", "II", "III"][min(max(tier, 0), 3)]
}

// MARK: - Header

/// Slim command bar: title + readiness + diamond balance + DONE.
private struct ArmoryHeader: View {
    let unlockedCount: Int
    let diamonds: Int
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("HERO ARMORY")
                .font(.system(size: 15, weight: .black, design: .monospaced))
                .tracking(3)
                .foregroundStyle(.white)
            Text("\(unlockedCount)/\(HeroRoster.heroes.count) READY")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.cyan)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.6))
                .overlay(Rectangle().stroke(.cyan.opacity(0.45), lineWidth: 1))
            Spacer()
            HStack(spacing: 4) {
                Text("◆")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(.cyan)
                Text("\(diamonds)")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.cyan)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.black.opacity(0.6))
            .overlay(Rectangle().stroke(.cyan.opacity(0.45), lineWidth: 1))
            NavigationLink {
                ShopView()
            } label: {
                Text("+ GET")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.cyan)
                    .clipShape(ShopPixelShape(cut: 5))
                    .overlay(ShopPixelShape(cut: 5).stroke(.white.opacity(0.6), lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                SoundEngine.shared.uiTap()
            })
            Button(action: onDone) {
                Text("DONE")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(.yellow)
                    .clipShape(ShopPixelShape(cut: 5))
                    .overlay(ShopPixelShape(cut: 5).stroke(.white.opacity(0.6), lineWidth: 2))
            }
        }
    }
}

// MARK: - Right: upgrades + add-ons

/// Upgrade bay (RIGHT column, top): HEALTH / SPEED / DAMAGE tracks.
/// Shield lives in ADD-ONS below. Fixed compact rows — never scrolls.
private struct UpgradeColumn: View {
    let hero: HeroDef
    let locked: Bool
    let tight: Bool
    /// Price-button tap bubbles up — the top level confirms full-screen.
    let onBuyRequest: (PendingBuy) -> Void
    private let shape = ShopPixelShape(cut: 6)

    /// Core combat tracks (shield is an add-on now).
    private var tracks: [HeroUpgradeTrack] { [.hp, .speed, .damage] }

    /// One-line live combat summary for the inspected hero.
    private var summary: String {
        let hp = Int(HeroUpgrades.maxHP(heroId: hero.id))
        let spd = Int(HeroUpgrades.speedValue(heroId: hero.id))
        let sh = Int(HeroUpgrades.shieldMax(heroId: hero.id))
        let dmg = Int(HeroUpgrades.damageBonus(heroId: hero.id))
        return "HP \(hp) · SPD \(spd) · DMG +\(dmg) · SH \(sh)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: tight ? 4 : 6) {
            HStack(spacing: 6) {
                Text("UPGRADES")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.yellow)
                Spacer()
                Text(summary)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.cyan.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
                ForEach(tracks, id: \.self) { track in
                    UpgradeRow(heroId: hero.id, track: track, locked: locked, tight: tight) {
                        onBuyRequest(.track(track))
                    }
                    .frame(maxHeight: .infinity)
                }
            if locked {
                Text("UNLOCK LVL \(hero.unlockLevel) TO UPGRADE")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(tight ? 8 : 10)
        .background(Color(red: 0.05, green: 0.10, blue: 0.13).opacity(0.92))
        .clipShape(shape)
        .overlay(shape.stroke(.cyan.opacity(0.35), lineWidth: 2))
    }
}

private struct UpgradeRow: View {
    let heroId: String
    let track: HeroUpgradeTrack
    let locked: Bool
    let tight: Bool
    /// Called when the price button (or icon) is tapped — confirms first.
    let onBuy: () -> Void

    private var tier: Int { HeroUpgrades.tier(heroId: heroId, track: track) }
    private var cost: Int? { HeroUpgrades.nextCost(heroId: heroId, track: track) }

    private var icon: AddonIconKind {
        switch track {
        case .hp: return .hp
        case .speed: return .speed
        case .shield:
            return shieldIcon(HeroUpgrades.tier(heroId: heroId, track: .shield))
        case .damage: return .damage
        }
    }

    var body: some View {
        AddonTierRow(icon: icon,
                     label: track.label,
                     tier: tier,
                     maxTier: HeroUpgradeTrack.maxTier,
                     effect: track.effect(tier: tier),
                     cost: cost,
                     locked: locked,
                     tight: tight,
                     onBuy: onBuy)
    }
}

/// ADD-ONS panel (RIGHT column, bottom): hero perks outside the core
/// tracks — AEGIS SHIELD (tiered energy shield), HEALTH BOOSTER (tiered
/// cheat-death medkits per run), SECOND HEART (one-time +1 life).
/// Every price routes through the same full-screen confirmation.
private struct AddonsPanel: View {
    let hero: HeroDef
    let locked: Bool
    let tight: Bool
    let requestBuy: (PendingBuy) -> Void
    private let shape = ShopPixelShape(cut: 6)

    /// Live add-on summary for the inspected hero.
    private var summary: String {
        let sh = Int(HeroUpgrades.shieldMax(heroId: hero.id))
        let bst = HeroAddons.boosterTier(heroId: hero.id)
        let drd = HeroAddons.droidTier(heroId: hero.id)
        return "SH \(sh) · BST ×\(bst) · DRD \(drd > 0 ? roman(drd) : "—")"
    }

    private var shieldTier: Int { HeroUpgrades.tier(heroId: hero.id, track: .shield) }
    private var droidTier: Int { HeroAddons.droidTier(heroId: hero.id) }
    private var boosterTier: Int { HeroAddons.boosterTier(heroId: hero.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: tight ? 4 : 6) {
            HStack(spacing: 6) {
                Text("ADD-ONS")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.yellow)
                Spacer()
                Text(summary)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.cyan.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            AddonTierRow(icon: shieldIcon(shieldTier),
                         label: HeroUpgradeTrack.shield.label,
                         tier: shieldTier,
                         maxTier: HeroUpgradeTrack.maxTier,
                         effect: HeroUpgradeTrack.shield.effect(tier: shieldTier),
                         cost: HeroUpgrades.nextCost(heroId: hero.id, track: .shield),
                         locked: locked,
                         tight: tight) {
                requestBuy(.track(.shield))
            }
            .frame(maxHeight: .infinity)
            AddonTierRow(icon: .booster,
                         label: "BOOSTER",
                         tier: boosterTier,
                         maxTier: HeroAddons.boosterMax,
                         effect: HeroAddons.boosterEffect(tier: boosterTier),
                         cost: HeroAddons.boosterCost(heroId: hero.id),
                         locked: locked,
                         tight: tight) {
                requestBuy(.booster)
            }
            .frame(maxHeight: .infinity)
            AddonDroidRow(hero: hero, locked: locked, tight: tight) {
                requestBuy(.droid)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(tight ? 8 : 10)
        .background(Color(red: 0.05, green: 0.10, blue: 0.13).opacity(0.92))
        .clipShape(shape)
        .overlay(shape.stroke(.cyan.opacity(0.35), lineWidth: 2))
    }
}

/// Generic tiered add-on row: pixel icon slot + pips + effect + price.
/// Tapping the icon opens the same buy confirmation as the price button
/// (finished tracks just tap). Locked heroes show a dash, never a price.
private struct AddonTierRow: View {
    let icon: AddonIconKind
    let label: String
    let tier: Int
    let maxTier: Int
    let effect: String
    let cost: Int?
    let locked: Bool
    let tight: Bool
    let onBuy: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            AddonIconSlot(kind: icon, buyable: !locked && cost != nil) {
                if !locked, cost != nil {
                    onBuy()
                } else {
                    SoundEngine.shared.uiTap()
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white)
                HStack(spacing: 3) {
                    ForEach(0..<maxTier, id: \.self) { i in
                        Rectangle()
                            .fill(i < tier ? .yellow : .white.opacity(0.15))
                            .frame(width: 13, height: tight ? 7 : 8)
                    }
                }
                Text(effect)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 2)
            if locked {
                Text("—")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.3))
                    .padding(.horizontal, 8).padding(.vertical, 4)
            } else if let cost {
                PriceButton(cost: cost, action: onBuy)
            } else {
                OwnedTag(text: "MAX")
            }
        }
    }
}

/// Battle-droid row: tiered pips, per-evolution effect + icon, price
/// until MAX. The slot tap confirms just like the price button.
private struct AddonDroidRow: View {
    let hero: HeroDef
    let locked: Bool
    let tight: Bool
    let onBuy: () -> Void

    private var tier: Int { HeroAddons.droidTier(heroId: hero.id) }
    private var cost: Int? { HeroAddons.droidCost(heroId: hero.id) }

    var body: some View {
        HStack(spacing: 8) {
            AddonIconSlot(kind: droidIcon(tier), buyable: !locked && cost != nil) {
                if !locked, cost != nil {
                    onBuy()
                } else {
                    SoundEngine.shared.uiTap()
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("DROID")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white)
                HStack(spacing: 3) {
                    ForEach(0..<HeroAddons.droidMax, id: \.self) { i in
                        Rectangle()
                            .fill(i < tier ? .yellow : .white.opacity(0.15))
                            .frame(width: 13, height: tight ? 7 : 8)
                    }
                }
                Text(HeroAddons.droidEffect(tier: tier))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 2)
            if locked {
                Text("—")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.3))
                    .padding(.horizontal, 8).padding(.vertical, 4)
            } else if let cost {
                PriceButton(cost: cost, action: onBuy)
            } else {
                OwnedTag(text: "MAX")
            }
        }
    }
}

/// Which pixel sprite fills a perk's placeholder slot. Shields come in
/// four charge states — hollow steel, low, half, overcharged gold — and
/// droids in three evolutions, so both slots visibly level up.
private enum AddonIconKind {
    case hp, speed, shield0, shield1, shield2, shield3, damage, booster
    case droid1, droid2, droid3
}

/// Shield slot icon for a tier: the icon charges up with the add-on.
private func shieldIcon(_ tier: Int) -> AddonIconKind {
    switch tier {
    case 1: return .shield1
    case 2: return .shield2
    case 3: return .shield3
    default: return .shield0
    }
}

/// Droid slot icon for a tier: the owned evolution shows (tier 0 parks
/// on the scout shell as a preview of what's coming).
private func droidIcon(_ tier: Int) -> AddonIconKind {
    switch tier {
    case 2: return .droid2
    case 3: return .droid3
    default: return .droid1
    }
}

/// Placeholder slot for an add-on: dark pixel-framed box with the perk's
/// pixel sprite inside. Tapping it opens the buy confirmation (same as
/// the price button); finished tracks just tap. Bright border while
/// buyable, dimmed once maxed/owned.
private struct AddonIconSlot: View {
    let kind: AddonIconKind
    let buyable: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack {
                Rectangle()
                    .fill(.black.opacity(0.6))
                    .frame(width: 44, height: 44)
                    .overlay(Rectangle().stroke(.cyan.opacity(buyable ? 0.6 : 0.22),
                                                lineWidth: 2))
                AddonPixelSprite(kind: kind)
            }
            .frame(width: 44, height: 44)
            .shadow(color: buyable ? .cyan.opacity(0.3) : .clear, radius: 5)
        }
        .opacity(buyable ? 1 : 0.7)
    }
}

/// Crisp pixel perk sprites: health heart (green), speed bolt (gold),
/// aegis shield (cyan + glint), damage slug (hot tip, steel case),
/// booster medkit (white case, red cross), battle droid (same art as
/// the companion, shrunk to slot size). Vector rects, same language
/// as the HUD coin/diamond/heart.
private struct AddonPixelSprite: View {
    let kind: AddonIconKind
    /// Size multiplier for hero slots (confirm card shows icons large).
    var zoom: CGFloat = 1

    private var grid: [String] {
        switch kind {
        case .hp:
            return [
                "..OO.OO..",
                ".OrrOrrO.",
                "OrrLrrrrO",
                "OrrrrrrrO",
                "OrrrrrrrO",
                ".OrrrrrO.",
                "..OrrrO..",
                "...OOO...",
            ]
        case .speed:
            return [
                "....OOO.",
                "...OYYO.",
                "..OYYO..",
                ".OYYYYO.",
                "...OYYO.",
                "..OYYO..",
                ".OYYO...",
                ".OOO....",
            ]
        case .shield0:
            // Hollow steel shell — no charge yet.
            return [
                ".OOOOO.",
                "OdddddO",
                "OdddddO",
                "OdddddO",
                ".OdddO.",
                ".OdddO.",
                "..OdO..",
                "..OOO..",
            ]
        case .shield1:
            // Charge pooling at the base.
            return [
                ".OOOOO.",
                "OdddddO",
                "OdddddO",
                "OdddddO",
                ".OCCCO.",
                ".OCCCO.",
                "..OCO..",
                "..OOO..",
            ]
        case .shield2:
            // Half-charged with a glint.
            return [
                ".OOOOO.",
                "OdddddO",
                "OCCCCCO",
                "OCCWCCO",
                ".OCCCO.",
                ".OCCCO.",
                "..OCO..",
                "..OOO..",
            ]
        case .shield3:
            // Overcharged: gold rim, white-hot core.
            return [
                ".GGGGG.",
                "GCCCCCG",
                "GCCWCCG",
                "GCCWCCG",
                ".GCCCG.",
                ".GCCCG.",
                "..GCG..",
                "..GGG..",
            ]
        case .damage:
            return [
                "...OO...",
                "..OYYO..",
                "..OYYO..",
                ".OYYYYO.",
                ".OYYYYO.",
                ".OggggO.",
                ".OggggO.",
                "..OOOO..",
            ]
        case .droid1:
            return DroidArt.grid(1)
        case .droid2:
            return DroidArt.grid(2)
        case .droid3:
            return DroidArt.grid(3)
        case .booster:
            return [
                "..OOOOOO..",
                ".OwwwwwwO.",
                ".OwRRRRwO.",
                "OwwRRRRwwO",
                "OwRRRRRRwO",
                "OwwRRRRwwO",
                ".OwRRRRwO.",
                ".OwwwwwwO.",
                "..OOOOOO..",
            ]
        }
    }

    private var palette: [Character: Color] {
        switch kind {
        case .hp:
            return [
                "O": Color(white: 0.08),
                "r": Color(red: 0.25, green: 0.95, blue: 0.45),
                "L": .white,
            ]
        case .speed:
            return [
                "O": Color(white: 0.08),
                "Y": Color(red: 1.0, green: 0.82, blue: 0.2),
            ]
        case .shield0, .shield1, .shield2, .shield3:
            return [
                "O": Color(white: 0.08),
                "C": .cyan,
                "d": Color(red: 0.22, green: 0.24, blue: 0.30),
                "G": Color(red: 1.0, green: 0.78, blue: 0.30),
                "W": .white,
            ]
        case .damage:
            return [
                "O": Color(white: 0.08),
                "Y": Color(red: 1.0, green: 0.55, blue: 0.15),
                "g": Color(red: 0.55, green: 0.58, blue: 0.65),
            ]
        case .droid1, .droid2, .droid3:
            // Bridged from the battle art's UIKit palette.
            return Dictionary(uniqueKeysWithValues: DroidArt.palette.map {
                ($0.key, Color($0.value))
            })
        case .booster:
            return [
                "O": Color(white: 0.08),
                "w": Color(red: 0.92, green: 0.94, blue: 0.96),
                "R": Color(red: 1.0, green: 0.25, blue: 0.3),
            ]
        case .droid1, .droid2, .droid3:
            // Bridged from the battle art's UIKit palette.
            return Dictionary(uniqueKeysWithValues: DroidArt.palette.map {
                ($0.key, Color($0.value))
            })
        }
    }

    /// Slot pixel size: the wide droids render smaller to fit the box.
    private var pixel: CGFloat {
        switch kind {
        case .droid1, .droid2, .droid3: return 1.5 * zoom
        default: return 2.25 * zoom
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(grid.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(Array(grid[r]).indices, id: \.self) { c in
                        let ch = Array(grid[r])[c]
                        if ch == "." {
                            Color.clear.frame(width: pixel, height: pixel)
                        } else {
                            (palette[ch] ?? .white)
                                .frame(width: pixel, height: pixel)
                        }
                    }
                }
            }
        }
    }
}

/// Shared diamond price button: big and thumb-friendly, cyan when
/// affordable, dim + disabled when broke. Tapping only ever opens the
/// confirmation — never spends.
private struct PriceButton: View {
    let cost: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(cost) ◆")
                .font(.system(size: 13, weight: .black, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(WalletStore.shared.canAfford(cost) ? .black : .gray)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(WalletStore.shared.canAfford(cost) ? .cyan : .white.opacity(0.08))
                .clipShape(ShopPixelShape(cut: 4))
                .overlay(ShopPixelShape(cut: 4).stroke(
                    WalletStore.shared.canAfford(cost) ? .white.opacity(0.6) : .clear,
                    lineWidth: 1))
        }
        .disabled(!WalletStore.shared.canAfford(cost))
    }
}

/// Shared MAX / OWNED tag for finished tracks and buyouts.
private struct OwnedTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .black, design: .monospaced))
            .tracking(1)
            .foregroundStyle(.black)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.yellow)
            .clipShape(ShopPixelShape(cut: 4))
    }
}

/// Buy confirmation card: names the item, its next tier + effect, and
/// asks for the diamond price before anything is spent.
/// Works for both upgrades and add-ons (kind word switches the ask).
private struct BuyConfirmCard: View {
    let icon: AddonIconKind
    let itemTitle: String
    let effectLine: String
    let itemKind: String
    let cost: Int
    let onConfirm: () -> Void
    let onCancel: () -> Void
    private let shape = ShopPixelShape(cut: 6)

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Rectangle()
                    .fill(.black.opacity(0.6))
                    .frame(width: 64, height: 64)
                    .overlay(Rectangle().stroke(.yellow.opacity(0.7), lineWidth: 2))
                AddonPixelSprite(kind: icon, zoom: 1.35)
            }
            .frame(width: 64, height: 64)
            .shadow(color: .yellow.opacity(0.3), radius: 8)
            Text(itemKind == "add-on" ? "CONFIRM ADD-ON" : "CONFIRM UPGRADE")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.yellow)
            Text(itemTitle)
                .font(.system(size: 12, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(effectLine)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.cyan)
            Text("Buy this \(itemKind) for \(cost) diamonds?")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button(action: onCancel) {
                    Text("CANCEL")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(.white)
                        .frame(width: 100, height: 32)
                        .background(.white.opacity(0.10))
                        .clipShape(ShopPixelShape(cut: 4))
                        .overlay(ShopPixelShape(cut: 4).stroke(.white.opacity(0.35), lineWidth: 1))
                }
                Button(action: onConfirm) {
                    Text("\(cost) ◆ BUY")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.black)
                        .frame(width: 100, height: 32)
                        .background(.cyan)
                        .clipShape(ShopPixelShape(cut: 4))
                        .overlay(ShopPixelShape(cut: 4).stroke(.white.opacity(0.6), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(red: 0.04, green: 0.08, blue: 0.11).opacity(0.98))
        .clipShape(shape)
        .overlay(shape.stroke(.yellow.opacity(0.6), lineWidth: 2))
        .shadow(color: .yellow.opacity(0.25), radius: 12)
    }
}

/// Hero buyout card: portrait, trait, dossier stats, the free-path
/// reminder, and the diamond price. Nothing is spent until BUY is
/// tapped — backdrop tap cancels.
private struct HeroBuyConfirmCard: View {
    let hero: HeroDef
    let onConfirm: () -> Void
    let onCancel: () -> Void
    private let shape = ShopPixelShape(cut: 6)

    private var isPremium: Bool { hero.unlockLevel >= 99 }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Ellipse()
                    .fill(Color(red: 0.4, green: 0.95, blue: 1).opacity(0.10))
                    .frame(width: 150, height: 36)
                    .offset(y: 16)
                Image(uiImage: HeroPixelArt.portraitImage(for: hero.pixelKind))
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 64)
                    .shadow(color: .cyan.opacity(0.35), radius: 10)
            }
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.6))
            .clipShape(shape)
            .overlay(shape.stroke(.yellow.opacity(0.7), lineWidth: 2))
            .shadow(color: .yellow.opacity(0.25), radius: 8)
            Text("CONFIRM BUYOUT")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.yellow)
            Text("\(hero.displayName.uppercased()) · \(hero.trait)")
                .font(.system(size: 12, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(hero.blurb)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            StatPips(label: "HP", value: Int(HeroUpgrades.maxHP(heroId: hero.id)),
                     maxValue: 780, color: .green, compact: true)
            StatPips(label: "SPD", value: Int(HeroUpgrades.speedValue(heroId: hero.id)),
                     maxValue: 23, color: .cyan, compact: true)
            StatPips(label: "DMG", value: Int(HeroUpgrades.damageBonus(heroId: hero.id)),
                     maxValue: 30, color: .orange, compact: true)
            Text(isPremium ? "PREMIUM — NO FREE UNLOCK"
                           : "OR CLAIM FREE AT LEVEL \(hero.unlockLevel)")
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.55))
            Text("Buy \(hero.displayName) for \(hero.diamondCost) diamonds?")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button(action: onCancel) {
                    Text("CANCEL")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(.white)
                        .frame(width: 100, height: 32)
                        .background(.white.opacity(0.10))
                        .clipShape(ShopPixelShape(cut: 4))
                        .overlay(ShopPixelShape(cut: 4).stroke(.white.opacity(0.35), lineWidth: 1))
                }
                Button(action: onConfirm) {
                    Text("\(hero.diamondCost) ◆ BUY")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.black)
                        .frame(width: 120, height: 32)
                        .background(.cyan)
                        .clipShape(ShopPixelShape(cut: 4))
                        .overlay(ShopPixelShape(cut: 4).stroke(.white.opacity(0.6), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(red: 0.04, green: 0.08, blue: 0.11).opacity(0.98))
        .clipShape(shape)
        .overlay(shape.stroke(.yellow.opacity(0.6), lineWidth: 2))
        .shadow(color: .yellow.opacity(0.25), radius: 12)
    }
}

// MARK: - Right: showcase

/// Hero showcase (LEFT column): glow-pad stage with step arrows, name +
/// trait, dossier blurb and stat pips. Whatever UNLOCKED hero is displayed
/// IS the deployed one — arrows deploy on the spot. Locked heroes preview
/// with full stats plus a BUY HERO button into the buy confirmation.
/// The status chip (ACTIVE / SWITCH / LVL / PREMIUM) opens the choosing
/// screen. Everything fixed-height so the column never pushes the screen.
private struct ShowcaseColumn: View {
    let hero: HeroDef
    let isActive: Bool
    let locked: Bool
    let tight: Bool
    let onPrev: () -> Void
    let onNext: () -> Void
    let onSwitch: () -> Void
    /// Locked-hero buyout tap — opens the buy confirmation.
    let onBuy: () -> Void
    private let shape = ShopPixelShape(cut: 8)

    /// Premium-only heroes (no milestone) sell the fantasy, not a level.
    private var isPremium: Bool { hero.unlockLevel >= 99 }
    private var canAfford: Bool { WalletStore.shared.canAfford(hero.diamondCost) }

    var body: some View {
        VStack(spacing: tight ? 6 : 8) {
            // Stage: the roster portrait (same pixel image as the hero
            // selection) on a glow pad, arrows on the flanks, trait +
            // status chip pinned bottom.
            ZStack {
                Ellipse()
                    .fill(Color(red: 0.4, green: 0.95, blue: 1).opacity(0.10))
                    .frame(width: 200, height: 54)
                    .offset(y: tight ? 40 : 50)
                Image(uiImage: HeroPixelArt.portraitImage(for: hero.pixelKind))
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: tight ? 92 : 128)
                    .shadow(color: .cyan.opacity(0.35), radius: 14)
                    .saturation(locked ? 0 : 1)
                    .opacity(locked ? 0.4 : 1)
                // Gun-rack parity veil: locked showcase portraits read
                // exactly like locked rack tiles (desat + dim + lock).
                if locked {
                    Color.black.opacity(0.45)
                    VStack(spacing: 3) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Text(isPremium ? "PREMIUM" : "LVL \(hero.unlockLevel)")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.cyan)
                    }
                }
                HStack {
                    StageArrow(system: "chevron.left", action: onPrev)
                    Spacer()
                    StageArrow(system: "chevron.right", action: onNext)
                }
                .padding(.horizontal, 10)
                VStack {
                    Spacer()
                    HStack {
                        Text(hero.trait)
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .tracking(2)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.cyan)
                        Spacer()
                        statusChip
                    }
                }
                .padding(8)
            }
            .frame(maxWidth: .infinity, minHeight: tight ? 132 : 178)
            .background(.black.opacity(0.6))
            .clipShape(shape)
            .overlay(shape.stroke(.cyan.opacity(0.5), lineWidth: 2))

            // Dossier group: big name + blurb, then the four combat stats
            // stacked tall — HP over SPD over DAMAGE over SHIELD.
            VStack(alignment: .leading, spacing: 5) {
                Text(hero.displayName.uppercased())
                    .font(.system(size: tight ? 19 : 22, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)
                Text(hero.blurb)
                    .font(.system(size: tight ? 12 : 13))
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(height: tight ? 32 : 34)
                Rectangle()
                    .fill(.cyan.opacity(0.25))
                    .frame(height: 1)
                DossierStatRow(icon: .hp, label: "HEALTH",
                               value: "\(Int(HeroUpgrades.maxHP(heroId: hero.id)))",
                               lit: pips(Int(HeroUpgrades.maxHP(heroId: hero.id)), 780),
                               color: .green, tight: tight)
                DossierStatRow(icon: .speed, label: "SPEED",
                               value: "\(Int(HeroUpgrades.speedValue(heroId: hero.id)))",
                               lit: pips(Int(HeroUpgrades.speedValue(heroId: hero.id)), 23),
                               color: .cyan, tight: tight)
                DossierStatRow(icon: .damage, label: "DAMAGE",
                               value: "+\(Int(HeroUpgrades.damageBonus(heroId: hero.id)))",
                               lit: pips(Int(HeroUpgrades.damageBonus(heroId: hero.id)), 30),
                               color: .orange, tight: tight)
                DossierStatRow(icon: shieldIcon(HeroUpgrades.tier(heroId: hero.id, track: .shield)),
                               label: "SHIELD",
                               value: "\(Int(HeroUpgrades.shieldMax(heroId: hero.id)))",
                               lit: HeroUpgrades.tier(heroId: hero.id, track: .shield) * 2,
                               color: .cyan, tight: tight)
                // Locked preview buyout: one compact row — price on the
                // left, free path on the right. Opens the buy confirmation.
                if locked, hero.diamondCost > 0 {
                    Button(action: onBuy) {
                        HStack(spacing: 6) {
                            Text("\(hero.diamondCost) ◆ BUY")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .monospacedDigit()
                            Spacer(minLength: 2)
                            Text(isPremium ? "PREMIUM" : "FREE LVL \(hero.unlockLevel)")
                                .font(.system(size: 8, weight: .black, design: .monospaced))
                                .tracking(1)
                        }
                        .foregroundStyle(canAfford ? .black : .gray)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background(canAfford ? .cyan : .white.opacity(0.08))
                        .clipShape(ShopPixelShape(cut: 4))
                        .overlay(ShopPixelShape(cut: 4).stroke(
                            canAfford ? .white.opacity(0.6) : .clear, lineWidth: 1))
                    }
                    .disabled(!canAfford)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(red: 0.05, green: 0.10, blue: 0.13).opacity(0.92))
            .clipShape(shape)
            .overlay(shape.stroke(.cyan.opacity(0.35), lineWidth: 2))
        }
    }

    /// 0-6 pip fill for a raw value against its ceiling.
    private func pips(_ value: Int, _ maxValue: Int) -> Int {
        min(6, max(0, Int(round(Double(value) / Double(maxValue) * 6))))
    }

    /// Status chip that doubles as the SWITCH button: ACTIVE on the
    /// deployed hero, READY on a spare unlocked fighter, LVL on a locked
    /// one. Any tap opens the choosing screen.
    @ViewBuilder
    private var statusChip: some View {
        Button(action: onSwitch) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.2.circlepath")
                    .font(.system(size: 8, weight: .black))
                Text(chipText)
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .tracking(1)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(chipColor)
        }
    }

    private var chipText: String {
        if isActive { return "ACTIVE" }
        if locked { return isPremium ? "PREMIUM" : "LVL \(hero.unlockLevel)" }
        return "SWITCH"
    }

    private var chipColor: Color {
        if isActive { return .yellow }
        if locked { return .gray }
        return .green
    }
}

/// One large dossier stat line: pixel icon + label on the left, chunky
/// pips + big live value on the right. HP over SPD over DMG over SHIELD.
/// Tight mode shrinks the row so the column fits short landscapes.
private struct DossierStatRow: View {
    let icon: AddonIconKind
    let label: String
    let value: String
    let lit: Int
    let color: Color
    var tight: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Rectangle()
                    .fill(.black.opacity(0.6))
                    .frame(width: tight ? 24 : 30, height: tight ? 24 : 30)
                    .overlay(Rectangle().stroke(.cyan.opacity(0.35), lineWidth: 1))
                AddonPixelSprite(kind: icon, zoom: tight ? 0.55 : 0.7)
            }
            .frame(width: tight ? 24 : 30, height: tight ? 24 : 30)
            Text(label)
                .font(.system(size: tight ? 10 : 12, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.85))
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                ForEach(0..<6, id: \.self) { i in
                    Rectangle()
                        .fill(i < lit ? color : .white.opacity(0.15))
                        .frame(width: tight ? 8 : 10, height: tight ? 7 : 9)
                }
            }
            Text(value)
                .font(.system(size: tight ? 13 : 16, weight: .black, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: tight ? 44 : 52, alignment: .trailing)
        }
        .frame(height: tight ? 24 : 30)
    }
}

/// Slim chevron for stepping the preview through the roster.
private struct StageArrow: View {
    let system: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(.cyan)
                .frame(width: 30, height: 44)
                .background(.black.opacity(0.55))
                .clipShape(ShopPixelShape(cut: 5))
                .overlay(ShopPixelShape(cut: 5).stroke(.cyan.opacity(0.4), lineWidth: 1))
        }
    }
}

// MARK: - Choosing screen

/// Full hero choosing screen: all twelve fighters as cards in a fixed
/// grid (4 columns). Locked cards veil with their unlock level (or
/// PREMIUM when milestone-free) plus a diamond buyout; the deployed
/// card glows yellow. Opaque choosing deck with its own animated
/// backdrop — the bay never shows through. Back chevron returns.
private struct RosterScreen: View {
    let selectedId: String
    let previewId: String
    let deniedId: String?
    let onPick: (HeroDef) -> Void
    let onBuy: (HeroDef) -> Void
    let onBack: () -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    private var readyCount: Int { HeroRoster.unlockedHeroes.count }

    var body: some View {
        ZStack {
            // Opaque deck: deep cryo gradient, live bay canvas, scrim,
            // vignette. Every layer sits on an opaque base, so nothing
            // behind ever bleeds through.
            LinearGradient(colors: [Color(red: 0.02, green: 0.10, blue: 0.12),
                                    Color(red: 0.01, green: 0.04, blue: 0.06),
                                    Color.black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            TimelineView(.animation(minimumInterval: 1 / 10)) { tl in
                Canvas { ctx, size in
                    HeroBayBackdrop.draw(ctx: &ctx, size: size,
                                         t: tl.date.timeIntervalSinceReferenceDate)
                }
            }
            .ignoresSafeArea()
            .opacity(0.85)
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            RadialGradient(colors: [.clear, .black.opacity(0.55)],
                           center: .center, startRadius: 120, endRadius: 500)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button(action: onBack) {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .black))
                            Text("HERO")
                                .font(.system(size: 12, weight: .black, design: .monospaced))
                                .tracking(2)
                        }
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.black.opacity(0.6))
                        .clipShape(ShopPixelShape(cut: 5))
                        .overlay(ShopPixelShape(cut: 5).stroke(.cyan.opacity(0.5), lineWidth: 2))
                    }
                    Spacer()
                    Text("CHOOSE YOUR FIGHTER")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Text("\(readyCount)/\(HeroRoster.heroes.count) READY")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.6))
                        .overlay(Rectangle().stroke(.cyan.opacity(0.45), lineWidth: 1))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(HeroRoster.heroes) { hero in
                            RosterMiniCard(hero: hero,
                                           isActive: hero.id == selectedId,
                                           isPreview: hero.id == previewId,
                                           denied: deniedId == hero.id,
                                           tight: false,
                                           onBuy: onBuy)
                                .onTapGesture { onPick(hero) }
                        }
                    }
                    .padding(.bottom, 4)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
    }
}

private struct RosterMiniCard: View {
    let hero: HeroDef
    let isActive: Bool
    let isPreview: Bool
    let denied: Bool
    let tight: Bool
    let onBuy: (HeroDef) -> Void

    private var locked: Bool { !HeroRoster.isUnlocked(hero) }
    /// Premium-only heroes (no milestone) sell the fantasy, not a level.
    private var isPremium: Bool { hero.unlockLevel >= 99 }
    private let shape = ShopPixelShape(cut: 6)

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Image(uiImage: HeroPixelArt.portraitImage(for: hero.pixelKind))
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: tight ? 34 : 40)
                    .saturation(locked ? 0 : 1)
                    .opacity(locked ? 0.45 : 1)
                if locked {
                    Color.black.opacity(0.45)
                    VStack(spacing: 1) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                        Text(isPremium ? "PREMIUM" : "LVL \(hero.unlockLevel)")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(.cyan)
                    }
                }
                if isActive {
                    VStack {
                        Spacer()
                        Text("ACTIVE")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(.yellow)
                    }
                    .padding(.bottom, 2)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: tight ? 52 : 60)
            .background(.black.opacity(0.65))
            .clipShape(shape)
            .overlay(shape.stroke(isActive ? .yellow : isPreview ? .cyan : .cyan.opacity(locked ? 0.12 : 0.3),
                                  lineWidth: isActive || isPreview ? 2 : 1))
            .shadow(color: isActive ? .yellow.opacity(0.5)
                        : isPreview ? .cyan.opacity(0.35) : .clear, radius: 6)
            .offset(x: denied ? -6 : 0)
            .animation(denied ? .easeInOut(duration: 0.06).repeatCount(3, autoreverses: true)
                              : .default,
                       value: denied)
            Text(hero.displayName.uppercased())
                .font(.system(size: 8, weight: .black, design: .monospaced))
                .tracking(1)
                .foregroundStyle(isActive ? .yellow : locked ? .white.opacity(0.45) : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            // Buyout footer: LVL/PREMIUM chip + diamond price on locked
            // heroes. Mirrors the gun rack: affordable buys are tappable
            // cyan, broke ones read dim and refuse. Buying deploys.
            if locked, hero.diamondCost > 0 {
                HStack(spacing: 3) {
                    Text(isPremium ? "PREM" : "LVL \(hero.unlockLevel)")
                        .font(.system(size: 7, weight: .black, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(.cyan)
                    Spacer(minLength: 0)
                    Button {
                        onBuy(hero)
                    } label: {
                        Text("\(hero.diamondCost)◆")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(WalletStore.shared.canAfford(hero.diamondCost) ? .black : .gray)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(WalletStore.shared.canAfford(hero.diamondCost) ? .cyan : .white.opacity(0.08))
                            .clipShape(ShopPixelShape(cut: 3))
                    }
                    .disabled(!WalletStore.shared.canAfford(hero.diamondCost))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Cryo-bay ready-room backdrop (one cheap Canvas): deep teal wall over a
/// dark deck, glowing pod capsules, a slow vertical scan band, blinking
/// status lights, floor grid sheen, and rising cool motes.
private enum HeroBayBackdrop {
    static func draw(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = size.width, h = size.height
        let seamY = h * 0.66
        // Wall + deck base.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: seamY)),
                 with: .color(Color(red: 0.04, green: 0.09, blue: 0.12)))
        ctx.fill(Path(CGRect(x: 0, y: seamY, width: w, height: h - seamY)),
                 with: .color(Color(red: 0.02, green: 0.03, blue: 0.05)))
        // Wall panel seams.
        let seamColor = Color.white.opacity(0.05)
        var x: CGFloat = 70
        while x < w {
            ctx.fill(Path(CGRect(x: x, y: 0, width: 2, height: seamY)), with: .color(seamColor))
            x += 150
        }
        ctx.fill(Path(CGRect(x: 0, y: seamY - 2, width: w, height: 2)), with: .color(seamColor))
        // Cryo pods: glowing capsules along the wall.
        var px: CGFloat = 50
        var pod = 0
        while px < w {
            let pw: CGFloat = 54, ph = seamY * 0.62
            let py = seamY * 0.2
            let breathe = 0.75 + 0.25 * sin(t * 1.6 + Double(pod) * 1.1)
            ctx.stroke(Path(roundedRect: CGRect(x: px, y: py, width: pw, height: ph),
                            cornerRadius: 16),
                       with: .color(Color(red: 0.3, green: 0.85, blue: 0.9,
                                          opacity: 0.28 * breathe)), lineWidth: 2)
            ctx.fill(Path(roundedRect: CGRect(x: px + 6, y: py + 8, width: pw - 12,
                                              height: ph - 16), cornerRadius: 12),
                     with: .color(Color(red: 0.25, green: 0.75, blue: 0.85,
                                        opacity: 0.10 * breathe)))
            // Pod base + status pip.
            ctx.fill(Path(CGRect(x: px + 4, y: py + ph, width: pw - 8, height: 8)),
                     with: .color(Color(white: 0.1)))
            let pipOn = (Int(t * 1.2) + pod) % 3 != 0
            ctx.fill(Path(CGRect(x: px + pw / 2 - 3, y: py + ph + 2, width: 6, height: 6)),
                     with: .color(pipOn ? Color(red: 0.4, green: 1, blue: 0.6, opacity: 0.9)
                                        : Color(white: 0.2, opacity: 0.6)))
            px += 92
            pod += 1
        }
        // Slow vertical scan band sweeping the bay.
        let scanY = (t * 40).truncatingRemainder(dividingBy: Double(h + 120)) - 60
        ctx.fill(Path(CGRect(x: 0, y: scanY, width: w, height: 26)),
                 with: .color(Color(red: 0.4, green: 0.95, blue: 1, opacity: 0.05)))
        ctx.fill(Path(CGRect(x: 0, y: scanY + 12, width: w, height: 2)),
                 with: .color(Color(red: 0.4, green: 0.95, blue: 1, opacity: 0.18)))
        // Floor grid sheen.
        var gx: CGFloat = 0
        while gx < w {
            ctx.fill(Path(CGRect(x: gx, y: seamY + 8, width: 1.5, height: h - seamY - 8)),
                     with: .color(Color(red: 0.3, green: 0.8, blue: 0.9, opacity: 0.06)))
            gx += 46
        }
        ctx.fill(Path(CGRect(x: 0, y: seamY + 8, width: w, height: 1.5)),
                 with: .color(Color(red: 0.3, green: 0.8, blue: 0.9, opacity: 0.10)))
        // Rising cool motes.
        for i in 0..<36 {
            let mx = Double((i * 173 + Int(t * 18)) % Int(max(1, Int(w) + 40))) - 20
            let my = h - Double((i * 229 + Int(t * 46)) % Int(max(1, Int(h) + 40))) + 20
            let a = 0.2 + 0.3 * (sin(t * 2 + Double(i)) + 1) / 2
            ctx.fill(Path(CGRect(x: mx, y: my, width: 3, height: 3)),
                     with: .color((i % 3 == 0 ? Color.white : Color.cyan).opacity(a)))
        }
    }
}

/// Pixel stat pips: label + N/6 blocks (e.g. HP 140/200 → 4 lit).
struct StatPips: View {
    let label: String
    let value: Int
    let maxValue: Int
    let color: Color
    var compact: Bool = false

    private var lit: Int {
        min(6, Swift.max(0, Int(round(Double(value) / Double(maxValue) * 6))))
    }

    var body: some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: compact ? 8 : 9, weight: .black, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: compact ? 22 : 26, alignment: .leading)
            HStack(spacing: 2) {
                ForEach(0..<6, id: \.self) { i in
                    Rectangle()
                        .fill(i < lit ? color : .white.opacity(0.15))
                        .frame(width: compact ? 7 : 9, height: compact ? 6 : 7)
                }
            }
            Text("\(value)")
                .font(.system(size: compact ? 8 : 9, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.75))
        }
    }
}

/// Chamfered pixel panel shape (hard corners, no smooth rounds).
struct ShopPixelShape: Shape {
    var cut: CGFloat = 8
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cut))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + cut, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cut))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cut))
        p.closeSubpath()
        return p
    }
}

/// Shared bay loader: six marching pixel pips over a tracked LOADING
/// tag. Deliberately trivial (a few rects at 12fps) so it stays smooth
/// while the heavy bay content builds behind it.
struct BayLoaderView: View {
    var tint: Color = .cyan
    var label: String = "LOADING"

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 1 / 12)) { tl in
                Canvas { ctx, size in
                    let n = 6
                    let w: CGFloat = 12, gap: CGFloat = 6
                    let total = CGFloat(n) * w + CGFloat(n - 1) * gap
                    var x = (size.width - total) / 2
                    let y = (size.height - w) / 2
                    let step = Int(tl.date.timeIntervalSinceReferenceDate * 9) % n
                    for i in 0..<n {
                        ctx.fill(Path(CGRect(x: x, y: y, width: w, height: w)),
                                 with: .color(i == step ? tint : .white.opacity(0.14)))
                        x += w + gap
                    }
                }
            }
            .frame(width: 120, height: 14)
            Text(label)
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .tracking(3)
                .foregroundStyle(tint.opacity(0.85))
        }
    }
}

#Preview {
    NavigationStack {
        HeroArmoryView()
    }
}
