import SwiftUI

/// Shared armory nav bar — the single source of truth for the hero +
/// gun armories. Same order, same chrome, same metrics everywhere:
/// BACK | TITLE | readiness | … | diamond wallet | +GET.
struct ArmoryNavBar: View {
    let title: String
    let unlocked: Int
    let total: Int
    let diamonds: Int
    let onBack: () -> Void

    /// Bar cells keep a fixed height; widths are tuned per element so
    /// text never touches the edges — READY runs wide, GET stays slim.
    private let cellHeight: CGFloat = 30
    private let backWidth: CGFloat = 66
    private let readyWidth: CGFloat = 100
    private let balanceWidth: CGFloat = 72
    private let getWidth: CGFloat = 56

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Text("BACK")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.cyan)
                    .frame(width: backWidth, height: cellHeight)
                    .background(.black.opacity(0.7))
                    .clipShape(ArmoryBarPixelShape(cut: 6))
                    .overlay(ArmoryBarPixelShape(cut: 6).stroke(.cyan.opacity(0.6), lineWidth: 2))
            }
            .buttonStyle(.plain)
            Text(title)
                .font(.system(size: 12, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text("\(unlocked)/\(total) READY")
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .tracking(1)
                .monospacedDigit()
                .foregroundStyle(.yellow)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: readyWidth, height: cellHeight)
                .background(.black.opacity(0.6))
                .overlay(Rectangle().stroke(.yellow.opacity(0.45), lineWidth: 1))
            HStack(spacing: 3) {
                Text("◆")
                    .font(.system(size: 9, weight: .black))
                    .foregroundStyle(.cyan)
                Text("\(diamonds)")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: balanceWidth, height: cellHeight)
            .background(.black.opacity(0.6))
            .overlay(Rectangle().stroke(.cyan.opacity(0.45), lineWidth: 1))
            NavigationLink {
                ShopView()
            } label: {
                Text("+ GET")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.black)
                    .frame(width: getWidth, height: cellHeight)
                    .background(.cyan)
                    .clipShape(ArmoryBarPixelShape(cut: 6))
                    .overlay(ArmoryBarPixelShape(cut: 6).stroke(.white.opacity(0.6), lineWidth: 2))
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                SoundEngine.shared.uiTap()
            })
        }
    }
}

/// Chamfered pixel shape, local so this bar never depends on either
/// armory's private chrome.
private struct ArmoryBarPixelShape: Shape {
    var cut: CGFloat = 6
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
    ArmoryNavBar(title: "HERO ARMORY", unlocked: 3, total: 12, diamonds: 1250, onBack: {})
        .padding()
        .background(.black)
}
