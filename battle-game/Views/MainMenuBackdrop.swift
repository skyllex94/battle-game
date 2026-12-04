import SwiftUI

/// Original main-menu backdrop: "Muster at Dusk".
///
/// Humanity's staging ground on Emra the night before the push — a ringed
/// giant hangs over the fleet anchorage while dropships burn down through
/// the dusk, and our troops mass on the forward ridge: marching ranks,
/// sentry mechs, snapping banners, braziers against the dark. Everything
/// is hard-edged rects + gradients, deterministic so it never pops.
struct MainMenuBackdropView: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12)) { timeline in
            Canvas { ctx, size in
                MainMenuBackdrop.draw(ctx: &ctx, size: size,
                                      t: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }
}

enum MainMenuBackdrop {
    static func draw(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = size.width
        let h = size.height
        let gy = h * 0.70 // base ground line
        sky(ctx: &ctx, w: w, h: h, gy: gy, t: t)
        giant(ctx: &ctx, w: w, h: h, t: t)
        moon(ctx: &ctx, at: CGPoint(x: w * 0.10, y: h * 0.16), r: 13, t: t)
        fleet(ctx: &ctx, w: w, h: h, t: t)
        dropships(ctx: &ctx, w: w, h: h, gy: gy, t: t)
        farRidge(ctx: &ctx, w: w, h: h, gy: gy, t: t)
        base(ctx: &ctx, w: w, h: h, gy: gy, t: t)
        forwardBase(ctx: &ctx, w: w, h: h, t: t)
        ash(ctx: &ctx, w: w, h: h, t: t)
        scanlines(ctx: &ctx, size: size)
        vignette(ctx: &ctx, size: size)
    }

    // MARK: - Sky

    private static func sky(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat,
                            gy: CGFloat, t: Double) {
        ctx.fill(Path(CGRect(origin: .zero, size: CGSize(width: w, height: h))),
                 with: .linearGradient(
                    Gradient(colors: [Color(red: 0.012, green: 0.020, blue: 0.060),
                                      Color(red: 0.045, green: 0.085, blue: 0.190),
                                      Color(red: 0.150, green: 0.140, blue: 0.300),
                                      Color(red: 0.420, green: 0.220, blue: 0.220)]),
                    startPoint: .zero, endPoint: CGPoint(x: w * 0.25, y: gy)))
        // Amber glow sitting on the horizon behind the base.
        ctx.fill(Path(CGRect(x: 0, y: gy - h * 0.16, width: w, height: h * 0.16)),
                 with: .linearGradient(
                    Gradient(colors: [.clear,
                                      Color(red: 1.0, green: 0.55, blue: 0.25, opacity: 0.28)]),
                    startPoint: CGPoint(x: 0, y: gy - h * 0.16),
                    endPoint: CGPoint(x: 0, y: gy)))
        // Stars, twinkling, only in the upper sky.
        for i in 0..<120 {
            let sx = CGFloat(hash(i, 11) % 1000) / 1000 * w
            let sy = CGFloat(hash(i, 23) % 1000) / 1000 * h * 0.52
            let tw = 0.25 + 0.60 * (sin(t * 1.7 + Double(i) * 1.93) + 1) / 2
            let s: CGFloat = i % 9 == 0 ? 3 : 2
            px(ctx: &ctx, x: sx, y: sy, w: s, h: s, color: .white.opacity(tw * 0.7))
        }
        // Occasional shooting star, upper left.
        let cyc = t.truncatingRemainder(dividingBy: 9)
        if cyc < 1.1 {
            let k = cyc / 1.1
            let mx = w * 0.35 - k * w * 0.22
            let my = h * 0.08 + k * h * 0.10
            for j in 0..<7 {
                let f = CGFloat(j) / 7
                px(ctx: &ctx, x: mx + f * 22, y: my - f * 10, w: 3, h: 2,
                   color: .white.opacity(0.55 * (1 - f) * (1 - k * 0.5)))
            }
        }
    }

    // MARK: - Ringed giant + moon

