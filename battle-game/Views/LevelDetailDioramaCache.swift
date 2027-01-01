import Foundation
import SpriteKit
import UIKit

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
            // Push every texture to the GPU AND WAIT for the upload to
            // finish before the scene counts as ready. Previously the
            // "finished" log fired when the upload merely STARTED, so the
            // first frame inside the briefing's fresh SpriteKit view still
            // paid the whole upload storm mid-presentation.
            let textures = Self.sceneTextures(in: scene)
            guard !textures.isEmpty else {
                DispatchQueue.main.async { [weak self] in
                    self?.completePreparation(levelId: levelId, scene: scene,
                                              buildStart: buildStart)
                }
                return
            }
            SKTexture.preload(textures) { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    self?.completePreparation(levelId: levelId, scene: scene,
                                              buildStart: buildStart)
                }
            }
        }
    }

    /// Main-thread hand-off once the scene is built AND its textures are
    /// uploaded: logs the total warm-up time, then either caches the scene
    /// for the next tap or satisfies the briefing's waiter.
    private func completePreparation(levelId: Int, scene: MainMenuBattleScene,
                                     buildStart: CFAbsoluteTime) {
        let buildMS = (CFAbsoluteTimeGetCurrent() - buildStart) * 1000
        print("🔎 [transition] diorama ready (level \(levelId)) in \(String(format: "%.0f", buildMS))ms incl. texture preload")
        preparingLevels.remove(levelId)
        let completions = waiters.removeValue(forKey: levelId) ?? []
        if completions.isEmpty {
            cachedScene = (levelId, scene)
            // Nobody is waiting (idle prewarm): pay the scene's first-frame
            // presentation cost NOW, in a hidden 1pt SpriteKit view, so the
            // briefing's own SpriteView attaches to an already-rendered
            // scene at tap time instead of stalling on its first frame.
            warmUpPresentation(scene: scene)
        } else {
            completions.forEach { $0(scene) }
        }
    }

    /// Briefly presents the scene in a hidden 1×1 SKView (in the key
    /// window, 1% alpha, no interaction) so SpriteKit builds the render
    /// list, allocates the drawable, and renders real frames during idle.
    /// Removed after ~0.6s; if the player taps mid-warm-up, the briefing's
    /// SpriteView simply takes the scene over (SpriteKit re-parents it).
    private func warmUpPresentation(scene: MainMenuBattleScene) {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.windows
            .first(where: { $0.isKeyWindow }) else { return }
        let warmView = SKView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        warmView.alpha = 0.01
        warmView.isUserInteractionEnabled = false
        warmView.backgroundColor = .clear
        warmView.presentScene(scene)
        window.addSubview(warmView)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [warmView] in
            warmView.removeFromSuperview()
        }
    }

    /// Collects every sprite texture in the built scene (hundreds of small
    /// sprites), for one batched GPU preload.
    private static func sceneTextures(in scene: SKScene) -> [SKTexture] {
        var textures: [SKTexture] = []
        scene.enumerateChildNodes(withName: "//*") { node, _ in
            if let sprite = node as? SKSpriteNode, let texture = sprite.texture {
                textures.append(texture)
            }
        }
        return textures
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
