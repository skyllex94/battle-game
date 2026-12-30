import CoreGraphics

/// Lightweight minimap data. The scene publishes this at ~7Hz; MinimapView
/// renders dots — no second SKView, near-zero perf cost.
/// (Alive/dead flags join in the combat stage when towers fall.)
struct MinimapSnapshot: Equatable {
    var levelWidth: CGFloat
    var heroX: CGFloat
    var cameraX: CGFloat
    var viewWidth: CGFloat
    var playerBaseX: CGFloat
    var playerTowerXs: [CGFloat]
    var enemyTowerXs: [CGFloat]
    var enemyBaseX: CGFloat
    // HUD economy/combat state (same polling channel, ~7Hz).
    var heroHP: CGFloat
    var heroMaxHP: CGFloat
    var heroLives: Int = 3
    var heroMaxLives: Int = 3
    /// Energy shield pool (0 max hides the bar).
    var shieldHP: CGFloat = 0
    var shieldMax: CGFloat = 0
    /// Health-pack button state (booster add-on): armed this run + heal.
    /// The cell is hidden entirely until the booster is purchased (tier > 0),
    /// so players without the upgrade never see a dead "+0" button.
    var packReady: Bool = false
    var packAmount: Int = 0
    var packOwned: Bool = false
    /// Bomber strike button state (Level 25+ ability): hidden pre-25,
    /// counts down the recharge, flags zone-select mode.
    var bomberLocked: Bool = true
    var bomberReady: Bool = false
    var bomberCooldown: Double = 0
    var bomberTargeting: Bool = false
    /// Sentry turret ability (Level 10+): place-and-deploy mode plus recharge.
    var sentryTurretLocked: Bool = true
    var sentryTurretReady: Bool = false
    var sentryTurretCooldown: Double = 0
    var sentryTurretTargeting: Bool = false
    /// Live sentries currently standing (HUD reads FULL at Balance's cap).
    var sentryTurretCount: Int = 0
    var money: Int
    // Unit dots: player army (blue) + enemy marchers (red).
    var allyXs: [CGFloat] = []
    var enemyXs: [CGFloat] = []
    // Active hero-gun ammo readout (mag count only, e.g. 12).
    var ammoText: String = "–"
    var ammoMag: Int = 0
    var reloading: Bool = false
    // Victory channel: enemy HQ down + the winning time (seconds).
    var won: Bool = false
    var winTime: Double = 0
    // Defeat channel: last hero heart lost (no respawn coming).
    var lost: Bool = false
    // Deploy cooldowns straight from the scene (seconds left per unit) —
    // the scene is the authority so the card never disagrees with the gate.
    var summonCooldowns: [ArmyKind: Double] = [:]
    // Live army count + the cap (so the UI can say FULL instead of silently
    // refusing a deploy).
    var allyCount: Int = 0
    var allyCap: Int = 20
    // Player HQ still standing: the cards flag HQ DOWN while it smoulders.
    var playerHQAlive: Bool = true
}
