import StoreKit
import SwiftUI

/// Diamond shop. Pixel-deck styling to match armories:
/// dark command panels, chamfered corners, monospaced labels.
/// Prices always come from StoreKit (`product.displayPrice`) —
/// never hardcoded. Diamond amounts come from `StoreService`.
struct ShopView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = StoreService.shared
    @ObservedObject private var wallet = WalletStore.shared
    @State private var showGrant = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.10),
                                        Color.black],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                VStack(spacing: 10) {
                    header
                    if let error = store.lastError {
                        errorBanner(error)
                    }
                    if store.isLoading && store.products.isEmpty {
                        loadingView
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
                    grantOverlay(grant.amount)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .task {
            if store.products.isEmpty {
                await store.fetchProducts()
            }
        }
        .onChange(of: store.lastGrant?.productID) { _ in
            guard store.lastGrant != nil else { return }
            withAnimation { showGrant = true }
            SoundEngine.shared.uiTap()
            Task {
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                withAnimation { showGrant = false }
                store.clearGrant()
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                SoundEngine.shared.uiTap()
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Text("◀")
                        .font(.system(size: 11, weight: .black))
                    Text("BACK")
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .tracking(2)
                }
                .foregroundStyle(.cyan)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.black.opacity(0.6))
                .overlay(Rectangle().stroke(.cyan.opacity(0.45), lineWidth: 1))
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

    private var loadingView: some View {
        VStack(spacing: 8) {
            ProgressView()
                .tint(.cyan)
            Text("LOADING PRICES…")
                .font(.system(size: 11, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            LazyVGrid(columns: wide
                      ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                      : [GridItem(.flexible())],
                      spacing: 12) {
                ForEach(store.products, id: \.id) { product in
                    PackCard(product: product,
                             isBuying: store.purchasingProductID == product.id,
                             buyDisabled: store.purchasingProductID != nil) {
                        SoundEngine.shared.uiTap()
                        Task { await store.purchase(product) }
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }

    private var footer: some View {
        Text("CONSUMABLE • NO ADS • SECURED BY THE APP STORE")
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .tracking(1.2)
            .foregroundStyle(.white.opacity(0.35))
    }

    private func grantOverlay(_ amount: Int) -> some View {
        VStack(spacing: 8) {
            Text("◆")
                .font(.system(size: 40))
                .foregroundStyle(.cyan)
                .shadow(color: .cyan, radius: 12)
            Text("+\(amount) DIAMONDS")
                .font(.system(size: 18, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.white)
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
    let isBuying: Bool
    let buyDisabled: Bool
    let onBuy: () -> Void

    private var amount: Int { StoreService.diamonds(for: product.id) }
    private var bonus: Int? {
        StoreService.bonusPercent(for: product.id, priceUSD: product.price as Decimal?)
    }
    private var isWhale: Bool { amount >= 6_500 }

    var body: some View {
        HStack(spacing: 12) {
            // Diamond emblem block.
            ZStack {
                Rectangle()
                    .fill(isWhale ? Color.yellow.opacity(0.15) : Color.cyan.opacity(0.10))
                    .frame(width: 64, height: 64)
                    .overlay(Rectangle().stroke(
                        isWhale ? .yellow.opacity(0.6) : .cyan.opacity(0.45), lineWidth: 1.5))
                VStack(spacing: 1) {
                    Text("◆")
                        .font(.system(size: 22, weight: .black))
                        .foregroundStyle(isWhale ? .yellow : .cyan)
                    Text(compact(amount))
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(amount) DIAMONDS")
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(.white)
                    if let bonus {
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
                }
                if isWhale {
                    Text("BEST VALUE • WHALE PACK")
                        .font(.system(size: 8, weight: .black, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(.yellow.opacity(0.85))
                } else {
                    Text(product.displayName)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Button(action: onBuy) {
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
                .buttonStyle(.plain)
                .disabled(buyDisabled)
            }
        }
        .padding(12)
        .background(.black.opacity(0.62))
        .clipShape(DiamondShopPixelShape(cut: 8))
        .overlay(DiamondShopPixelShape(cut: 8).stroke(
            isWhale ? .yellow.opacity(0.45) : .cyan.opacity(0.30), lineWidth: 2))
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