    private static func giant(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        let r = min(w, h) * 0.155
        let c = CGPoint(x: w * 0.80, y: h * 0.21)
        // Halo breathing.
        let breathe = 1 + 0.025 * sin(t * 0.9)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.6 * breathe, y: c.y - r * 1.6 * breathe,
                                        width: r * 3.2 * breathe, height: r * 3.2 * breathe)),
                 with: .radialGradient(
                    Gradient(colors: [Color(red: 0.45, green: 0.35, blue: 0.65, opacity: 0.30), .clear]),
                    center: c, startRadius: 0, endRadius: r * 1.6 * breathe))
        // Pixel disc: scan rows, chord-clipped, banded teal/violet.
        var row = -r
        while row <= r {
            let half = sqrt(max(0, r * r - row * row))
            let qHalf = (half / 3).rounded(.down) * 3
            if qHalf > 0 {
                let band = Int((row / r * 3).rounded())
                let base: Color
                switch band {
                case -3, 3: base = Color(red: 0.30, green: 0.22, blue: 0.42)
                case -2, 2: base = Color(red: 0.38, green: 0.30, blue: 0.55)
                case -1, 1: base = Color(red: 0.30, green: 0.42, blue: 0.58)
                default: base = Color(red: 0.45, green: 0.52, blue: 0.68)
                }
                let shimmer = 0.92 + 0.08 * sin(t * 0.7 + Double(band) * 2.1)
                px(ctx: &ctx, x: c.x - qHalf, y: c.y + row, w: qHalf * 2, h: 3,
                   color: base.opacity(shimmer))
            }
            row += 3
        }
        // Nightside shade, lower right.
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                 with: .radialGradient(
                    Gradient(colors: [.clear,
                                      Color(red: 0.02, green: 0.02, blue: 0.08, opacity: 0.55)]),
                    center: CGPoint(x: c.x + r * 0.55, y: c.y + r * 0.55),
                    startRadius: r * 0.2, endRadius: r * 1.3))
        // Thin bright limb on the sun side.
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r - 1, y: c.y - r - 1,
                                           width: (r + 1) * 2, height: (r + 1) * 2)),
                   with: .color(Color(red: 0.75, green: 0.85, blue: 1.0, opacity: 0.5)),
                   lineWidth: 2)
        // Tilted ring: back bar, then front bar over the disc.
        ringBar(ctx: &ctx, c: c, r: r, tilt: 0.42, front: false)
        ringBar(ctx: &ctx, c: c, r: r, tilt: 0.42, front: true)
    }

    private static func ringBar(ctx: inout GraphicsContext, c: CGPoint, r: CGFloat,
                                tilt: Double, front: Bool) {
        // Ring as a rotated band: sample along its length, skip the hidden
        // half (behind the disc for `front == false`, outer span otherwise).
        let len = r * 2.1
        let dx = cos(tilt), dy = sin(tilt)
        var s = -len / 2
        while s <= len / 2 {
            let x = c.x + CGFloat(s * dx)
            let y = c.y + CGFloat(s * dy) + (front ? r * 0.38 : -r * 0.38)
            let overDisc = (x - c.x) * (x - c.x) + (y - c.y) * (y - c.y) < r * r * (front ? 1.15 : 0.55)
            if front ? overDisc : !overDisc {
                let edge = abs(s) > len / 2 - 4
                px(ctx: &ctx, x: x - 2, y: y - 1, w: 4, h: 2,
                   color: Color(red: 0.80, green: 0.75, blue: 0.85,
                                opacity: front ? (edge ? 0.85 : 0.55) : 0.30))
            }
            s += 4
        }
    }

    private static func moon(ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, t: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 2, y: c.y - r * 2, width: r * 4, height: r * 4)),
                 with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.18), .clear]),
                    center: c, startRadius: 0, endRadius: r * 2))
        px(ctx: &ctx, x: c.x - r, y: c.y - r, w: r * 2, h: r * 2,
           color: Color(red: 0.72, green: 0.74, blue: 0.80))
        px(ctx: &ctx, x: c.x - r * 0.4, y: c.y - r * 0.3, w: r * 0.5, h: r * 0.5,
           color: Color(red: 0.55, green: 0.57, blue: 0.64))
        px(ctx: &ctx, x: c.x + r * 0.2, y: c.y + r * 0.35, w: r * 0.35, h: r * 0.35,
           color: Color(red: 0.58, green: 0.60, blue: 0.67))
        let blink = 0.5 + 0.5 * sin(t * 2.2)
        px(ctx: &ctx, x: c.x + r + 2, y: c.y - r - 4, w: 2, h: 2,
           color: Color.red.opacity(0.4 + 0.5 * blink))
    }

    // MARK: - Fleet anchorage + descending dropships

    private static func fleet(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        // Supercarrier + 2 escorts drift slowly across the high sky.
        let span = w + 460
        let fx = CGFloat((t * 9).truncatingRemainder(dividingBy: Double(span))) - 230
        let fy = h * 0.115 + sin(t * 0.5) * 3
        carrier(ctx: &ctx, at: CGPoint(x: fx, y: fy), s: 1, t: t)
        carrier(ctx: &ctx, at: CGPoint(x: fx - 190, y: fy + 34), s: 0.55, t: t + 2)
        carrier(ctx: &ctx, at: CGPoint(x: fx + 230, y: fy - 26), s: 0.4, t: t + 4)
    }

    private static func carrier(ctx: inout GraphicsContext, at p: CGPoint, s: CGFloat, t: Double) {
        let hull = Color(red: 0.55, green: 0.60, blue: 0.70)
        let dark = Color(red: 0.24, green: 0.27, blue: 0.36)
        let L = 120 * s
        px(ctx: &ctx, x: p.x - L / 2, y: p.y - 4 * s, w: L, h: 8 * s, color: hull)
        px(ctx: &ctx, x: p.x + L / 2 - 14 * s, y: p.y - 4 * s, w: 14 * s, h: 8 * s, color: dark)
        px(ctx: &ctx, x: p.x - L * 0.15, y: p.y - 12 * s, w: 16 * s, h: 8 * s, color: dark)
        // Deck lights marching toward the bow.
        var lx = p.x - L / 2 + 6 * s
        var k = 0
        while lx < p.x + L / 2 - 16 * s {
            let on = (Int(t * 3) + k) % 4 < 3
            px(ctx: &ctx, x: lx, y: p.y - 6 * s, w: 3 * s, h: 2 * s,
               color: on ? .cyan.opacity(0.9) : .cyan.opacity(0.25))
            lx += 12 * s; k += 1
        }
        // Engine wall breathing blue.
        for i in 0..<3 {
            let fl = (10 + sin(t * 22 + Double(i) * 1.7 + p.x * 0.01) * 4) * s
            px(ctx: &ctx, x: p.x - L / 2 - fl, y: p.y - 3 * s + CGFloat(i) * 3 * s,
               w: fl, h: 2 * s, color: Color(red: 0.45, green: 0.75, blue: 1.0, opacity: 0.9))
        }
        if Int(t * 1.6 + Double(Int(p.x) % 7)) % 2 == 0 {
            px(ctx: &ctx, x: p.x + 2 * s, y: p.y - 16 * s, w: 3 * s, h: 3 * s, color: .red)
        }
    }

    private static func dropships(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat,
                                  gy: CGFloat, t: Double) {
        // Three wedges burning down on staggered loops, then holding short
        // of the pad before the loop resets high.
        let lanes: [(Double, Double, Double)] = [(0.30, 0, 16), (0.52, 5.5, 13), (0.68, 10.5, 18)]
        for (fx, off, cyc) in lanes {
            let k = ((t + off).truncatingRemainder(dividingBy: cyc)) / cyc
            let eased = 1 - pow(1 - k, 2)
            let x = w * CGFloat(fx) + sin(t * 0.6 + off) * 8
            let y = -30 + eased * (gy - h * 0.10 + 30)
            if y > gy - h * 0.10 { continue }
            // Heat trail above the wedge.
            var trail = 0
            while trail < 5 {
                let ty = y - 12 - CGFloat(trail) * 12
                if ty < -10 { break }
                px(ctx: &ctx, x: x - 3, y: ty, w: 6, h: 9 - CGFloat(trail),
                   color: Color(red: 1.0, green: 0.6, blue: 0.25, opacity: 0.30 - Double(trail) * 0.05))
                trail += 1
            }
            let hull = Color(red: 0.60, green: 0.64, blue: 0.72)
            px(ctx: &ctx, x: x - 13, y: y, w: 26, h: 7, color: hull)
            px(ctx: &ctx, x: x - 6, y: y - 5, w: 12, h: 5, color: hull)
            px(ctx: &ctx, x: x - 11, y: y + 2, w: 4, h: 3,
               color: Color(red: 1.0, green: 0.75, blue: 0.4, opacity: 0.9))
            px(ctx: &ctx, x: x + 7, y: y + 2, w: 4, h: 3,
               color: Color(red: 1.0, green: 0.75, blue: 0.4, opacity: 0.9))
            let flick = 0.7 + 0.3 * sin(t * 26 + off)
            px(ctx: &ctx, x: x - 4, y: y + 7, w: 8, h: CGFloat(4 + 5 * flick),
               color: Color(red: 1.0, green: 0.62, blue: 0.2, opacity: 0.85))
        }
    }

    // MARK: - Far ridge + colony lights

    private static func farRidge(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat,
                                 gy: CGFloat, t: Double) {
        var x: CGFloat = -8
        var ridge = Path()
        ridge.move(to: CGPoint(x: -8, y: gy + 2))
        while x <= w + 8 {
            let n = sin(Double(x) * 0.011 + 0.7) * 0.55
                + sin(Double(x) * 0.029 + 2.4) * 0.30
                + sin(Double(x) * 0.063 + 1.1) * 0.15
            ridge.addLine(to: CGPoint(x: x, y: gy - h * 0.055 * CGFloat((n + 1) / 2)))
            x += 10
        }
        ridge.addLine(to: CGPoint(x: w + 8, y: gy + 2))
        ridge.closeSubpath()
        ctx.fill(ridge, with: .color(Color(red: 0.10, green: 0.10, blue: 0.20)))
        // Distant colony windows blinking awake.
        for i in 0..<26 {
            let lx = CGFloat(hash(i, 311) % 1000) / 1000 * w
            let ly = gy - CGFloat(hash(i, 313) % 1000) / 1000 * h * 0.045 - 2
            let tw = (sin(t * 1.8 + Double(i) * 2.4) + 1) / 2
            px(ctx: &ctx, x: lx, y: ly, w: 2, h: 2,
               color: Color(red: 1.0, green: 0.8, blue: 0.5, opacity: 0.25 + 0.5 * tw))
        }
    }

    // MARK: - Forward base

    private static func base(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat,
                             gy: CGFloat, t: Double) {
        // Ground: trampled dust falling into night.
        ctx.fill(Path(CGRect(x: 0, y: gy, width: w, height: h - gy)),
                 with: .linearGradient(
                    Gradient(colors: [Color(red: 0.23, green: 0.16, blue: 0.13),
                                      Color(red: 0.05, green: 0.05, blue: 0.08)]),
                    startPoint: CGPoint(x: 0, y: gy), endPoint: CGPoint(x: 0, y: h)))
        // Taxiway light line converging on the pad.
        for k in 0...8 {
            var p = Path()
            p.move(to: CGPoint(x: w * 0.5, y: gy + 4))
            p.addLine(to: CGPoint(x: CGFloat(k) / 8 * w * 1.6 - w * 0.3, y: h))
            ctx.stroke(p, with: .color(Color.yellow.opacity(0.08)), lineWidth: 1)
        }
        // Finished dome (west) + half-built dome with crane (mid).
        dome(ctx: &ctx, c: CGPoint(x: w * 0.66, y: gy + 26), r: 40, finished: true, t: t)
        dome(ctx: &ctx, c: CGPoint(x: w * 0.84, y: gy + 30), r: 34, finished: false, t: t)
        crane(ctx: &ctx, base: CGPoint(x: w * 0.84 + 42, y: gy + 62), t: t)
        // Hab block with lit windows (east).
        hab(ctx: &ctx, origin: CGPoint(x: w * 0.90, y: gy + 10), wdt: 76, hgt: 44, t: t)
        // Signal mast with sweeping searchlight + red crown blink.
        let mx = w * 0.58
        px(ctx: &ctx, x: mx - 1, y: gy - 66, w: 3, h: 66,
           color: Color(red: 0.35, green: 0.37, blue: 0.45))
        let sweep = sin(t * 0.4) * 0.65
        let tip = CGPoint(x: mx + CGFloat(sin(Double(sweep))) * 260,
                          y: gy - 66 - CGFloat(cos(Double(sweep))) * 260)
        var beam = Path()
        beam.move(to: CGPoint(x: mx - 2, y: gy - 66))
        beam.addLine(to: CGPoint(x: mx + 2, y: gy - 66))
        beam.addLine(to: CGPoint(x: tip.x + 15, y: tip.y))
        beam.addLine(to: CGPoint(x: tip.x - 15, y: tip.y))
        beam.closeSubpath()
        ctx.fill(beam, with: .color(Color.white.opacity(0.06)))
        if Int(t * 1.6) % 2 == 0 {
            px(ctx: &ctx, x: mx - 3, y: gy - 72, w: 7, h: 7, color: .red)
        }
        // Landing pad with chasing edge lights + engine glow pool.
        let padX = w * 0.40
        px(ctx: &ctx, x: padX - 42, y: gy + 34, w: 84, h: 7,
           color: Color(red: 0.25, green: 0.26, blue: 0.30))
        px(ctx: &ctx, x: padX - 42, y: gy + 34, w: 84, h: 2, color: .yellow.opacity(0.75))
        for i in 0..<5 {
            let lx = padX - 34 + CGFloat(i) * 17
            let chase = (Int(t * 5) + i) % 5 < 2
            px(ctx: &ctx, x: lx, y: gy + 30, w: 5, h: 5,
               color: chase ? .yellow : .red.opacity(0.4))
        }
        // Parked interceptor on the pad, canopy lit.
        px(ctx: &ctx, x: padX - 24, y: gy + 22, w: 48, h: 8,
           color: Color(red: 0.55, green: 0.59, blue: 0.67))
        px(ctx: &ctx, x: padX - 6, y: gy + 16, w: 16, h: 6,
           color: Color(red: 0.65, green: 0.85, blue: 1.0, opacity: 0.9))
        px(ctx: &ctx, x: padX + 24, y: gy + 24, w: 8, h: 3, color: .white.opacity(0.8))
        // Fuel drums + crates by the pad.
        px(ctx: &ctx, x: padX + 52, y: gy + 20, w: 13, h: 13,
           color: Color(red: 0.42, green: 0.40, blue: 0.30))
        px(ctx: &ctx, x: padX + 52, y: gy + 20, w: 13, h: 2, color: .white.opacity(0.3))
        px(ctx: &ctx, x: padX + 67, y: gy + 24, w: 8, h: 9,
           color: Color(red: 0.50, green: 0.30, blue: 0.18))
    }

    private static func dome(ctx: inout GraphicsContext, c: CGPoint, r: CGFloat,
                             finished: Bool, t: Double) {
        px(ctx: &ctx, x: c.x - r, y: c.y - r, w: r * 2, h: r,
           color: Color(red: 0.13, green: 0.14, blue: 0.20))
        px(ctx: &ctx, x: c.x - r, y: c.y - r, w: r * 2, h: 3,
           color: Color(red: 0.45, green: 0.70, blue: 0.90, opacity: 0.7))
        // Lit shutters.
        for i in 0..<5 {
            let wx = c.x - r + 8 + CGFloat(i) * (r * 2 - 16) / 4
            let lit = (hash(i, Int(t * 0.6)) % 4) != 0
            px(ctx: &ctx, x: wx, y: c.y - r * 0.55, w: 6, h: 9,
               color: lit ? Color(red: 1.0, green: 0.82, blue: 0.5, opacity: 0.9)
                          : .black.opacity(0.5))
        }
        if !finished {
            // Open crown + welding sparks on the unfinished dome.
            px(ctx: &ctx, x: c.x - 10, y: c.y - r - 6, w: 20, h: 7,
               color: Color(red: 0.10, green: 0.11, blue: 0.16))
            if Int(t * 3) % 2 == 0 {
                for i in 0..<4 {
                    px(ctx: &ctx, x: c.x + CGFloat(hash(i, Int(t * 3)) % 24) - 12,
                       y: c.y - r - 12 - CGFloat(i * 4), w: 2, h: 2, color: .yellow)
                }
            }
        }
    }

    private static func crane(ctx: inout GraphicsContext, base p: CGPoint, t: Double) {
        px(ctx: &ctx, x: p.x - 2, y: p.y - 70, w: 4, h: 70,
           color: Color(red: 0.45, green: 0.40, blue: 0.30))
        let sway = sin(t * 0.8) * 4
        px(ctx: &ctx, x: p.x - 2, y: p.y - 70, w: 44 + sway, h: 4,
           color: Color(red: 0.45, green: 0.40, blue: 0.30))
        px(ctx: &ctx, x: p.x + 38 + sway, y: p.y - 66, w: 2, h: 18,
           color: Color(red: 0.60, green: 0.58, blue: 0.55))
        px(ctx: &ctx, x: p.x + 32 + sway, y: p.y - 48, w: 14, h: 8,
           color: Color(red: 0.42, green: 0.40, blue: 0.32))
        if Int(t * 1.4) % 2 == 0 {
            px(ctx: &ctx, x: p.x - 3, y: p.y - 74, w: 5, h: 5, color: .red.opacity(0.9))
        }
    }

    private static func hab(ctx: inout GraphicsContext, origin o: CGPoint,
                            wdt: CGFloat, hgt: CGFloat, t: Double) {
        px(ctx: &ctx, x: o.x, y: o.y, w: wdt, h: hgt,
           color: Color(red: 0.12, green: 0.13, blue: 0.20))
        var r = 0
        var yy = o.y + 7
        while yy < o.y + hgt - 7 {
            var xx = o.x + 7
            while xx < o.x + wdt - 7 {
                let on = (hash(r, 77 + Int(t * 0.4)) % 3) != 0
                px(ctx: &ctx, x: xx, y: yy, w: 6, h: 6,
                   color: on ? Color(red: 1.0, green: 0.82, blue: 0.55, opacity: 0.85)
                             : .black.opacity(0.5))
                xx += 11; r += 1
            }
            yy += 11
        }
    }

    // MARK: - Forward base (foreground)

    /// Forward operating base on the near rise: perimeter wall with gun
    /// turrets, a rotating radar dish, parked dropships, fuel depot and
    /// floodlights — the hardware waiting on the push, no troops.
    private static func forwardBase(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        let top = h * 0.84
        // Dark rise rooted at the bottom corners.
        var hill = Path()
        hill.move(to: CGPoint(x: -10, y: h + 10))
        hill.addLine(to: CGPoint(x: -10, y: top + 14))
        hill.addLine(to: CGPoint(x: w * 0.30, y: top))
        hill.addLine(to: CGPoint(x: w * 0.62, y: top + 8))
        hill.addLine(to: CGPoint(x: w + 10, y: top - 6))
        hill.addLine(to: CGPoint(x: w + 10, y: h + 10))
        hill.closeSubpath()
        ctx.fill(hill, with: .color(Color(red: 0.035, green: 0.045, blue: 0.055)))
        // Rim light along the crest.
        var rx: CGFloat = 0
        while rx <= w {
            let crest = top + 8 * sin(rx / w * 3.1)
            px(ctx: &ctx, x: rx, y: crest, w: 8, h: 2,
               color: Color(red: 0.85, green: 0.45, blue: 0.30, opacity: 0.35))
            rx += 8
        }
        let gy = top + 30
        // Perimeter wall with crenellations + a lit gate at center.
        wall(ctx: &ctx, w: w, y: gy, t: t)
        // Hardware on the rise, west to east.
        fuelDepot(ctx: &ctx, base: CGPoint(x: w * 0.09, y: gy + 44), t: t)
        turret(ctx: &ctx, base: CGPoint(x: w * 0.24, y: gy + 10), t: t, seed: 0)
        floodlight(ctx: &ctx, base: CGPoint(x: w * 0.335, y: gy + 46), t: t, seed: 1)
        radar(ctx: &ctx, base: CGPoint(x: w * 0.44, y: gy + 40), t: t)
        parkedDropship(ctx: &ctx, base: CGPoint(x: w * 0.66, y: gy + 44), t: t, seed: 0)
        parkedDropship(ctx: &ctx, base: CGPoint(x: w * 0.80, y: gy + 48), t: t, seed: 2, small: true)
        turret(ctx: &ctx, base: CGPoint(x: w * 0.90, y: gy + 8), t: t, seed: 3)
        floodlight(ctx: &ctx, base: CGPoint(x: w * 0.585, y: gy + 48), t: t, seed: 5)
        // Supply clutter along the wall.
        crates(ctx: &ctx, at: CGPoint(x: w * 0.16, y: gy + 40), seed: 3)
        crates(ctx: &ctx, at: CGPoint(x: w * 0.74, y: gy + 46), seed: 8)
    }

    /// Perimeter wall: steel body, crenellated crown, hazard base stripe,
    /// and a gate with alternating guide lights.
    private static func wall(ctx: inout GraphicsContext, w: CGFloat, y: CGFloat, t: Double) {
        let steel = Color(red: 0.16, green: 0.17, blue: 0.22)
        let edge = Color(red: 0.38, green: 0.40, blue: 0.48)
        px(ctx: &ctx, x: 0, y: y, w: w, h: 14, color: steel)
        px(ctx: &ctx, x: 0, y: y, w: w, h: 2, color: edge.opacity(0.8))
        var cx: CGFloat = 4
        while cx < w - 4 {
            // Gate gap at center.
            if cx > w * 0.47 && cx < w * 0.53 {
                let left = (Int(t * 3) + Int(cx)) % 2 == 0
                px(ctx: &ctx, x: cx, y: y - 2, w: 4, h: 4,
                   color: left ? .green.opacity(0.9) : .green.opacity(0.25))
                cx += 8
                continue
            }
            px(ctx: &ctx, x: cx, y: y - 5, w: 6, h: 5, color: steel)
            px(ctx: &ctx, x: cx, y: y - 5, w: 6, h: 1, color: edge.opacity(0.7))
            cx += 11
        }
        // Hazard stripe along the foot.
        var hx: CGFloat = 0
        var flip = false
        while hx < w {
            px(ctx: &ctx, x: hx, y: y + 14, w: 8, h: 3,
               color: flip ? Color.yellow.opacity(0.45) : Color.black.opacity(0.6))
            flip.toggle()
            hx += 8
        }
    }

    /// Gun turret: armored base, dome, long barrel angled skyward, tip blink.
    private static func turret(ctx: inout GraphicsContext, base p: CGPoint, t: Double, seed: Int) {
        let armor = Color(red: 0.32, green: 0.34, blue: 0.40)
        let dark = Color(red: 0.15, green: 0.16, blue: 0.21)
        px(ctx: &ctx, x: p.x - 11, y: p.y - 10, w: 22, h: 10, color: dark)
        px(ctx: &ctx, x: p.x - 8, y: p.y - 18, w: 16, h: 9, color: armor)
        px(ctx: &ctx, x: p.x - 8, y: p.y - 18, w: 16, h: 2, color: .white.opacity(0.35))
        // Barrel climbing to the upper right.
        px(ctx: &ctx, x: p.x + 2, y: p.y - 30, w: 4, h: 16, color: dark)
        px(ctx: &ctx, x: p.x + 2, y: p.y - 32, w: 7, h: 4, color: armor)
        if Int(t * 1.5 + Double(seed)) % 2 == 0 {
            px(ctx: &ctx, x: p.x + 3, y: p.y - 32, w: 5, h: 4, color: .red.opacity(0.95))
        }
        // Traverse motor light.
        px(ctx: &ctx, x: p.x - 6, y: p.y - 15, w: 3, h: 3,
           color: (Int(t * 2 + Double(seed)) % 3 == 0) ? .cyan.opacity(0.9) : .cyan.opacity(0.25))
    }

    /// Radar station: mast, stepped dish, rotating sweep + tip blip.
    private static func radar(ctx: inout GraphicsContext, base p: CGPoint, t: Double) {
        let metal = Color(red: 0.42, green: 0.44, blue: 0.52)
        let dark = Color(red: 0.20, green: 0.21, blue: 0.27)
        px(ctx: &ctx, x: p.x - 8, y: p.y - 6, w: 16, h: 6, color: dark)
        px(ctx: &ctx, x: p.x - 2, y: p.y - 46, w: 4, h: 40, color: metal)
        // Stepped bowl facing up-left.
        px(ctx: &ctx, x: p.x - 14, y: p.y - 56, w: 28, h: 4, color: metal)
        px(ctx: &ctx, x: p.x - 11, y: p.y - 52, w: 22, h: 3, color: dark)
        px(ctx: &ctx, x: p.x - 7, y: p.y - 49, w: 14, h: 3, color: metal)
        px(ctx: &ctx, x: p.x - 1, y: p.y - 46, w: 3, h: 3, color: .white.opacity(0.8))
        // Rotating sweep arm + blip.
        let a = t * 1.1
        let tip = CGPoint(x: p.x + CGFloat(cos(a)) * 26, y: p.y - 52 + CGFloat(sin(a)) * 10)
        var beam = Path()
        beam.move(to: CGPoint(x: p.x, y: p.y - 52))
        beam.addLine(to: tip)
        ctx.stroke(beam, with: .color(Color.cyan.opacity(0.6)), lineWidth: 2)
        px(ctx: &ctx, x: tip.x - 2, y: tip.y - 2, w: 4, h: 4,
           color: Color.cyan.opacity(0.9))
        if Int(t * 2) % 2 == 0 {
            px(ctx: &ctx, x: p.x - 14, y: p.y - 60, w: 3, h: 3, color: .red.opacity(0.9))
        }
    }

    /// Dropship parked on its own pad: hull, lit canopy, edge lights, crates.
    private static func parkedDropship(ctx: inout GraphicsContext, base p: CGPoint,
                                       t: Double, seed: Int, small: Bool = false) {
        let s: CGFloat = small ? 0.75 : 1.0
        let hull = Color(red: 0.55, green: 0.59, blue: 0.67)
        // Pad with edge lights.
        px(ctx: &ctx, x: p.x - 44 * s, y: p.y, w: 88 * s, h: 7 * s,
           color: Color(red: 0.22, green: 0.23, blue: 0.27))
        for i in 0..<5 {
            let lx = p.x - 38 * s + CGFloat(i) * 19 * s
            let chase = (Int(t * 3) + i + seed) % 5 < 2
            px(ctx: &ctx, x: lx, y: p.y - 4 * s, w: 4 * s, h: 4 * s,
               color: chase ? .yellow : .red.opacity(0.4))
        }
        // Landing legs + hull + canopy.
        px(ctx: &ctx, x: p.x - 30 * s, y: p.y - 12 * s, w: 5 * s, h: 12 * s, color: .black)
        px(ctx: &ctx, x: p.x + 25 * s, y: p.y - 12 * s, w: 5 * s, h: 12 * s, color: .black)
        px(ctx: &ctx, x: p.x - 34 * s, y: p.y - 30 * s, w: 68 * s, h: 18 * s, color: hull)
        px(ctx: &ctx, x: p.x - 34 * s, y: p.y - 30 * s, w: 68 * s, h: 3 * s,
           color: .white.opacity(0.7))
        px(ctx: &ctx, x: p.x - 8 * s, y: p.y - 38 * s, w: 20 * s, h: 9 * s, color: hull)
        px(ctx: &ctx, x: p.x - 5 * s, y: p.y - 36 * s, w: 14 * s, h: 5 * s,
           color: Color(red: 0.65, green: 0.85, blue: 1.0, opacity: 0.9))
        // Engine bells idle-glow.
        let idle = 0.5 + 0.2 * sin(t * 6 + Double(seed))
        px(ctx: &ctx, x: p.x - 28 * s, y: p.y - 14 * s, w: 8 * s, h: 4 * s,
           color: Color(red: 1.0, green: 0.6, blue: 0.25, opacity: idle * 0.5))
        px(ctx: &ctx, x: p.x + 20 * s, y: p.y - 14 * s, w: 8 * s, h: 4 * s,
           color: Color(red: 1.0, green: 0.6, blue: 0.25, opacity: idle * 0.5))
        if Int(t * 1.3 + Double(seed)) % 2 == 0 {
            px(ctx: &ctx, x: p.x - 2, y: p.y - 44 * s, w: 4, h: 4, color: .red.opacity(0.9))
        }
    }

    /// Fuel depot: two pressurized tanks, pipe run, warning bands.
    private static func fuelDepot(ctx: inout GraphicsContext, base p: CGPoint, t: Double) {
        let tank = Color(red: 0.50, green: 0.32, blue: 0.20)
        let band = Color(red: 0.75, green: 0.20, blue: 0.15)
        for (i, dx) in [CGFloat(0), CGFloat(22)].enumerated() {
            px(ctx: &ctx, x: p.x + dx - 9, y: p.y - 34, w: 18, h: 34, color: tank)
            px(ctx: &ctx, x: p.x + dx - 9, y: p.y - 34, w: 4, h: 34,
               color: Color.white.opacity(0.25))
            px(ctx: &ctx, x: p.x + dx - 9, y: p.y - 22 + CGFloat(i * 4), w: 18, h: 4, color: band)
            px(ctx: &ctx, x: p.x + dx - 4, y: p.y - 40, w: 8, h: 6,
               color: Color(red: 0.30, green: 0.32, blue: 0.38))
        }
        // Pipe run between tanks into the ground.
        px(ctx: &ctx, x: p.x - 9, y: p.y - 6, w: 49, h: 4,
           color: Color(red: 0.40, green: 0.42, blue: 0.48))
        if Int(t * 2) % 2 == 0 {
            px(ctx: &ctx, x: p.x + 36, y: p.y - 42, w: 3, h: 3, color: .yellow.opacity(0.9))
        }
    }

    /// Floodlight tower: pole, lamp bar, and a soft cone on the ground.
    private static func floodlight(ctx: inout GraphicsContext, base p: CGPoint, t: Double, seed: Int) {
        px(ctx: &ctx, x: p.x - 1, y: p.y - 58, w: 3, h: 58,
           color: Color(red: 0.35, green: 0.37, blue: 0.44))
        px(ctx: &ctx, x: p.x - 11, y: p.y - 62, w: 22, h: 5,
           color: Color(red: 0.25, green: 0.26, blue: 0.32))
        for i in 0..<3 {
            let lx = p.x - 7 + CGFloat(i) * 7
            let flick = 0.75 + 0.25 * sin(t * 17 + Double(i + seed * 3))
            px(ctx: &ctx, x: lx, y: p.y - 61, w: 4, h: 3,
               color: Color.white.opacity(0.85 * flick))
        }
        var cone = Path()
        cone.move(to: CGPoint(x: p.x - 10, y: p.y - 58))
        cone.addLine(to: CGPoint(x: p.x + 10, y: p.y - 58))
        cone.addLine(to: CGPoint(x: p.x + 30, y: p.y))
        cone.addLine(to: CGPoint(x: p.x - 30, y: p.y))
        cone.closeSubpath()
        ctx.fill(cone, with: .color(Color.white.opacity(0.05)))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 26, y: p.y - 8, width: 52, height: 12)),
                 with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.14), .clear]),
                    center: CGPoint(x: p.x, y: p.y - 2), startRadius: 0, endRadius: 26))
    }

    /// Supply clutter: stacked crates + a barrel.
    private static func crates(ctx: inout GraphicsContext, at p: CGPoint, seed: Int) {
        let crate = Color(red: 0.42, green: 0.40, blue: 0.30)
        px(ctx: &ctx, x: p.x, y: p.y - 13, w: 15, h: 13, color: crate)
        px(ctx: &ctx, x: p.x, y: p.y - 13, w: 15, h: 2, color: .white.opacity(0.3))
        px(ctx: &ctx, x: p.x + 16, y: p.y - 11, w: 13, h: 11, color: crate)
        px(ctx: &ctx, x: p.x + 7, y: p.y - 24, w: 13, h: 11, color: crate)
        px(ctx: &ctx, x: p.x + 31, y: p.y - 15, w: 8, h: 15,
           color: Color(red: 0.50, green: 0.30, blue: 0.18))
        if seed % 2 == 0 {
            px(ctx: &ctx, x: p.x + 2, y: p.y - 26, w: 3, h: 3, color: .yellow.opacity(0.8))
        }
    }

    // MARK: - Atmosphere + finish

    private static func ash(ctx: inout GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        // Slow embers drifting up across the whole scene.
        for i in 0..<26 {
            let span = w + 40
            let ax = CGFloat((Double(hash(i, 451) % 1000) / 1000 * Double(span)
                + t * (8 + Double(i % 5) * 3)).truncatingRemainder(dividingBy: Double(span))) - 20
            let ay = CGFloat((Double(hash(i, 453) % 1000) / 1000 * Double(h)
                + t * (12 + Double(i % 4) * 4)).truncatingRemainder(dividingBy: Double(h + 20))) - 10
            let warm = i % 3 == 0
            ctx.fill(Path(CGRect(x: ax, y: ay, width: 2, height: 2)),
                     with: .color(warm ? Color(red: 1.0, green: 0.6, blue: 0.3, opacity: 0.5)
                                       : Color.cyan.opacity(0.35)))
        }
        // Low ground fog over the base.
        for i in 0..<3 {
            let span = w + 240
            let fogX = CGFloat((Double(i) * 173 + t * (9 + Double(i) * 3))
                .truncatingRemainder(dividingBy: Double(span))) - 120
            let fogY = h * 0.70 + CGFloat(i) * 16
            ctx.fill(Path(ellipseIn: CGRect(x: fogX, y: fogY, width: 190, height: 22)),
                     with: .radialGradient(
                        Gradient(colors: [Color(red: 0.7, green: 0.6, blue: 0.7, opacity: 0.08), .clear]),
                        center: CGPoint(x: fogX + 95, y: fogY + 11), startRadius: 0, endRadius: 95))
        }
    }

    private static func scanlines(ctx: inout GraphicsContext, size: CGSize) {
        var y: CGFloat = 0
        while y < size.height {
            ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                     with: .color(Color.black.opacity(0.10)))
            y += 4
        }
    }

    private static func vignette(ctx: inout GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(
                    Gradient(colors: [.clear, Color.black.opacity(0.30), Color.black.opacity(0.62)]),
                    center: CGPoint(x: w * 0.5, y: h * 0.45),
                    startRadius: min(w, h) * 0.22,
                    endRadius: max(w, h) * 0.78))
    }

    // MARK: - Tiny kit

    private static func px(ctx: inout GraphicsContext, x: CGFloat, y: CGFloat,
                           w: CGFloat, h: CGFloat, color: Color) {
        ctx.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
    }

    private static func hash(_ a: Int, _ b: Int) -> Int {
        abs((a &* 73856093) ^ (b &* 19349663)) % 1000
    }
}

#Preview {
    MainMenuBackdropView()
        .ignoresSafeArea()
}
