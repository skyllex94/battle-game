import StoreKit
import SwiftUI

/// Diamond shop. Pixel-deck styling to match armories:
/// dark command panels, chamfered corners, monospaced labels.
/// Prices always come from StoreKit (`product.displayPrice`) —
/// never hardcoded. Diamond amounts come from `StoreService`.
/// Today's daily-deal pack shows a countdown + DEAL badge and
/// grants its bonus automatically on purchase.
struct ShopView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject private var store = StoreService.shared
    @ObservedObject private var wallet = WalletStore.shared
    @ObservedObject private var deals = DailyDealStore.shared
    @State private var showGrant = false
    @State private var pressedID: String?
    @State private var showRestoreInfo = false

    /// Swap these for hosted URLs when the studio site exists.
    /// Terms defaults to Apple's Standard EULA (correct when the app
    /// uses no custom EULA); Support matches AboutView's address.
    private let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private var supportURL: URL {
        var c = URLComponents(string: "mailto:zionstudiosapps@gmail.com")!
        c.queryItems = [URLQueryItem(name: "subject", value: "Diamond Shop Support")]
        return c.url!
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.10),
                                        Color.black],
                               startPoint: .leading, endPoint: .trailing)
                    .ignoresSafeArea()
                VStack(spacing: 10) {
                    header
                    dealBanner
                    if let error = store.lastError {
                        errorBanner(error)
                    }
                    if store.isLoading && store.products.isEmpty {
                        skeletonGrid(wide: geo.size.width > 700)
                    } else if store.products.isEmpty {
                        emptyView
                    } else {
                        packGrid(wide: geo.size.width > 700)
                    }
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 16)
                // Grant confirmation overlay.
                if showGrant, let grant = store.lastGrant {
                    grantOverlay(amount: grant.amount, bonus: grant.bonus)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .task {
            deals.refresh()
            if store.products.isEmpty {
                await store.fetchProducts()
            }
        }
        .onChange(of: store.lastGrant?.productID) { _ in
            guard store.lastGrant != nil else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                showGrant = true
            }
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                withAnimation(.easeOut(duration: 0.25)) { showGrant = false }
                store.clearGrant()
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.shopTap()
                SoundEngine.shared.uiTap()
                dismiss()
            } label: {
                Text("BACK")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.cyan)
                    .frame(width: 66, height: 30)
                    .background(.black.opacity(0.7))
                    .clipShape(DiamondShopPixelShape(cut: 6))
                    .overlay(DiamondShopPixelShape(cut: 6).stroke(.cyan.opacity(0.6), lineWidth: 2))
            }
            .buttonStyle(.plain)
            Text("DIAMOND SHOP")
                .font(.system(size: 15, weight: .black, design: .monospaced))
                .tracking(3)
                .foregroundStyle(.white)
            Spacer()
            HStack(spacing: 4) {
                Text("◆")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(.cyan)
                Text("\(wallet.diamonds)")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.cyan)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.black.opacity(0.6))
            .overlay(Rectangle().stroke(.cyan.opacity(0.45), lineWidth: 1))
            .animation(.spring(response: 0.35), value: wallet.diamonds)
        }
    }

    // MARK: - Daily deal banner (live countdown)

    private var dealBanner: some View {
        TimelineView(.animation(minimumInterval: 1.0)) { timeline in
            let secs = DailyDealStore.secondsUntilMidnight(now: timeline.date)
            HStack(spacing: 8) {
                Text("◈")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 1) {
                    Text("DAILY DEAL • \(deals.today.baseDiamonds) PACK +\(deals.today.bonusPercent)% BONUS")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(.yellow)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("ENDS IN \(DailyDealStore.countdownString(seconds: secs))")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                Text("◆\(deals.today.totalDiamonds)")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.yellow)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(.yellow.opacity(0.12))
            .overlay(Rectangle().stroke(.yellow.opacity(0.5), lineWidth: 1.5))
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Text("⚠")
            Text(message)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.yellow)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer()
            Button("RETRY") {
                Haptics.shopTap()
                SoundEngine.shared.uiTap()
                store.lastError = nil
                Task { await store.fetchProducts() }
            }
            .font(.system(size: 10, weight: .black, design: .monospaced))
            .foregroundStyle(.black)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.yellow)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(.red.opacity(0.25))
        .overlay(Rectangle().stroke(.red.opacity(0.5), lineWidth: 1))
    }

    // MARK: - Loading / empty

    private func skeletonGrid(wide: Bool) -> some View {
        LazyVGrid(columns: wide
                  ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                  : [GridItem(.flexible())],
                  spacing: 12) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 12) {
                    Rectangle()
                        .fill(.white.opacity(0.08))
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 6) {
                        Rectangle().fill(.white.opacity(0.10))
                            .frame(height: 14)
                        Rectangle().fill(.white.opacity(0.07))
                            .frame(height: 32)
                    }
                }
                .padding(12)
                .background(.black.opacity(0.62))
                .redacted(reason: .placeholder)
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Text("◆")
                .font(.system(size: 34))
                .foregroundStyle(.cyan.opacity(0.6))
            Text("SHOP UNAVAILABLE")
                .font(.system(size: 13, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.white)
            Text("Couldn't load prices. Check connection,\nthen tap retry.")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
            Button("RETRY") {
                Haptics.shopTap()
                SoundEngine.shared.uiTap()
                Task { await store.fetchProducts() }
            }
            .font(.system(size: 12, weight: .black, design: .monospaced))
            .tracking(2)
            .foregroundStyle(.black)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(.yellow)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Packs

    private func packGrid(wide: Bool) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                Text("DIAMOND PACKS")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.55))
                packRail
                armorySection(wide: wide)
            }
            .padding(.bottom, 4)
        }
    }

    /// One horizontal line: all 5 packs side by side, swipe to browse.
    private var packRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(store.products, id: \.id) { product in
                    let deal = deals.today
                    PackCard(product: product,
                             isDeal: product.id == deal.productID,
                             dealBonus: deal.bonusPercent,
                             isBuying: store.purchasingProductID == product.id,
                             buyDisabled: store.purchasingProductID != nil,
                             pressed: pressedID == product.id) {
                        Haptics.shopTap()
                        SoundEngine.shared.uiTap()
                        pressedID = product.id
                        Task {
                            await store.purchase(product)
                            pressedID = nil
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    /// Where to spend: jump straight into either armory to turn
    /// diamonds into power. Pushes on top of the shop — BACK lands
    /// right back here.
    private func armorySection(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GO TO YOUR ARMORY")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.white.opacity(0.55))
            if wide {
                HStack(spacing: 12) {
                    armoryCard(title: "HERO ARMORY",
                               subtitle: "Heroes • upgrades • droids",
                               tint: .cyan, systemIcon: "person.fill") {
                        HeroArmoryView()
                    }
                    armoryCard(title: "GUN ARMORY",
                               subtitle: "Guns • loadout slots",
                               tint: .yellow, systemIcon: "cross.fill") {
                        GunArmoryView()
                    }
                }
            } else {
                VStack(spacing: 12) {
                    armoryCard(title: "HERO ARMORY",
                               subtitle: "Heroes • upgrades • droids",
                               tint: .cyan, systemIcon: "person.fill") {
                        HeroArmoryView()
                    }
                    armoryCard(title: "GUN ARMORY",
                               subtitle: "Guns • loadout slots",
                               tint: .yellow, systemIcon: "cross.fill") {
                        GunArmoryView()
                    }
                }
            }
        }
    }

    private func armoryCard<Destination: View>(
        title: String,
        subtitle: String,
        tint: Color,
        systemIcon: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemIcon)
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.12))
                    .overlay(Rectangle().stroke(tint.opacity(0.45), lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("◆ \(wallet.diamonds)")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.cyan)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(12)
            .background(.black.opacity(0.62))
            .clipShape(DiamondShopPixelShape(cut: 8))
            .overlay(DiamondShopPixelShape(cut: 8).stroke(tint.opacity(0.30), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            Haptics.shopTap()
            SoundEngine.shared.uiTap()
        })
    }

    private var footer: some View {
        // Trust / App Review row: EULA, support contact, and the
        // consumables restore note (consumables can't be restored —
        // say so upfront instead of failing review on it).
        HStack(spacing: 16) {
            trustLink("TERMS") { openURL(termsURL) }
            trustLink("SUPPORT") { openURL(supportURL) }
            trustLink("RESTORE") { showRestoreInfo = true }
        }
        .padding(.top, 2)
        .alert("About restores", isPresented: $showRestoreInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Diamonds are consumable: they are spent in-game and can't be restored. Unfinished purchases complete automatically — just reopen the shop while online. Charged but missing diamonds? Contact support with your receipt.")
        }
    }

    private func trustLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: {
            Haptics.shopTap()
            SoundEngine.shared.uiTap()
            action()
        }) {
            Text(title)
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .tracking(1.5)
                .underline()
                .foregroundStyle(.cyan.opacity(0.7))
        }
        .buttonStyle(.plain)
    }

    private func grantOverlay(amount: Int, bonus: Int) -> some View {
        VStack(spacing: 8) {
            Text("◆")
                .font(.system(size: 40))
                .foregroundStyle(.cyan)
                .shadow(color: .cyan, radius: 12)
                .scaleEffect(showGrant ? 1 : 0.5)
            Text("+\(amount) DIAMONDS")
                .font(.system(size: 18, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.white)
            if bonus > 0 {
                Text("INCLUDES +\(bonus) DAILY DEAL BONUS")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.yellow.opacity(0.15))
                    .overlay(Rectangle().stroke(.yellow.opacity(0.5), lineWidth: 1))
            }
            Text("ADDED TO YOUR WALLET")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(.cyan.opacity(0.8))
        }
        .padding(.horizontal, 30).padding(.vertical, 24)
        .background(.black.opacity(0.88))
        .clipShape(DiamondShopPixelShape(cut: 10))
        .overlay(DiamondShopPixelShape(cut: 10).stroke(.cyan.opacity(0.6), lineWidth: 2))
        .shadow(color: .cyan.opacity(0.3), radius: 20)
    }
}

