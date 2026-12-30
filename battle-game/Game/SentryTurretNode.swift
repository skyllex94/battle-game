import SpriteKit
import UIKit

/// Pixel-art autonomous sentry drawn in the game's structure style (see
/// TowerNode): a compact armored pedestal — outlined tapering shell with
/// per-row armor gradient, steel pylons, riveted seam, cyan team band with
/// emblem, glowing energy core behind a live pulsing glow, vent slits,
/// hazard chevrons, riveted foundation and flanking landing struts — topped
/// by an independently rotating twin-barrel gun head. It has a small HP
/// pool: enemies engage and can destroy it. The HUD/intel icons render from
/// the exact same textures (`previewImage`), so the placed turret and its
/// button art are pixel-identical.
final class SentryTurretNode: SKNode {

    /// Base texture is 30×22 px rendered at 3.6 → 108 × 79 pts.
    private static let baseScale: CGFloat = 3.6
    /// Head texture is 30×14 px rendered at 3.4 → 102 × 48 pts.
    private static let headScale: CGFloat = 3.4
    /// Gun-mount height above the ground (78% of the base, like TowerNode).
    static let mountHeight: CGFloat = 62
    /// Hitbox half-width for projectile tests.
    static let hitHalfWidth: CGFloat = 55
    /// Total hitbox height from the ground line.
    static let hitHeight: CGFloat = 110

    private static let trim = UIColor(red: 0.25, green: 0.65, blue: 1.0, alpha: 1)
    private static let trimDark = UIColor(red: 0.12, green: 0.32, blue: 0.70, alpha: 1)

    /// Cached once — every placement and the preview icons share these.
    /// The UIImage pair is the source of truth: the SKTextures are created
    /// from them (SpriteKit displays them upright in-game), and the preview
    /// icon draws them directly (UIKit renders them upright there too) —
    /// so button art and battlefield art can never drift or flip apart.
    private static let baseImage = makeBaseImage()
    private static let headImage = makeHeadImage()
    private static let baseTexture: SKTexture = {
        let texture = SKTexture(image: baseImage)
        texture.filteringMode = .nearest
        return texture
    }()
    private static let headTexture: SKTexture = {
        let texture = SKTexture(image: headImage)
        texture.filteringMode = .nearest
        return texture
    }()

    /// Upright base + gun-head portrait composited from the battlefield
    /// art; the HUD button and intel card render this exact image.
    static let previewImage: UIImage = makePreviewImage()

    private let headPivot = SKNode()
    private let headSprite = SKSpriteNode(texture: SentryTurretNode.headTexture)
    private let muzzleSocket = SKNode()
    private let beacon = SKShapeNode(circleOfRadius: 4)
    private let coreGlow = SKShapeNode(ellipseOf: CGSize(width: 18, height: 24))
    private let hpBG = SKSpriteNode()
    private let hpFill = SKSpriteNode()

    private var desiredAngle: CGFloat?
    private var scanPhase: TimeInterval = 0
    private var pulsePhase: TimeInterval = 0
    private var recoilOffset: CGFloat = 0
    private var destroyed = false

