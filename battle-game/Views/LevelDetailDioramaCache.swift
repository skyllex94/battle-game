import Foundation
import SpriteKit

/// Prepares the likely next briefing scene before the player taps its map
/// marker. Scene creation and art baking run serially off the UI thread.
@MainActor
final class LevelDetailDioramaCache {
    static let shared = LevelDetailDioramaCache()

    private let preparationQueue = DispatchQueue(
        label: "com.battleofemra.level-diorama-preparation",
        qos: .background
    )
    private var cachedScene: (levelId: Int, scene: MainMenuBattleScene)?
    private var preparingLevels: Set<Int> = []
    private var waiters: [Int: [(MainMenuBattleScene) -> Void]] = [:]

    private init() {}

    func preload(levelId: Int) {
        prepare(levelId: levelId)
        warmPortraits(levelId: levelId)
    }

    /// Rasterizes the briefing's hostile/army portraits now (menu/map idle)
    /// so the first tap doesn't pay the per-kind portrait renders
    /// mid-navigation. Portraits are cached per kind after first use.
    private func warmPortraits(levelId: Int) {
        for kind in Balance.layout(for: levelId).enemyKinds {
            _ = UnitPixelArt.portraitImage(for: kind.pixelKind)
        }
        for kind in ArmyKind.allCases where kind.unlockLevel == levelId {
            _ = UnitPixelArt.portraitImage(for: kind.pixelKind)
        }
    }

    func take(levelId: Int) -> MainMenuBattleScene? {
        guard cachedScene?.levelId == levelId else { return nil }
        defer { cachedScene = nil }
        return cachedScene?.scene
    }

    func prepare(levelId: Int, completion: ((MainMenuBattleScene) -> Void)? = nil) {
        if let cachedScene, cachedScene.levelId == levelId {
            TransitionProbe.mark("diorama cache HIT (level \(levelId))")
            completion?(cachedScene.scene)
            return
        }
        TransitionProbe.mark("diorama cache MISS (level \(levelId)) — building off-thread")
        if let completion {
            waiters[levelId, default: []].append(completion)
        }
        guard preparingLevels.insert(levelId).inserted else { return }

        let scene = MainMenuBattleScene(size: CGSize(width: 1334, height: 750),
                                        levelId: levelId)
        let buildStart = CFAbsoluteTimeGetCurrent()
        preparationQueue.async { [weak self] in
            scene.prepareForDisplay()
            // Push every texture to the GPU now: without this, the FIRST
            // frame inside the briefing's fresh SpriteKit view uploads the
            // whole scene (hundreds of sprites) in one stall — the last
            // first-open hitch.
            Self.preloadSceneTextures(in: scene)
            let buildMS = (CFAbsoluteTimeGetCurrent() - buildStart) * 1000
            DispatchQueue.main.async {
                guard let self else { return }
                print("🔎 [transition] diorama build finished (level \(levelId)) in \(String(format: "%.0f", buildMS))ms")
                self.preparingLevels.remove(levelId)
                let completions = self.waiters.removeValue(forKey: levelId) ?? []
                if completions.isEmpty {
                    self.cachedScene = (levelId, scene)
                } else {
                    completions.forEach { $0(scene) }
                }
            }
        }
    }

    /// Collects every sprite texture in the built scene and preloads them
    /// into GPU memory (async, off the main thread) so first presentation
    /// renders instead of uploading.
    private static func preloadSceneTextures(in scene: SKScene) {
        var textures: [SKTexture] = []
        scene.enumerateChildNodes(withName: "//*") { node, _ in
            if let sprite = node as? SKSpriteNode, let texture = sprite.texture {
                textures.append(texture)
            }
        }
        guard !textures.isEmpty else { return }
        SKTexture.preload(textures) { }
    }
}

/// Lightweight stopwatch for the map → briefing hand-off. Checkpoints print
/// with milliseconds since the last `start`, so a run's console log shows
/// exactly which stage eats the frame budget (tap → onAppear → diorama
/// ready → SpriteKit attach). Grep the log for "🔎 [transition]".
enum TransitionProbe {
    private static var startedAt: CFAbsoluteTime = 0

    static func start(_ label: String) {
        startedAt = CFAbsoluteTimeGetCurrent()
        print("🔎 [transition] \(label)")
    }

    static func mark(_ label: String) {
        guard startedAt > 0 else { return }
        let ms = (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
        print("🔎 [transition] \(label) at +\(String(format: "%.0f", ms))ms")
    }
}