// MARK: - Pack card

private struct PackCard: View {
    let product: Product
    let isDeal: Bool
    let dealBonus: Int
    let isBuying: Bool
    let buyDisabled: Bool
    let pressed: Bool
    let onBuy: () -> Void

    private var amount: Int { StoreService.diamonds(for: product.id) }
    private var bonus: Int? {
        StoreService.bonusPercent(for: product.id, priceUSD: product.price as Decimal?)
    }
    private var isWhale: Bool { amount >= 6_500 }

    var body: some View {
        Button(action: onBuy) {
            VStack(spacing: 6) {
            // Diamond emblem block.
            ZStack {
                Rectangle()
                    .fill(isDeal ? Color.yellow.opacity(0.20)
                          : isWhale ? Color.yellow.opacity(0.15)
                          : Color.cyan.opacity(0.10))
                    .frame(width: 60, height: 60)
                    .overlay(Rectangle().stroke(
                        isDeal ? .yellow : isWhale ? .yellow.opacity(0.6) : .cyan.opacity(0.45),
                        lineWidth: isDeal ? 2 : 1.5))
                VStack(spacing: 1) {
                    Text("◆")
                        .font(.system(size: 20, weight: .black))
                        .foregroundStyle(isDeal || isWhale ? .yellow : .cyan)
                    Text(compact(amount))
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
            Text("\(amount) ◆")
                .font(.system(size: 14, weight: .black, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
            if isDeal {
                Text("DEAL +\(dealBonus)%")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.yellow)
            } else if let bonus {
                Text("+\(bonus)%")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.green)
            } else {
                Text("STARTER")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.white.opacity(0.10))
            }
            Group {
                if isDeal {
                    Text("TODAY • \(amount + amount * dealBonus / 100) TOTAL")
                        .foregroundStyle(.yellow.opacity(0.9))
                } else if isWhale {
                    Text("BEST VALUE")
                        .foregroundStyle(.yellow.opacity(0.85))
                } else {
                    Text(product.displayName.uppercased())
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .font(.system(size: 8, weight: .black, design: .monospaced))
            .tracking(1)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            // Price tag look (the whole card buys — this is just the label).
            HStack {
                if isBuying {
                    ProgressView()
                        .tint(.black)
                        .scaleEffect(0.8)
                }
                Text(isBuying ? "BUYING…" : product.displayPrice)
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .monospacedDigit()
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(buyDisabled && !isBuying ? .gray : .yellow)
            }
            .frame(width: 156)
            .padding(12)
            .background(.black.opacity(0.62))
            .clipShape(DiamondShopPixelShape(cut: 8))
            .overlay(DiamondShopPixelShape(cut: 8).stroke(
                isDeal ? .yellow : isWhale ? .yellow.opacity(0.45) : .cyan.opacity(0.30),
                lineWidth: isDeal ? 2.5 : 2))
            .scaleEffect(pressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.25), value: pressed)
        }
        .buttonStyle(.plain)
        .disabled(buyDisabled)
        .accessibilityLabel("Buy \(amount) diamonds for \(product.displayPrice)")
    }

    private func compact(_ n: Int) -> String {
        n >= 1000 ? "\(n / 1000)k" : "\(n)"
    }
}

// MARK: - Pixel shape (local copy — armories each own theirs)

private struct DiamondShopPixelShape: Shape {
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

#Preview {
    NavigationStack { ShopView() }
}