    override init() {
        super.init()
        name = "playerSentryTurret"
        // Structures tier (same as TowerNode): units — hero at 10, troops
        // above — always walk IN FRONT of the sentry; it never covers them.
        zPosition = 5

        // Grounding shadow.
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 104, height: 16))
        shadow.position = CGPoint(x: 0, y: 5)
        shadow.fillColor = SKColor(white: 0, alpha: 0.32)
        shadow.strokeColor = .clear
        shadow.zPosition = -2
        addChild(shadow)

        // Armored pedestal, anchored at the ground line.
        let base = SKSpriteNode(texture: SentryTurretNode.baseTexture)
        base.size = CGSize(width: 30 * SentryTurretNode.baseScale,
                           height: 22 * SentryTurretNode.baseScale)
        base.anchorPoint = CGPoint(x: 0.5, y: 0)
        base.position = .zero
        addChild(base)

        // Live pulsing glow over the baked energy cell.
        coreGlow.fillColor = SKColor(red: 0.45, green: 0.95, blue: 1.0, alpha: 0.5)
        coreGlow.strokeColor = .clear
        coreGlow.position = CGPoint(x: 0, y: 32)
        coreGlow.zPosition = 2
        coreGlow.blendMode = .add
        addChild(coreGlow)

        // Rotating gun head.
        headPivot.position = CGPoint(x: 0, y: SentryTurretNode.mountHeight)
        headPivot.zPosition = 3
        addChild(headPivot)

        headSprite.size = CGSize(width: 30 * SentryTurretNode.headScale,
                                 height: 14 * SentryTurretNode.headScale)
        headSprite.anchorPoint = CGPoint(x: 8.0 / 30.0, y: 0.5)
        headPivot.addChild(headSprite)

        muzzleSocket.position = CGPoint(x: 58, y: 0)
        headPivot.addChild(muzzleSocket)

        // Beacon light on the housing.
        beacon.fillColor = SKColor(red: 0.4, green: 0.9, blue: 1.0, alpha: 1)
        beacon.strokeColor = .clear
        beacon.position = CGPoint(x: -7, y: 2)
        beacon.zPosition = 4
        headPivot.addChild(beacon)

        buildHPBar()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    // MARK: - Per-frame

    func update(dt: TimeInterval) {
        guard !destroyed else { return }
        scanPhase += dt
        pulsePhase += dt
        beacon.alpha = 0.65 + 0.35 * CGFloat(sin(pulsePhase * 5))
        coreGlow.alpha = 0.5 + 0.25 * CGFloat(sin(pulsePhase * 5))

        let target: CGFloat
        if let desired = desiredAngle {
            target = desired
        } else {
            target = sin(scanPhase * 0.6) * 0.35
        }
        let delta = atan2(sin(target - headPivot.zRotation), cos(target - headPivot.zRotation))
        headPivot.zRotation += delta * min(1, CGFloat(dt) * 8)

        if recoilOffset > 0 {
            recoilOffset = max(0, recoilOffset - CGFloat(dt) * 55)
            headSprite.position.x = -recoilOffset
        }
    }

    func aimAt(_ worldPoint: CGPoint?) {
        guard !destroyed else { return }
        guard let worldPoint, let parent else {
            desiredAngle = nil
            return
        }
        let pivot = headPivot.convert(CGPoint.zero, to: parent)
        desiredAngle = atan2(worldPoint.y - pivot.y, worldPoint.x - pivot.x)
    }

    func muzzlePosition() -> CGPoint {
        guard let parent else { return position }
        return muzzleSocket.convert(CGPoint.zero, to: parent)
    }

    func recoil() {
        guard !destroyed else { return }
        recoilOffset = 5
        headSprite.position.x = -recoilOffset
    }

    // MARK: - Damage

    func setHPFraction(_ frac: CGFloat) {
        let f = min(1, max(0, frac))
        hpFill.xScale = f
        if f > 0.5 {
            hpFill.color = .cyan
        } else if f > 0.25 {
            hpFill.color = .orange
        } else {
            hpFill.color = .red
        }
    }

    /// Explosion + smoking sink-away; the node removes itself. Call from the
    /// scene the moment the sentry's HP reaches zero.
    func setDestroyed(in parent: SKNode) {
        guard !destroyed else { return }
        destroyed = true
        desiredAngle = nil
        beacon.isHidden = true
        coreGlow.isHidden = true
        hpFill.isHidden = true
        hpBG.alpha = 0.25
        StructureFX.explode(at: position, in: parent, team: .player, size: 110)
        run(.sequence([
            .wait(forDuration: 0.9),
            .group([.moveBy(x: 0, y: -12, duration: 0.4),
                    .fadeOut(withDuration: 0.4)]),
            .removeFromParent(),
        ]))
    }

    // MARK: - HP bar (chunky pixel style, mirrors TowerNode)

    private func buildHPBar() {
        let w: CGFloat = 76, h: CGFloat = 9
        let barY: CGFloat = 104
        hpBG.color = SKColor(white: 0, alpha: 0.65)
        hpBG.size = CGSize(width: w + 4, height: h + 4)
        hpBG.position = CGPoint(x: 0, y: barY)
        hpBG.zPosition = 9.2
        addChild(hpBG)
        let border = SKShapeNode(rectOf: CGSize(width: w + 4, height: h + 4))
        border.strokeColor = SKColor(white: 1, alpha: 0.25)
        border.lineWidth = 1
        border.fillColor = .clear
        border.position = hpBG.position
        border.zPosition = 9.5
        addChild(border)
        hpFill.color = .cyan
        hpFill.size = CGSize(width: w, height: h)
        hpFill.anchorPoint = CGPoint(x: 0, y: 0.5)
        hpFill.position = CGPoint(x: -w / 2, y: barY)
        hpFill.zPosition = 9.5
        addChild(hpFill)
    }

    // MARK: - Pixel art

    /// Renders a W×H pixel canvas (1 unit = 1 pixel) into an image.
    /// UIKit coords: row 0 = top (matches TowerNode).
    private static func pixelImage(w: Int, h: Int,
                                    draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h),
                                                format: format)
        return renderer.image { ctx in draw(ctx.cgContext) }
    }

    private static func fill(_ cg: CGContext, x: Int, y: Int, w: Int, h: Int,
                             color: UIColor) {
        cg.setFillColor(color.cgColor)
        cg.fill(CGRect(x: x, y: y, width: w, height: h))
    }

    /// 30×22 armored pedestal: tapering outline shell (16px deck → 26px
    /// foundation) with armor gradient, steel flank pylons, riveted seam,
    /// cyan team band + chevron emblem, glowing energy cell, vent slits,
    /// hazard chevrons, riveted foundation and landing struts.
    private static func makeBaseImage() -> UIImage {
        let W = 30, H = 22
        return pixelImage(w: W, h: H) { cg in
            let outline = UIColor(red: 0.05, green: 0.04, blue: 0.07, alpha: 1)
            let plateD = UIColor(red: 0.14, green: 0.16, blue: 0.23, alpha: 1)
            let plateM = UIColor(red: 0.32, green: 0.36, blue: 0.47, alpha: 1)
            let plateL = UIColor(red: 0.62, green: 0.68, blue: 0.80, alpha: 1)
            let steel = UIColor(red: 0.20, green: 0.23, blue: 0.31, alpha: 1)
            let dark = UIColor(red: 0.08, green: 0.08, blue: 0.12, alpha: 1)
            let warn = UIColor(red: 0.95, green: 0.72, blue: 0.18, alpha: 1)
            let cx = W / 2

            // Tapered silhouette: 8px-half deck → 10px-half body → 13px-half
            // foundation.
            func halfWidth(at row: Int) -> Int {
                if row < 4 { return 8 }
                if row < 16 { return 8 + (row - 4) / 4 }
                return 13
            }

            // Outline + armor gradient per row (light left, mid, dark right).
            for row in 0..<H {
                let hw = halfWidth(at: row)
                fill(cg, x: cx - hw - 1, y: row, w: hw * 2 + 2, h: 1, color: outline)
                fill(cg, x: cx - hw, y: row, w: 3, h: 1, color: plateL)
                fill(cg, x: cx - hw + 3, y: row, w: hw * 2 - 6, h: 1, color: plateM)
                fill(cg, x: cx + hw - 3, y: row, w: 3, h: 1, color: plateD)
            }

            // Steel flank pylons (below the team band).
            fill(cg, x: 8, y: 9, w: 2, h: 7, color: steel)
            fill(cg, x: 21, y: 9, w: 2, h: 7, color: steel)
            fill(cg, x: 10, y: 10, w: 1, h: 6, color: plateD)
            fill(cg, x: 19, y: 10, w: 1, h: 6, color: plateD)

            // Top deck plate (rows 1-3): dark + rivets + team edge.
            fill(cg, x: cx - 8, y: 1, w: 16, h: 3, color: dark)
            fill(cg, x: cx - 8, y: 1, w: 16, h: 1, color: plateL)
            fill(cg, x: cx - 8, y: 3, w: 16, h: 1, color: trim)
            for rx in [cx - 7, cx - 3, cx + 2, cx + 6] {
                fill(cg, x: rx, y: 2, w: 1, h: 1, color: plateL)
            }
            // Sensor dish on the deck.
            fill(cg, x: cx + 4, y: 0, w: 3, h: 1, color: steel)
            fill(cg, x: cx + 5, y: 0, w: 1, h: 1, color: trim)

            // Team banner band (rows 5-8) + chevron emblem.
            fill(cg, x: cx - 8, y: 5, w: 16, h: 1, color: trimDark)
            fill(cg, x: cx - 8, y: 6, w: 16, h: 2, color: trim)
            fill(cg, x: cx - 8, y: 8, w: 16, h: 1, color: trimDark)
            fill(cg, x: cx - 8, y: 6, w: 2, h: 3, color: .white.withAlphaComponent(0.35))
            fill(cg, x: cx - 1, y: 6, w: 3, h: 1, color: .white)
            fill(cg, x: cx, y: 6, w: 1, h: 2, color: .white)

            // Riveted seam (row 10).
            let hwS = halfWidth(at: 10)
            fill(cg, x: cx - hwS, y: 10, w: hwS * 2, h: 1, color: plateD)
            for rx in stride(from: cx - hwS + 2, to: cx + hwS - 2, by: 4) {
                fill(cg, x: rx, y: 11, w: 1, h: 1, color: plateL)
            }

            // Glowing energy core (rows 12-14) behind a shield frame.
            fill(cg, x: cx - 6, y: 11, w: 12, h: 5, color: outline)
            fill(cg, x: cx - 5, y: 12, w: 10, h: 3, color: trimDark)
            fill(cg, x: cx - 4, y: 12, w: 8, h: 2, color: trim)
            fill(cg, x: cx - 4, y: 12, w: 8, h: 1, color: .white)
            fill(cg, x: cx - 6, y: 11, w: 1, h: 5, color: trimDark)
            fill(cg, x: cx + 5, y: 11, w: 1, h: 5, color: trimDark)

            // Vent slits (row 15): steel grill.
            let hwV = halfWidth(at: 15)
            fill(cg, x: cx - hwV + 2, y: 15, w: hwV * 2 - 4, h: 2, color: dark)
            for vx in stride(from: cx - hwV + 3, to: cx + hwV - 3, by: 2) {
                fill(cg, x: vx, y: 15, w: 1, h: 2, color: plateD)
            }

            // Hazard chevrons (rows 17-18) on the foundation.
            var hx = cx - 12
            var flip = false
            while hx < cx + 11 {
                fill(cg, x: hx, y: 17, w: 2, h: 2, color: flip ? warn : dark)
                hx += 2
                flip.toggle()
            }

            // Foundation block (rows 19-21): top light, fill, rivets, outline.
            fill(cg, x: cx - 13, y: 19, w: 26, h: 1, color: plateL)
            fill(cg, x: cx - 13, y: 20, w: 26, h: 2, color: plateD)
            fill(cg, x: cx - 13, y: 21, w: 26, h: 1, color: outline)
            for rx in [cx - 11, cx - 5, cx + 3, cx + 9] {
                fill(cg, x: rx, y: 20, w: 1, h: 1, color: plateL)
            }

            // Landing struts: flanking feet (rows 16-19).
            fill(cg, x: 0, y: 16, w: 3, h: 1, color: steel)
            fill(cg, x: 0, y: 17, w: 2, h: 3, color: plateD)
            fill(cg, x: 27, y: 16, w: 3, h: 1, color: steel)
            fill(cg, x: 28, y: 17, w: 2, h: 3, color: plateD)

            // Right-side drop shadow strip for depth.
            fill(cg, x: cx + 9, y: 5, w: 2, h: 10, color: UIColor(white: 0, alpha: 0.25))
        }
    }

    /// 30×14 twin-barrel gun head, barrels pointing +x. Metal housing with
    /// gradient + cyan stripe + sight dot + pivot bolt, twin stacked barrels
    /// with muzzle-brake rings, rear vent fins and a top sensor fin.
    private static func makeHeadImage() -> UIImage {
        let W = 30, H = 14
        return pixelImage(w: W, h: H) { cg in
            let outline = UIColor(red: 0.05, green: 0.04, blue: 0.07, alpha: 1)
            let metalD = UIColor(red: 0.16, green: 0.17, blue: 0.23, alpha: 1)
            let metalM = UIColor(red: 0.42, green: 0.45, blue: 0.54, alpha: 1)
            let metalL = UIColor(red: 0.74, green: 0.78, blue: 0.85, alpha: 1)
            let barrelD = UIColor(red: 0.10, green: 0.10, blue: 0.14, alpha: 1)

            // Twin barrels (rows 4-5 and 8-9), x 15..25.
            for by in [4, 8] {
                fill(cg, x: 15, y: by - 1, w: 12, h: 3, color: outline)
                fill(cg, x: 16, y: by, w: 10, h: 2, color: barrelD)
                fill(cg, x: 16, y: by, w: 10, h: 1, color: metalM)
                // Muzzle brake rings + mouth.
                fill(cg, x: 22, y: by, w: 1, h: 2, color: trimDark)
                fill(cg, x: 23, y: by, w: 2, h: 2, color: trim)
                fill(cg, x: 25, y: by, w: 1, h: 2, color: .black)
            }

            // Housing: x 2..15, rows 2..11.
            fill(cg, x: 2, y: 2, w: 14, h: 10, color: outline)
            fill(cg, x: 3, y: 3, w: 12, h: 8, color: metalM)
            fill(cg, x: 3, y: 3, w: 12, h: 1, color: metalL)   // top highlight
            fill(cg, x: 3, y: 10, w: 12, h: 1, color: metalD) // bottom shade
            fill(cg, x: 3, y: 4, w: 1, h: 6, color: metalL)    // left light edge
            fill(cg, x: 14, y: 4, w: 1, h: 6, color: metalD)  // right shade
            // Team stripe + white sheen.
            fill(cg, x: 5, y: 4, w: 2, h: 6, color: trim)
            fill(cg, x: 5, y: 4, w: 2, h: 1, color: .white.withAlphaComponent(0.6))
            // Sight dot.
            fill(cg, x: 9, y: 6, w: 2, h: 2, color: metalD)
            fill(cg, x: 9, y: 6, w: 2, h: 1, color: .white)
            // Pivot bolt.
            fill(cg, x: 6, y: 6, w: 3, h: 2, color: outline)
            fill(cg, x: 7, y: 6, w: 1, h: 2, color: metalL)

            // Rear vent fins.
            fill(cg, x: 0, y: 4, w: 3, h: 1, color: metalD)
            fill(cg, x: 0, y: 9, w: 3, h: 1, color: metalD)
            // Top sensor fin.
            fill(cg, x: 7, y: 1, w: 4, h: 1, color: metalD)
            fill(cg, x: 8, y: 0, w: 2, h: 1, color: trim)
        }
    }

    // MARK: - Shared preview (HUD + intel icons)

    /// Composites the battlefield base + gun-head art into one upright
    /// portrait so the button art and the placed turret are pixel-identical.
    /// The UIImages are drawn directly (UIKit renders them upright, exactly
    /// as SpriteKit displays the same art) — never the SKTexture CGImages,
    /// which round-trip through SpriteKit's flipped pixel store.
    private static func makePreviewImage() -> UIImage {
        let baseW = 30 * baseScale
        let baseH = 22 * baseScale
        let headW = 30 * headScale
        let headH = 14 * headScale
        // Head anchor sits 8/30 into the texture from its left edge.
        let pivotX = 8.0 * headScale
        let canvasW: CGFloat = 128
        let canvasH: CGFloat = 96
        let cx = canvasW / 2

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: canvasW, height: canvasH),
                                        format: format).image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .none
            // Base: anchored at the bottom center.
            baseImage.draw(in: CGRect(x: cx - baseW / 2, y: canvasH - baseH,
                                      width: baseW, height: baseH))
            // Gun head: centered on the mount, barrels pointing +x.
            headImage.draw(in: CGRect(x: cx - pivotX,
                                      y: canvasH - mountHeight - headH / 2,
                                      width: headW, height: headH))
        }
    }
}
