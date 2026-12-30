import SwiftUI

/// Top-center lane minimap: chunky pixel-art strip with stepped territory
/// blocks, hard-square structure marks (blue = you, red = enemy), square
/// unit pixels, a pixel-diamond hero, and a hard viewport box showing what
/// the camera currently sees. Driven by a MinimapSnapshot polled at ~7Hz.
/// No rounded corners, no gradients, no blur — crisp squares and thin team
/// glows only. Bases glow in their team colour, the viewport reads cyan,
/// the hero diamond pulses white, and a fallen player HQ dims its mark.
struct MinimapView: View {
    let snap: MinimapSnapshot
    /// Lane strip width. The HUD embeds a compact 160pt version on narrow
    /// screens (via ViewThatFits); defaults to the slim 230pt strip.
    var stripWidth: CGFloat = 230
    private let stripHeight: CGFloat = 28
    private let inset: CGFloat = 7

    private func x(_ worldX: CGFloat) -> CGFloat {
        if snap.levelWidth <= 0 { return 0 }
        let frac: CGFloat = worldX / snap.levelWidth
        return frac * stripWidth
    }

    private var viewportWidth: CGFloat {
        let frac: CGFloat = snap.viewWidth / snap.levelWidth
        return max(8.0, frac * stripWidth)
    }

    var body: some View {
        ZStack {
            // Outer shell: pixel-cut panel + hard 1px border, with a faint
            // cyan cast so the map reads as friendly hardware.
            ShopPixelShape(cut: 5)
                .fill(.black.opacity(0.72))
                .frame(width: stripWidth + 14, height: stripHeight + 8)
            ShopPixelShape(cut: 5)
                .stroke(.cyan.opacity(0.35), lineWidth: 1)
                .frame(width: stripWidth + 14, height: stripHeight + 8)

            // Territory blocks: hard blue home / dark mid / hard red home.
            // Stepped segments, not a gradient — pixel style.
            HStack(spacing: 0) {
                Rectangle()
                    .fill(.blue.opacity(0.32))
                    .frame(width: stripWidth * 0.30)
                Rectangle()
                    .fill(.white.opacity(0.05))
                    .frame(width: stripWidth * 0.40)
                Rectangle()
                    .fill(.red.opacity(0.32))
                    .frame(width: stripWidth * 0.30)
            }
            .frame(width: stripWidth, height: 10)
            .position(x: inset + stripWidth / 2, y: stripHeight - 5)

            // Ground line: chunky 2px pixel row with quarter ticks so
            // distances read at a glance.
            Rectangle()
                .fill(.white.opacity(0.35))
                .frame(width: stripWidth, height: 2)
                .position(x: inset + stripWidth / 2, y: stripHeight - 2)
            ForEach([0.25, 0.5, 0.75], id: \.self) { frac in
                Rectangle()
                    .fill(.white.opacity(frac == 0.5 ? 0.6 : 0.28))
                    .frame(width: 2, height: frac == 0.5 ? 6 : 4)
                    .position(x: inset + stripWidth * frac, y: stripHeight - 2)
            }

            // Viewport box (what the camera sees): hard square, cyan border
            // so the player's window pops off the territory blocks.
            ZStack {
                Rectangle().fill(.cyan.opacity(0.10))
                Rectangle().stroke(.cyan.opacity(0.85), lineWidth: 1)
            }
            .frame(width: viewportWidth, height: stripHeight - 8)
                .position(x: inset + x(snap.cameraX), y: (stripHeight + 8) / 2 - 1)
                .allowsHitTesting(false)

            // Bases (8px squares, team glow, dimmed when rubble) +
            // towers (5px squares, two per side).
            minimapMark(worldX: snap.playerBaseX, size: 8,
                        color: snap.playerHQAlive ? .blue : .gray,
                        glow: snap.playerHQAlive ? .blue : .clear)
            ForEach(snap.playerTowerXs, id: \.self) { tx in
                minimapMark(worldX: tx, size: 5, color: .blue, glow: .blue)
            }
            ForEach(snap.enemyTowerXs, id: \.self) { tx in
                minimapMark(worldX: tx, size: 5, color: .red, glow: .red)
            }
            minimapMark(worldX: snap.enemyBaseX, size: 8, color: .red, glow: .red)

            // Unit pixels: player army (cyan) + enemy marchers (pink-red).
            // Hard 3px squares with a dark separator so packs read as
            // individual pixels instead of one glowing blob.
            ForEach(snap.allyXs.indices, id: \.self) { i in
                Rectangle()
                    .fill(.cyan)
                    .frame(width: 3, height: 3)
                    .overlay(Rectangle().stroke(.black.opacity(0.6), lineWidth: 0.5))
                    .position(x: inset + x(snap.allyXs[i]), y: stripHeight - 11)
            }
            ForEach(snap.enemyXs.indices, id: \.self) { i in
                Rectangle()
                    .fill(Color(red: 1, green: 0.35, blue: 0.4))
                    .frame(width: 3, height: 3)
                    .overlay(Rectangle().stroke(.black.opacity(0.6), lineWidth: 0.5))
                    .position(x: inset + x(snap.enemyXs[i]), y: stripHeight - 11)
            }

            // Hero pixel-diamond: white square rotated 45° on a black
            // backing pixel, with a soft white halo so it stays the
            // brightest thing on the strip.
            ZStack {
                Rectangle()
                    .fill(.white.opacity(0.35))
                    .frame(width: 11, height: 11)
                Rectangle()
                    .fill(.black.opacity(0.9))
                    .frame(width: 9, height: 9)
                Rectangle()
                    .fill(.white)
                    .frame(width: 6, height: 6)
            }
            .rotationEffect(.degrees(45))
            .position(x: inset + x(snap.heroX), y: stripHeight - 11)
        }
        .frame(width: stripWidth + 14, height: stripHeight + 8)
    }

    private func minimapMark(worldX: CGFloat, size: CGFloat,
                             color: Color, glow: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(Rectangle().stroke(.black.opacity(0.55), lineWidth: 1))
            .shadow(color: glow.opacity(0.8), radius: 2.5)
            .position(x: inset + x(worldX), y: stripHeight - 7)
    }
}
