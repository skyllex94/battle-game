import SwiftUI

/// Daily-deal popup: pixel-deck card over a dimmed backdrop.
/// Shows max once per day (tracked in `DailyDealStore`), with a short
/// delay so it lands after the menu settles instead of on launch frame.
struct DailyDealPopup: View {
    @ObservedObject private var deals = DailyDealStore.shared

    let onViewDeal: () -> Void
    let onLater: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.65)
                .ignoresSafeArea()
                .onTapGesture { dismissLater() }
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("◈")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(.yellow)
                    Text("DAILY DEAL")
                        .font(.system(size: 15, weight: .black, design: .monospaced))
                        .tracking(3)
                        .foregroundStyle(.white)
                    Spacer()
                    TimelineView(.animation(minimumInterval: 1.0)) { timeline in
                        Text(DailyDealStore.countdownString(
                            seconds: DailyDealStore.secondsUntilMidnight(now: timeline.date)))
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.yellow)
                    }
                }
                Rectangle()
                    .fill(.yellow.opacity(0.4))
                    .frame(height: 1)
                HStack(spacing: 12) {
                    ZStack {
                        Rectangle()
                            .fill(Color.yellow.opacity(0.18))
                            .frame(width: 72, height: 72)
                            .overlay(Rectangle().stroke(.yellow, lineWidth: 2))
                        VStack(spacing: 1) {
                            Text("◆")
                                .font(.system(size: 24, weight: .black))
                                .foregroundStyle(.yellow)
                            Text(compact(deals.today.baseDiamonds))
                                .font(.system(size: 12, weight: .black, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("+\(deals.today.bonusPercent)% BONUS TODAY")
                            .font(.system(size: 14, weight: .black, design: .monospaced))
                            .foregroundStyle(.yellow)
                        Text("GET \(deals.today.totalDiamonds) DIAMONDS")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(.white)
                        Text("BONUS APPLIED AUTOMATICALLY AT CHECKOUT")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    Button {
                        Haptics.shopTap()
                        SoundEngine.shared.uiTap()
                        deals.markPopupSeen()
                        onViewDeal()
                    } label: {
                        Text("VIEW DEAL ◆")
                            .font(.system(size: 13, weight: .black, design: .monospaced))
                            .tracking(1.5)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(.yellow)
                    }
                    .buttonStyle(.plain)
                    Button {
                        dismissLater()
                    } label: {
                        Text("LATER")
                            .font(.system(size: 13, weight: .black, design: .monospaced))
                            .tracking(1.5)
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(.white.opacity(0.08))
                            .overlay(Rectangle().stroke(.white.opacity(0.25), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .background(.black.opacity(0.92))
            .clipShape(DealPixelShape(cut: 10))
            .overlay(DealPixelShape(cut: 10).stroke(.yellow.opacity(0.6), lineWidth: 2))
            .shadow(color: .yellow.opacity(0.25), radius: 24)
            .padding(.horizontal, 40)
        }
    }

    private func dismissLater() {
        Haptics.shopTap()
        SoundEngine.shared.uiTap()
        deals.markPopupSeen()
        onLater()
    }

    private func compact(_ n: Int) -> String {
        n >= 1000 ? "\(n / 1000)k" : "\(n)"
    }
}

private struct DealPixelShape: Shape {
    var cut: CGFloat = 10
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
    DailyDealPopup(onViewDeal: {}, onLater: {})
}
