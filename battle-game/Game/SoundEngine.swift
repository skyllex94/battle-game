import AVFoundation
import UIKit

/// Procedural sound engine — every SFX voice is synthesized once into
/// PCM buffers (retro dusk-arcade voice: zaps, booms, clicks), while
/// music comes from the shipped Sound/*.mp3 soundtracks (menu radio +
/// battle track, see below).
///
/// Usage: `SoundEngine.shared.heroShot(.blaster)`, `.explosionBig()`, etc.
/// Respects the Settings SFX toggle (`settings.sfx`, same key as
/// `SettingsStore`) and rate-limits each voice so scatter fans and tower
/// volleys can't stack into clipping.
final class SoundEngine: NSObject {

    static let shared = SoundEngine()

    // MARK: - Settings

    private let sfxKey = "settings.sfx"
    private let sfxVolumeKey = "settings.sfxVolume"
    var sfxEnabled: Bool {
        // Default ON until the user flips it in Settings.
        if UserDefaults.standard.object(forKey: sfxKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: sfxKey)
    }

    /// Master SFX level from Settings (0...1), applied to every voice.
    var sfxVolume: Float {
        if UserDefaults.standard.object(forKey: sfxVolumeKey) == nil { return 0.5 }
        return Float(min(1, max(0, UserDefaults.standard.double(forKey: sfxVolumeKey))))
    }

    // MARK: - Engine

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var cursor = 0
    private var buffers: [Voice: AVAudioPCMBuffer] = [:]
    private var lastPlay: [Voice: Double] = [:]
    private var built = false
    private var startupInProgress = false
    private var startupComplete = false
    private var startupCompletions: [() -> Void] = []
    private let lock = NSLock()
    /// Synthesis, audio graph startup, and file decoding must never hold up
    /// SwiftUI navigation or a SpriteKit frame.
    private let audioPreparationQueue = DispatchQueue(
        label: "com.battleofemra.audio-preparation",
        qos: .userInitiated
    )

    private let sampleRate = 22050.0

    // MARK: - Positional audio (proximity to the hero)

    /// World x of the listener (the hero — the scene writes this every
    /// frame). Every voice with a world position attenuates with distance
    /// and pans in stereo, so far-off battles rumble quietly and swell as
    /// the hero closes in.
    var listenerX: CGFloat = 0
    /// Inside this range a voice stays full volume.
    private let fullRange: CGFloat = 350
    /// Past this range a voice sits at the audibility floor (never 0, so
    /// distant battles still rumble faintly).
    private let hearRange: CGFloat = 1500
    private let floorGain: Float = 0.12
    /// Render format for every voice buffer AND every player-node connection,
    /// so scheduleBuffer can never hit a channel-count mismatch against the
    /// (stereo) mixer — the engine inserts the mono->stereo converter.
    private var renderFormat: AVAudioFormat? {
        AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
    }

    private override init() {
        super.init()
    }

    // MARK: - Public voices

    func heroShot(_ weapon: HeroWeapon, at x: CGFloat) {
        switch weapon {
        case .blaster: play(.blaster, volume: 0.50, at: x)
        case .scatter: play(.scatter, volume: 0.55, at: x)
        case .cannon: play(.cannon, volume: 0.85, at: x)
        // New guns reuse the nearest existing voice by feel: rapid guns
        // crack, rails/siege boom. (Dedicated synths can land later.)
        case .repeater, .shredder, .hornet, .tempest, .requiem:
            play(.scatter, volume: 0.55, at: x)
        case .piercer, .sunder:
            play(.blaster, volume: 0.55, at: x)
        // The Lancer has its own voice: a sniper's supersonic crack.
        case .lancer:
            play(.sniper, volume: 0.75, at: x)
        case .mauler, .nova, .oblivion:
            play(.cannon, volume: 0.85, at: x)
        }
    }

    func towerFire(at x: CGFloat) { play(.tower, volume: 0.42, at: x) }
    func baseFire(at x: CGFloat) { play(.baseFan, volume: 0.60, at: x) }
    func enemyFire(at x: CGFloat) { play(.enemy, volume: 0.28, at: x) }
    func allyFire(at x: CGFloat) { play(.ally, volume: 0.32, at: x) }
    /// Missile launch: the tube cracks open with an ignition blast, then
    /// the round tears away on a falling whistle.
    func missileLaunch(at x: CGFloat) {
        play(.missileLaunch, volume: 0.62, at: x)
        // The whistle trails the blast by a beat — the round clearing the
        // rail and running off into the distance. Cancelled by pause/stop
        // (epoch bump) so it can't leak into a paused menu or the next
        // scene after the level exits.
        lock.lock()
        let epoch = audioEpoch
        lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let current = self.audioEpoch
            self.lock.unlock()
            if current != epoch { return }
            self.play(.missileWhistle, volume: 0.34, at: x)
        }
    }
    /// Missile detonation on contact: a punchy mid-weight blast.
    func missileDetonate(at x: CGFloat) { play(.missileBoom, volume: 0.72, at: x) }
    /// Helicopter rotor wash: looping blade-slap phrase, positional so it
    /// swells as the gunship closes in.
    func heliRotor(at x: CGFloat) { play(.heliRotor, volume: 0.24, at: x) }
    func dryFire() { play(.dry, volume: 0.40) }

    func reloadStart() { play(.reloadStart, volume: 0.50) }
    func reloadDone() { play(.reloadDone, volume: 0.55) }
    /// Mid-reload mag-seat clack: keeps long reloads audible throughout.
    func reloadTick() { play(.reloadTick, volume: 0.45) }

    func impact(at x: CGFloat) { play(.impact, volume: 0.30, at: x) }
    func enemyDown(at x: CGFloat) { play(.enemyDown, volume: 0.55, at: x) }
    func troopDown(at x: CGFloat) { play(.enemyDown, volume: 0.40, at: x) }

    func heroHurt() { play(.heroHurt, volume: 0.60) }
    func heroDeath() {
        play(.heroDeath, volume: 0.70)
        Haptics.heroDeath()
    }

    /// Tower or HQ destroyed — big boom + heavy destruction haptics.
    /// Positioned at the structure so across-the-map kills rumble quietly.
    func structureDestroyed(playerOwned: Bool, at x: CGFloat) {
        play(.bigBoom, volume: 0.90, at: x)
        Haptics.structureDestroyed(playerOwned: playerOwned)
    }
    func explosionBig(at x: CGFloat) { play(.bigBoom, volume: 0.80, at: x) }

    func summon(at x: CGFloat) { play(.summon, volume: 0.45, at: x) }
    func pickup() { play(.pickup, volume: 0.50) }
    func uiTap() { play(.ui, volume: 0.40) }
    func weaponSwitch() { play(.weaponSwitch, volume: 0.45) }

    // MARK: - Hero movement foley (sells weight: whoosh out, thump in)
    /// Takeoff whoosh: airy rising sweep, quiet so it never fights gunfire.
    func heroJump() { play(.heroJump, volume: 0.30) }
    /// Touchdown thump scaled by fall impact 0...1 (soft hops whisper).
    func heroLand(_ impact: CGFloat) {
        play(.heroLand, volume: 0.25 + Float(min(1, max(0, impact))) * 0.45)
    }
    /// Running footfall + skid tick: very quiet, heavily rate-limited.
    func heroStep() { play(.heroStep, volume: 0.16) }

    /// Victory sting: triumphant major run over a war-drum thump.
    func victory() { play(.victory, volume: 0.70) }

    // MARK: - File soundtracks (menu radio + battle track)

    /// The title theme is exclusive to the menu. These three battle tracks
    /// rotate during gameplay.
    private static let menuTrack = "main_menu"
    private static let gameplayTracks = [
        "gameplay1",
        "gameplay2",
        "gameplay3"
    ]

    private enum SoundtrackMode { case menu, battle }

    /// One open music file, streamed in small PCM chunks through the
    /// engine so memory stays flat and playback never touches the UI thread.
    private struct MusicStream {
        var file: AVAudioFile
        var totalFrames: AVAudioFramePosition
        /// -1 = loop forever (menu theme), 0 = advance the battle playlist.
        var loops: Int
    }

    /// Music streams through the shared AVAudioEngine on purpose: its
    /// realtime render thread keeps sounding even while the UI thread
    /// stalls (AVAudioPlayer's run-loop-serviced buffering was what tore
    /// during the first mission-briefing transition).
    /// Chunk reads + scheduling serialize on this queue; two chunks stay
    /// scheduled ahead so loop seams never underrun.
    private let musicSchedulerQueue = DispatchQueue(
        label: "com.battleofemra.music-scheduler",
        qos: .userInitiated
    )
    /// Seconds of PCM per scheduled chunk.
    private static let musicChunkSeconds: Double = 2.0

    private var soundtrackMode: SoundtrackMode?
    private var soundtrackTrack: String?
    private var soundtrackPlaying = false
    /// Start already dispatched (prevents double-scheduling when start is
    /// called twice before the first queue block runs).
    private var soundtrackStarting = false
    private var soundtrackPendingMode: SoundtrackMode?
    private var soundtrackRequestID = 0
    private var musicStream: MusicStream?
    /// Chunks scheduled on the node but not yet consumed (pipeline depth).
    private var musicPendingChunks = 0
    /// Format the streaming node is currently wired with.
    private var musicNodeFormat: AVAudioFormat?
    /// A battle session owns the music (set when a battle track starts,
    /// cleared only on level exit). Lets syncMusic tell battle apart
    /// from menus after a disable/enable toggle.
    private var battleActive = false
    /// Gameplay tracks are shuffled without repeats, then reshuffled.
    /// Lock-protected: the playlist can advance from any audio queue.
    private var gameplayTrackQueue: [String] = []

    private static func soundtrackURL(for track: String) -> URL? {
        if let url = Bundle.main.url(forResource: track, withExtension: "mp3",
                                      subdirectory: "Sound") { return url }
        if let url = Bundle.main.url(forResource: track, withExtension: "mp3") { return url }
        if let url = Bundle.main.url(forResource: track, withExtension: "m4a",
                                      subdirectory: "Sound") { return url }
        return Bundle.main.url(forResource: track, withExtension: "m4a")
    }

    private func nextGameplayTrack(excluding current: String?) -> String {
        lock.lock()
        defer { lock.unlock() }
        if gameplayTrackQueue.isEmpty {
            gameplayTrackQueue = Self.gameplayTracks.shuffled()
            if gameplayTrackQueue.count > 1, gameplayTrackQueue.first == current {
                gameplayTrackQueue.append(gameplayTrackQueue.removeFirst())
            }
        }
        return gameplayTrackQueue.removeFirst()
    }

    /// Starts one track streaming through the engine. Thread-safe: the
    /// file opens on the audio preparation queue, chunk reads + scheduling
    /// serialize on the music scheduler queue — the UI thread is never
    /// involved, so navigation stalls can't tear the music.
    private func playSoundtrackTrack(_ track: String, loops: Int) {
        guard let url = Self.soundtrackURL(for: track) else { return }
        lock.lock()
        soundtrackRequestID += 1
        let requestID = soundtrackRequestID
        soundtrackTrack = track
        soundtrackPlaying = true // pending open counts as active
        musicStream = nil
        musicPendingChunks = 0
        let node = musicNode
        lock.unlock()
        // Clear whatever the previous stream left scheduled, in order.
        musicSchedulerQueue.async { node?.stop() }

        audioPreparationQueue.async { [weak self] in
            guard let self else { return }
            let file: AVAudioFile
            do {
                file = try AVAudioFile(forReading: url)
            } catch {
                self.lock.lock()
                if self.soundtrackRequestID == requestID {
                    self.soundtrackTrack = nil
                    self.soundtrackPlaying = false
                }
                self.lock.unlock()
                return
            }
            self.attachMusicNodeIfNeeded(format: file.processingFormat)
            self.lock.lock()
            guard self.soundtrackRequestID == requestID else {
                self.lock.unlock()
                return
            }
            self.musicStream = MusicStream(file: file, totalFrames: file.length,
                                           loops: loops)
            let node = self.musicNode
            self.lock.unlock()
            guard let node else { return }

            self.musicSchedulerQueue.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let paused = self.musicPaused
                self.lock.unlock()
                if !paused { node.play() }
                self.topUpMusicPipeline(requestID: requestID, node: node)
            }
        }
    }

    /// Wires the streaming node to the engine mixer, rewiring only when the
    /// file's format actually changes.
    private func attachMusicNodeIfNeeded(format: AVAudioFormat) {
        lock.lock()
        let existing = musicNode
        let connectedFormat = musicNodeFormat
        lock.unlock()

        if let node = existing {
            guard connectedFormat != format else { return }
            lock.lock()
            musicNodeFormat = format
            lock.unlock()
            engine.disconnectNodeOutput(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            return
        }
        let node = AVAudioPlayerNode()
        node.volume = musicVolume
        lock.lock()
        musicNode = node
        musicNodeFormat = format
        lock.unlock()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    /// Keeps two chunks scheduled ahead of the play head so chunk seams
    /// (and the file-end loop wrap) never underrun. Serialized on the
    /// music scheduler queue.
    private func topUpMusicPipeline(requestID: Int, node: AVAudioPlayerNode) {
        lock.lock()
        guard requestID == soundtrackRequestID else {
            lock.unlock()
            return
        }
        let pending = musicPendingChunks
        lock.unlock()
        guard pending < 2 else { return }

        guard let buffer = readMusicChunk(requestID: requestID) else {
            finishMusicStream(requestID: requestID, node: node)
            return
        }
        lock.lock()
        musicPendingChunks += 1
        lock.unlock()
        node.scheduleBuffer(buffer) { [weak self] in
            guard let self else { return }
            // Completion fires on an internal queue — hop to the scheduler.
            self.musicSchedulerQueue.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                self.musicPendingChunks = max(0, self.musicPendingChunks - 1)
                let current = self.soundtrackRequestID
                self.lock.unlock()
                guard current == requestID else { return }
                self.topUpMusicPipeline(requestID: requestID, node: node)
            }
        }
        topUpMusicPipeline(requestID: requestID, node: node)
    }

    /// Reads the next PCM chunk from the open stream file, or nil at the
    /// end of the file (or when the request was superseded).
    private func readMusicChunk(requestID: Int) -> AVAudioPCMBuffer? {
        lock.lock()
        guard requestID == soundtrackRequestID, let stream = musicStream else {
            lock.unlock()
            return nil
        }
        let file = stream.file
        let total = stream.totalFrames
        lock.unlock()

        let remaining = total - file.framePosition
        guard remaining > 0 else { return nil }
        let sampleRate = file.processingFormat.sampleRate
        let chunkFrames = AVAudioFrameCount(
            min(remaining, AVAudioFramePosition(sampleRate * Self.musicChunkSeconds)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: chunkFrames) else {
            return nil
        }
        do {
            try file.read(into: buffer, frameCount: chunkFrames)
        } catch {
            return nil
        }
        return buffer
    }

    /// File end reached: loop (menu) or advance the shuffled playlist
    /// (battle). Runs on the music scheduler queue.
    private func finishMusicStream(requestID: Int, node: AVAudioPlayerNode) {
        lock.lock()
        guard requestID == soundtrackRequestID, var stream = musicStream else {
            lock.unlock()
            return
        }
        let mode = soundtrackMode
        let current = soundtrackTrack
        if stream.loops != 0 {
            if stream.loops > 0 { stream.loops -= 1 }
            stream.file.framePosition = 0
            musicStream = stream
            lock.unlock()
            topUpMusicPipeline(requestID: requestID, node: node)
            return
        }
        musicStream = nil
        lock.unlock()

        if mode == .battle, musicEnabled {
            playSoundtrackTrack(nextGameplayTrack(excluding: current), loops: 0)
        } else {
            lock.lock()
            soundtrackPlaying = false
            lock.unlock()
        }
    }

    /// Stops the soundtrack dead. Thread-safe; node work runs on the
    /// scheduler queue so it can never race a chunk read.
    private func stopSoundtrack() {
        lock.lock()
        soundtrackMode = nil
        soundtrackTrack = nil
        soundtrackPlaying = false
        soundtrackStarting = false
        soundtrackPendingMode = nil
        soundtrackRequestID += 1
        musicStream = nil
        musicPendingChunks = 0
        let node = musicNode
        lock.unlock()
        musicSchedulerQueue.async { node?.stop() }
    }

    /// Menu theme: only `main_menu.mp3` is played, looping for the time
    /// spent in the menu/map. Idempotent while already playing.
    func startMenuMusic() {
        lock.lock()
        if soundtrackMode == .menu, soundtrackPlaying {
            lock.unlock()
            return
        }
        if soundtrackStarting, soundtrackPendingMode == .menu {
            lock.unlock()
            return
        }
        if soundtrackMode != .menu || !soundtrackPlaying {
            soundtrackStarting = true
            soundtrackPendingMode = .menu
            battleActive = false
        }
        lock.unlock()
        prepareAudio { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let shouldStartMenu = self.soundtrackPendingMode == .menu
            self.lock.unlock()
            guard shouldStartMenu else { return }
            guard self.musicEnabled else {
                self.lock.lock()
                self.soundtrackStarting = false
                self.soundtrackPendingMode = nil
                self.lock.unlock()
                return
            }
            self.lock.lock()
            self.soundtrackMode = .menu
            self.soundtrackPendingMode = nil
            self.lock.unlock()
            self.playSoundtrackTrack(Self.menuTrack, loops: -1)
            self.lock.lock()
            self.soundtrackStarting = false
            self.battleActive = false
            self.musicOn = false
            self.lock.unlock()
        }
    }

    // MARK: - Gameplay music (file track rotation)

    var musicEnabled: Bool {
        if UserDefaults.standard.object(forKey: "settings.music") == nil { return true }
        return UserDefaults.standard.bool(forKey: "settings.music")
    }

    /// Music level from Settings (0...1), kept intentionally quiet beneath
    /// gameplay effects and menu interaction.
    private var musicVolume: Float {
        let key = "settings.musicVolume"
        if UserDefaults.standard.object(forKey: key) == nil { return 0.7 * 0.25 }
        let raw = Float(min(1, max(0, UserDefaults.standard.double(forKey: key))))
        return raw * 0.25
    }

    /// Live-updates music after a volume slider drag — and hard-stops the
    /// soundtrack the moment the toggle goes off.
    func applyVolumes() {
        lock.lock()
        let node = musicNode
        let vol = musicVolume
        let enabled = musicEnabled
        lock.unlock()
        node?.volume = vol
        if !enabled {
            stopBattleMusic()
        }
    }

    /// Streaming music node on the shared engine (attached lazily on the
    /// first track, rewired per file format).
    private var musicNode: AVAudioPlayerNode?
    private var musicOn = false
    /// True while the battle loop is paused (node.pause) instead of
    /// stopped — resume continues mid-bar instead of rescheduling.
    private var musicPaused = false
    /// Bumped on every pause/stop so delayed one-shots (missile whistle)
    /// scheduled before the transition never fire into a paused menu or a
    /// departed level.
    private var audioEpoch = 0

    /// Starts the gameplay playlist (idempotent while playing). A fresh
    /// battle picks from the gameplay-only shuffle; pausing and restarting
    /// within a level resumes/continues without layering tracks.
    func startBattleMusic() {
        lock.lock()
        battleActive = true
        lock.unlock()
        guard musicEnabled else { return }
        lock.lock()
        let on = musicOn
        let paused = musicPaused
        let alreadyStartingBattle = soundtrackStarting && soundtrackPendingMode == .battle
        if !on, !alreadyStartingBattle {
            soundtrackStarting = true
            soundtrackPendingMode = .battle
            battleActive = true
        }
        lock.unlock()
        if on {
            if paused { resumeBattleMusic() }
            return
        }
        if alreadyStartingBattle { return }
        prepareAudio { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let shouldStartBattle = self.soundtrackPendingMode == .battle
            self.lock.unlock()
            guard shouldStartBattle else { return }
            guard self.musicEnabled else {
                self.lock.lock()
                self.soundtrackStarting = false
                self.soundtrackPendingMode = nil
                self.battleActive = false
                self.lock.unlock()
                return
            }
            self.lock.lock()
            let current = self.soundtrackTrack
            let stillBattle = self.battleActive
            self.lock.unlock()
            guard stillBattle else {
                self.lock.lock()
                self.soundtrackStarting = false
                self.soundtrackPendingMode = nil
                self.lock.unlock()
                return
            }
            self.lock.lock()
            self.soundtrackMode = .battle
            self.soundtrackPendingMode = nil
            self.lock.unlock()
            self.playSoundtrackTrack(self.nextGameplayTrack(excluding: current), loops: 0)
            self.lock.lock()
            self.musicOn = true
            self.musicPaused = false
            self.soundtrackStarting = false
            self.lock.unlock()
        }
    }

    /// Stops the battle track (menu radio stays stopped too — the level
    /// is still in charge until stopAllBattleAudio hands back to menus).
    func stopBattleMusic() {
        lock.lock()
        musicOn = false
        musicPaused = false
        lock.unlock()
        stopSoundtrack()
    }

    /// Pauses the battle track mid-song (position preserved for resume).
    /// No-op unless the track is currently playing.
    func pauseBattleMusic() {
        lock.lock()
        let on = musicOn
        let paused = musicPaused
        lock.unlock()
        guard on, !paused else { return }
        lock.lock()
        musicPaused = true
        soundtrackPlaying = false
        let node = musicNode
        lock.unlock()
        musicSchedulerQueue.async { node?.pause() }
    }

    /// Resumes a paused battle track. No-op unless paused.
    func resumeBattleMusic() {
        lock.lock()
        let on = musicOn
        let paused = musicPaused
        lock.unlock()
        guard on, paused else { return }
        lock.lock()
        musicPaused = false
        soundtrackPlaying = true
        let node = musicNode
        lock.unlock()
        musicSchedulerQueue.async { node?.play() }
    }

    /// Cuts every in-flight SFX one-shot and cancels pending delayed
    /// tails (missile whistle). Music is untouched — pair with
    /// pause/stopBattleMusic for the full freeze.
    func stopBattleSFX() {
        lock.lock()
        audioEpoch += 1
        let nodes = players
        lock.unlock()
        for node in nodes { node.stop() }
    }

    /// Pause/menu freeze: cut active SFX and delayed tails while the
    /// background music keeps playing. Fresh UI taps can still sound.
    func pauseBattleAudio() {
        stopBattleSFX()
    }

    /// Music never pauses with the simulation, so there is nothing to resume.
    func resumeBattleAudio() {
        // Intentionally empty: the soundtrack runs beneath pause overlays.
    }

    /// Hard stop when leaving the level (quit, map, continue, disappear):
    /// battle track stopped + every SFX tail cut + delayed tails cancelled
    /// so nothing leaks into the menu — then the menu radio takes over.
    func stopAllBattleAudio() {
        lock.lock()
        audioEpoch += 1
        let nodes = players
        musicOn = false
        musicPaused = false
        battleActive = false
        lock.unlock()
        for node in nodes { node.stop() }
        stopSoundtrack()
        startMenuMusic()
    }

    /// Poll-friendly toggle sync (the scene calls this ~1/sec, Settings
    /// calls it on the music toggle): battle keeps its track, menus keep
    /// the radio; flipping music on starts the right one, off stops all.
    func syncMusic() {
        if musicEnabled {
            lock.lock()
            let battle = battleActive
            lock.unlock()
            if battle { startBattleMusic() } else { startMenuMusic() }
        } else {
            stopBattleMusic()
        }
    }

    /// 4-bar loop, 142 BPM, Em – C – G – D: four-on-the-floor kicks,
    /// backbeat snares, 8th hats, driving root bass, palm-muted power-chord
    /// chugs with a fill into the top. Peak-normalized, click-free seam.
    private func buildBattleLoop() -> AVAudioPCMBuffer? {
        let bpm = 142.0
        let step = 60.0 / bpm / 4 // 16th note
        let bars = 4
        let total = step * 16 * Double(bars)
        guard let (buffer, _) = pcm(total),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var mix = [Double](repeating: 0, count: n)
        let roots = [82.41, 65.41, 98.0, 73.42] // E2 C2 G2 D2
        for bar in 0..<bars {
            let barStart = Double(bar) * 16 * step
            if bar == 0 { addCrash(&mix, at: barStart) }
            for s in 0..<16 {
                let t = barStart + Double(s) * step
                if s % 2 == 0 { addHat(&mix, at: t, open: s == 14) }
                if s % 4 == 0 || (bar == 3 && s == 14) { addKick(&mix, at: t) }
                if s == 4 || s == 12 { addSnare(&mix, at: t, gain: 1.0) }
                if s % 2 == 0 {
                    let root = roots[bar]
                    let f = (s == 10) ? root * 2 : root // octave pop
                    addBass(&mix, at: t, freq: f, dur: step * 2 * 0.92)
                    addChug(&mix, at: t, root: root, dur: step * 2 * 0.9, accent: s % 4 == 0)
                }
            }
            if bar == 3 {
                // Fill into the top: rising snare 16ths (kept clear of the seam).
                for (k, s) in [11, 12, 13, 14].enumerated() {
                    addSnare(&mix, at: barStart + Double(s) * step, gain: 0.5 + 0.18 * Double(k))
                }
            }
        }
        // Seam guard: 12ms fade so the loop never clicks.
        let fade = Int(0.012 * sampleRate)
        for j in 0..<min(fade, n) {
            mix[n - 1 - j] *= Double(j) / Double(fade)
        }
        var peak = 0.0
        for v in mix { peak = max(peak, abs(v)) }
        let norm = peak > 0 ? 0.7 / peak : 1.0
        for i in 0..<n { data[i] = Float(mix[i] * norm) }
        return buffer
    }

    private func addKick(_ mix: inout [Double], at t: Double) {
        let dur = 0.14
        let start = Int(t * sampleRate)
        let count = Int(dur * sampleRate)
        var phase = 0.0
        for j in 0..<count {
            let idx = start + j
            if idx >= mix.count { break }
            let lt = Double(j) / sampleRate
            let freq = 40.0 + 90.0 * exp(-lt * 45.0)
            phase += 2.0 * .pi * freq / sampleRate
            mix[idx] += sin(phase) * exp(-lt * 28.0) * 1.0
                + Double.random(in: -1...1) * exp(-lt * 160.0) * 0.22
        }
    }

    private func addSnare(_ mix: inout [Double], at t: Double, gain: Double) {
        let dur = 0.16
        let start = Int(t * sampleRate)
        let count = Int(dur * sampleRate)
        var phase = 0.0
        var lp = 0.0
        for j in 0..<count {
            let idx = start + j
            if idx >= mix.count { break }
            let lt = Double(j) / sampleRate
            phase += 2.0 * .pi * 190.0 / sampleRate
            let raw = Double.random(in: -1...1)
            lp += 0.45 * (raw - lp)
            mix[idx] += (lp * exp(-lt * 32.0) * 0.9 + sin(phase) * exp(-lt * 40.0) * 0.5) * gain
        }
    }

    private func addHat(_ mix: inout [Double], at t: Double, open: Bool) {
        let dur = open ? 0.11 : 0.035
        let start = Int(t * sampleRate)
        let count = Int(dur * sampleRate)
        var lp = 0.0
        for j in 0..<count {
            let idx = start + j
            if idx >= mix.count { break }
            let lt = Double(j) / sampleRate
            let raw = Double.random(in: -1...1)
            lp += 0.9 * (raw - lp) // very bright: keep the sizzle on top
            mix[idx] += (raw - lp) * exp(-lt * (open ? 30.0 : 140.0)) * (open ? 0.30 : 0.22)
        }
    }

    private func addCrash(_ mix: inout [Double], at t: Double) {
        let dur = 0.7
        let start = Int(t * sampleRate)
        let count = Int(dur * sampleRate)
        var lp = 0.0
        for j in 0..<count {
            let idx = start + j
            if idx >= mix.count { break }
            let lt = Double(j) / sampleRate
            let raw = Double.random(in: -1...1)
            lp += 0.55 * (raw - lp)
            mix[idx] += (raw - lp * 0.5) * exp(-lt * 7.0) * 0.30
        }
    }

    private func addBass(_ mix: inout [Double], at t: Double, freq: Double, dur: Double) {
        let start = Int(t * sampleRate)
        let count = Int(dur * sampleRate)
        var phase = 0.0
        for j in 0..<count {
            let idx = start + j
            if idx >= mix.count { break }
            let lt = Double(j) / sampleRate
            phase += 2.0 * .pi * freq / sampleRate
            // Gated 8th: punchy attack, palm-muted sustain, click-free release.
            let attack = min(1.0, lt / 0.004)
            let rel = min(1.0, (dur - lt) / (dur * 0.2))
            let env = attack * rel * (0.72 + 0.28 * exp(-lt * 18.0))
            let pick = lt < 0.01 ? Double.random(in: -1...1) * 0.3 : 0
            mix[idx] += (tanh(sin(phase) * 2.2) * 0.7 + pick) * env * 0.55
        }
    }

    private func addChug(_ mix: inout [Double], at t: Double, root: Double, dur: Double, accent: Bool) {
        // Power chord an octave above the bass root: root + fifth + octave.
        let r = root * 2
        let freqs = [r, r * 1.5, r * 2]
        let start = Int(t * sampleRate)
        let count = Int(dur * sampleRate)
        var phases = [0.0, 0.0, 0.0]
        let detune = [1.003, 0.997, 1.0]
        var lp = 0.0
        for j in 0..<count {
            let idx = start + j
            if idx >= mix.count { break }
            let lt = Double(j) / sampleRate
            var s = 0.0
            for v in 0..<3 {
                phases[v] += 2.0 * .pi * freqs[v] * detune[v] / sampleRate
                let cyc = phases[v].truncatingRemainder(dividingBy: 2.0 * .pi) / (2.0 * .pi)
                s += cyc * 2.0 - 1.0
            }
            s /= 3.0
            lp += 0.25 * (s - lp) // heavy cab: shave the fizz
            let attack = min(1.0, lt / 0.003)
            let rel = min(1.0, (dur - lt) / (dur * 0.15))
            let env = attack * rel * (0.7 + 0.3 * exp(-lt * 22.0))
            mix[idx] += tanh(lp * 3.0) * env * (accent ? 0.34 : 0.27)
        }
    }

    // MARK: - Playback core

    private enum Voice: String, CaseIterable {
        case blaster, scatter, cannon, sniper
        case tower, baseFan, enemy, ally, heliRotor
        case missileLaunch, missileWhistle, missileBoom
        case dry, reloadStart, reloadDone, reloadTick
        case impact, enemyDown, heroHurt, heroDeath, bigBoom
        case summon, pickup, ui, weaponSwitch, victory
        case heroJump, heroLand, heroStep

        /// Minimum seconds between re-triggers of the same voice.
        var minInterval: Double {
            switch self {
            case .blaster: return 0.05
            case .scatter: return 0.08
            case .cannon: return 0.15
            case .sniper: return 0.12
            case .tower: return 0.09
            case .baseFan: return 0.20
            case .enemy, .ally: return 0.09
            case .heliRotor: return 0.80
            case .missileLaunch: return 0.22
            case .missileWhistle: return 0.22
            case .missileBoom: return 0.18
            case .dry: return 0.25
            case .reloadStart, .reloadDone: return 0.20
            case .reloadTick: return 0.30
            case .impact: return 0.03
            case .enemyDown: return 0.08
            case .heroHurt: return 0.15
            case .heroDeath: return 0.30
            case .bigBoom: return 0.30
            case .summon: return 0.20
            case .pickup: return 0.10
            case .ui: return 0.05
            case .weaponSwitch: return 0.08
            case .victory: return 1.0
            case .heroJump: return 0.18
            case .heroLand: return 0.12
            case .heroStep: return 0.22
            }
        }
    }

    private func play(_ voice: Voice, volume: Float, at x: CGFloat? = nil) {
        guard sfxEnabled else { return }
        lock.lock()
        let isPrepared = startupComplete
        lock.unlock()
        guard isPrepared else {
            prepareAudio { [weak self] in
                self?.play(voice, volume: volume, at: x)
            }
            return
        }
        lock.lock()
        let now = CFAbsoluteTimeGetCurrent()
        if let last = lastPlay[voice], now - last < voice.minInterval {
            lock.unlock()
            return
        }
        lastPlay[voice] = now
        let lx = listenerX
        lock.unlock()

        // Proximity: quadratic falloff past fullRange down to the floor,
        // plus stereo pan by side. Listener-centered voices (reload, UI,
        // hero) skip attenuation entirely.
        var gain: Float = 1
        var pan: Float = 0
        if let x {
            let dist = abs(x - lx)
            let t = min(1, max(0, (dist - fullRange) / (hearRange - fullRange)))
            let att = 1 - t
            let attF = Float(att)
            gain = floorGain + (1 - floorGain) * attF * attF
            pan = min(1, max(-1, Float((x - lx) / 700)))
        }

        guard let buffer = buffer(for: voice) else { return }
        // Near-identical repeats: real firearms don't wander in pitch, so
        // keep the wander tiny on guns (rate also stretches time) and let
        // impacts vary a touch more.
        let wobble: Float
        switch voice {
        case .impact: wobble = 0.04
        case .blaster, .scatter, .cannon, .sniper, .tower, .baseFan, .enemy,
             .ally, .bigBoom, .enemyDown, .heroDeath:
            wobble = 0.01
        default: wobble = 0.02
        }
        let rate = 1.0 + Float.random(in: -wobble...wobble)

        lock.lock()
        guard !players.isEmpty else { lock.unlock(); return }
        let node = players[cursor]
        cursor = (cursor + 1) % players.count
        lock.unlock()

        node.volume = volume * gain * sfxVolume
        node.pan = pan
        node.scheduleBuffer(buffer, at: nil, options: [])
        // Per-play pitch via a fresh rate each trigger.
        node.rate = rate
        if !node.isPlaying { node.play() }
    }

    // MARK: - Startup

    /// Prepares the audio graph and synthesized SFX away from the UI thread.
    /// The main menu calls this early so deployment never waits for audio.
    func warmUp() {
        prepareAudio()
    }

    /// Coalesces concurrent callers behind one background startup. Actions
    /// that arrive before warm-up finishes resume on main when the engine is
    /// ready rather than building buffers during a navigation transition.
    private func prepareAudio(completion: (() -> Void)? = nil) {
        lock.lock()
        if startupComplete {
            lock.unlock()
            if let completion { DispatchQueue.main.async(execute: completion) }
            return
        }
        if let completion { startupCompletions.append(completion) }
        guard !startupInProgress else {
            lock.unlock()
            return
        }
        startupInProgress = true
        lock.unlock()

        audioPreparationQueue.async { [weak self] in
            guard let self else { return }
            self.ensureStarted()
            self.lock.lock()
            self.startupComplete = true
            self.startupInProgress = false
            let completions = self.startupCompletions
            self.startupCompletions.removeAll()
            self.lock.unlock()
            DispatchQueue.main.async {
                completions.forEach { $0() }
            }
        }
    }

    private func ensureStarted() {
        lock.lock()
        let needsBuild = !built
        lock.unlock()
        if needsBuild { buildAll() }

        lock.lock()
        let running = engine.isRunning
        lock.unlock()
        guard !running else { return }
        lock.lock()
        defer { lock.unlock() }
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Audio stays silent; game must never crash over sound.
            return
        }
        #endif
        for _ in 0..<10 {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: renderFormat)
            players.append(node)
        }
        do {
            try engine.start()
        } catch {
            // Silent fallback.
        }
    }

    private func buffer(for voice: Voice) -> AVAudioPCMBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return buffers[voice]
    }

    private func buildAll() {
        lock.lock()
        guard !built else { lock.unlock(); return }
        lock.unlock()

        var made: [Voice: AVAudioPCMBuffer] = [:]
        // Action-grade voices: muzzle crack + dropping body + sub weight,
        // soft-clipped for grit. No chirpy pew sweeps, no coin arpeggios.
        // Realistic firearms: supersonic crack + powder body + dirt tail +
        // outdoor slapback. Distant/suppressed voices get extra lowpass.
        // Realistic firearms: supersonic crack forward, lean body, restrained
        // sub — no bass-drum thump. Distant/suppressed voices get lowpass.
        // Firearms voice: airy "tshsst" crack forward, lean body, restrained
        // sub — snap and hiss, never a bass-drum thump.
        made[.blaster] = actionShot(bodyF0: 280, bodyF1: 110, dur: 0.15, crack: 1.1, sub: 0.25, drive: 1.2, hiss: 1.3, body: 0.55)
        made[.scatter] = actionShot(bodyF0: 190, bodyF1: 65, dur: 0.22, crack: 1.3, sub: 0.45, drive: 1.4, hiss: 1.1, body: 0.7)
        made[.cannon] = plasmaBlast()
        made[.sniper] = sniperShot()
        made[.tower] = actionShot(bodyF0: 230, bodyF1: 85, dur: 0.18, crack: 0.9, sub: 0.4, drive: 1.3, hiss: 0.7, body: 0.9)
        made[.baseFan] = actionShot(bodyF0: 160, bodyF1: 52, dur: 0.30, crack: 1.0, sub: 0.6, drive: 1.4, hiss: 0.8, body: 0.9)
        made[.enemy] = actionShot(bodyF0: 360, bodyF1: 140, dur: 0.12, crack: 0.6, sub: 0.25, drive: 1.2, distance: 0.6, hiss: 0.4, body: 0.8)
        made[.ally] = actionShot(bodyF0: 280, bodyF1: 105, dur: 0.14, crack: 0.7, sub: 0.35, drive: 1.2, distance: 0.25, hiss: 0.6, body: 0.8)
        made[.heliRotor] = helicopterRotor()
        made[.missileLaunch] = missileLaunch()
        made[.missileWhistle] = missileWhistle()
        made[.missileBoom] = missileDetonation()
        made[.dry] = metalTick()
        made[.reloadStart] = rackPair(up: false)
        made[.reloadDone] = rackPair(up: true)
        made[.reloadTick] = metalTick()
        made[.impact] = groundThud()
        made[.enemyDown] = actionShot(bodyF0: 150, bodyF1: 50, dur: 0.30, crack: 0.7, sub: 0.9, drive: 2.2)
        made[.heroHurt] = actionShot(bodyF0: 130, bodyF1: 62, dur: 0.22, crack: 0.6, sub: 1.0, drive: 3.0)
        made[.heroDeath] = actionShot(bodyF0: 200, bodyF1: 34, dur: 0.70, crack: 0.8, sub: 1.3, drive: 2.5)
        made[.bigBoom] = cinematicBoom()
        made[.summon] = radioSquelch()
        made[.pickup] = tacticalConfirm()
        made[.victory] = triumph()
        made[.ui] = uiClick()
        made[.weaponSwitch] = rackPair(up: true, light: true)
        made[.heroJump] = jumpWhoosh()
        made[.heroLand] = landThump()
        made[.heroStep] = stepTick()

        lock.lock()
        buffers = made
        built = true
        lock.unlock()
    }

    // MARK: - Synthesis helpers (mono Float32 @ sampleRate)

    // MARK: - Synthesis: action-grade (crack + body + sub + grit)

    private func pcm(_ dur: Double) -> (AVAudioPCMBuffer, AVAudioFormat)? {
        guard let format = renderFormat,
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(dur * sampleRate)) else {
            return nil
        }
        buffer.frameLength = buffer.frameCapacity
        return (buffer, format)
    }

    /// Soft clipper: tube-like grit without harsh digital clipping.
    private func grit(_ x: Double, _ drive: Double) -> Double {
        tanh(x * drive) / tanh(drive)
    }

    /// Realistic gunshot: airy "tshsst" hiss-crack over a lean dropping
    /// body, restrained sub, dark dirt tail, outdoor slapback. `hiss`
    /// sets the sibilant bite; `body` scales the tonal weight; `distance`
    /// darkens far/suppressed shots. No pew sweeps.
    private func actionShot(bodyF0: Double, bodyF1: Double, dur: Double,
                            crack: Double, sub: Double, drive: Double,
                            distance: Double = 0, hiss: Double = 0.5, body: Double = 1.0) -> AVAudioPCMBuffer? {
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var dry = [Double](repeating: 0, count: n)
        var phase = 0.0
        var subPhase = 0.0
        var bodyLP = 0.0
        var tailLP = 0.0
        var hissLP = 0.0
        let nearCrack = crack * (1.0 - distance * 0.4)
        let nearHiss = hiss * (1.0 - distance * 0.55)
        let bright = max(0.12, 0.35 - distance * 0.18)
        let dark = 0.10 + distance * 0.22
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let k = t / dur
            let freq = bodyF0 + (bodyF1 - bodyF0) * k
            phase += 2.0 * .pi * freq / sampleRate
            subPhase += 2.0 * .pi * freq * 0.5 / sampleRate
            let attack = min(1.0, t / 0.001)
            let raw = Double.random(in: -1...1)
            let crackEnv = exp(-t * 320.0)
            // Sibilant "tss": highpassed noise, ~14ms airy tail.
            hissLP += 0.85 * (raw - hissLP)
            let tss = (raw - hissLP) * exp(-t * 70.0) * nearHiss
            bodyLP += bright * (raw - bodyLP)
            let bodyEnv = attack * exp(-t * 30.0)
            tailLP += dark * (raw - tailLP)
            let tailEnv = exp(-t * 10.0)
            let subEnv = attack * exp(-t * 12.0)
            dry[i] = (raw * nearCrack * crackEnv + tss
                + (sin(phase) * 0.6 + bodyLP * 1.4) * bodyEnv * body
                + sin(subPhase) * sub * subEnv
                + tailLP * tailEnv * 0.5) * 0.5
        }
        // Outdoor slapback: one 45ms lowpassed echo off the far ridge.
        let delay = Int(0.045 * sampleRate)
        var echoLP = 0.0
        for i in 0..<n {
            var s = dry[i]
            if i >= delay {
                echoLP += 0.2 * (dry[i - delay] - echoLP)
                s += echoLP * 0.22
            }
            data[i] = Float(grit(s, drive) * 0.9)
        }
        return buffer
    }

    /// Plasma cannon: an 80ms charge whine swelling upward, then a bright
    /// energy discharge — falling sizzle, ringing partials, ionized tail.
    /// The charge is part of the blast itself, so trigger feel stays instant.
    private func plasmaBlast() -> AVAudioPCMBuffer? {
        let charge = 0.08, dur = 0.42
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var chargePhase = 0.0
        var dumpPhase = 0.0
        var ringA = 0.0, ringB = 0.0
        var sizzleLP = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let raw = Double.random(in: -1...1)
            var s = 0.0
            if t < charge {
                // Charge whine: swelling sine sweeping upward + rising hiss.
                let k = t / charge
                let freq = 250.0 + 1150.0 * k * k
                chargePhase += 2.0 * .pi * freq / sampleRate
                let swell = sin(0.5 * .pi * k)
                s += sin(chargePhase) * swell * 0.55
                s += raw * 0.10 * swell
            } else {
                // Discharge.
                let bt = t - charge
                let freq = 180.0 + 1420.0 * exp(-bt * 14.0)
                dumpPhase += 2.0 * .pi * freq / sampleRate
                let cyc = dumpPhase.truncatingRemainder(dividingBy: 2.0 * .pi) / (2.0 * .pi)
                let saw = cyc * 2.0 - 1.0
                // Ionized sizzle: bright noise that falls off fast.
                sizzleLP += 0.7 * (raw - sizzleLP)
                let sizzle = (raw - sizzleLP) * exp(-bt * 30.0)
                // Ringing energy partials.
                ringA += 2.0 * .pi * 2400.0 / sampleRate
                ringB += 2.0 * .pi * 3150.0 / sampleRate
                let rings = (sin(ringA) + sin(ringB) * 0.6) * exp(-bt * 10.0) * 0.35
                let dumpEnv = exp(-bt * 12.0)
                s += (saw * 0.8 + sizzle * 0.9 + rings) * dumpEnv + rings * 0.4
            }
            data[i] = Float(grit(s * 0.6, 1.6) * 0.9)
        }
        return buffer
    }

    /// Sniper crack (Lancer): a violent supersonic snap — bright broadband
    /// crack that dies in ~25ms over a lean tonal body — then the round's
    /// doppler-falling whine as it streaks away downrange.
    private func sniperShot() -> AVAudioPCMBuffer? {
        let dur = 0.45
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var whinePhase = 0.0
        var crackLP = 0.0
        var bodyLP = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let k = t / dur
            let raw = Double.random(in: -1...1)
            // Supersonic crack: bright highpassed burst, gone almost at once.
            crackLP += 0.75 * (raw - crackLP)
            let crack = (raw - crackLP) * exp(-t * 90.0) * 1.1
            // Lean body: dropping tone + grit, restrained under the crack.
            let freq = 320.0 - 180.0 * k
            phase += 2.0 * .pi * freq / sampleRate
            bodyLP += 0.3 * (raw - bodyLP)
            let body = (sin(phase) * 0.5 + bodyLP * 0.9) * exp(-t * 22.0)
            // Falling whine: the round streaking away (doppler slide down).
            let whineFreq = 2600.0 * exp(-t * 3.2) + 500.0
            whinePhase += 2.0 * .pi * whineFreq / sampleRate
            let whine = sin(whinePhase) * exp(-t * 6.5) * 0.28 * min(1, t / 0.01)
            let attack = min(1.0, t / 0.001)
            data[i] = Float(grit((crack + body + whine) * attack * 0.55, 1.5) * 0.9)
        }
        return buffer
    }

    /// Dry-fire tick: metallic striker click, no body.
    private func metalTick() -> AVAudioPCMBuffer? {
        let dur = 0.06
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var lp = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            phase += 2.0 * .pi * 1900.0 / sampleRate
            let env = exp(-t * 140.0)
            let raw = Double.random(in: -1...1)
            lp += 0.6 * (raw - lp)
            data[i] = Float((sin(phase) * 0.5 + (raw - lp) * 0.6) * env * 0.5)
        }
        return buffer
    }

    /// Dirt thud for projectile impacts: low thump + muffled grit.
    private func groundThud() -> AVAudioPCMBuffer? {
        let dur = 0.09
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var lp = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            phase += 2.0 * .pi * 110.0 / sampleRate
            let env = exp(-t * 55.0)
            let raw = Double.random(in: -1...1)
            lp += 0.25 * (raw - lp)
            data[i] = Float(grit((sin(phase) + lp * 0.8) * env * 0.6, 1.5) * 0.8)
        }
        return buffer
    }

    // MARK: - Missile synthesis (launch, flight, detonation)

    /// Tube launch: a hard ignition crack, a sub thump under it and a
    /// rocket-motor roar that climbs as the round leaves the rail. The
    /// roar trails off into the distance instead of cutting out.
    private func missileLaunch() -> AVAudioPCMBuffer? {
        let dur = 0.5
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var motorPhase = 0.0
        var subPhase = 0.0
        var roarLP = 0.0
        var hissLP = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let raw = Double.random(in: -1...1)
            // Motor tone climbs out of the tube, then sags as it recedes.
            let freq = 110.0 + 260.0 * exp(-t * 4.5) - 40.0 * t
            motorPhase += 2.0 * .pi * freq / sampleRate
            subPhase += 2.0 * .pi * freq * 0.5 / sampleRate
            roarLP += 0.22 * (raw - roarLP)
            hissLP += 0.72 * (raw - hissLP)
            // Ignition crack at the very start of the shot.
            let crack = (raw - hissLP) * exp(-t * 220.0) * 0.9
            // Motor roar: filtered noise plus the pitched core.
            let roar = (roarLP * 1.7 + sin(motorPhase) * 0.45) * exp(-t * 3.4)
            // Sub thump under the crack.
            let thump = sin(subPhase) * exp(-t * 24.0) * 0.85
            // Air rush swelling as the round accelerates away.
            let rush = (raw - hissLP) * min(1.0, t / 0.04) * exp(-t * 5.0) * 0.35
            let sample = (crack + roar + thump + rush) * 0.5
            data[i] = Float(grit(sample, 1.9) * 0.95)
        }
        return buffer
    }

    /// Round in flight: a doppler whistle sliding down as it streaks off,
    /// over a thin wash of air. Quiet — it sells speed, not presence.
    private func missileWhistle() -> AVAudioPCMBuffer? {
        let dur = 0.42
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var washLP = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            // Falling pitch: the classic receding-missile doppler.
            let freq = 1650.0 * exp(-t * 4.0) + 240.0
            phase += 2.0 * .pi * freq / sampleRate
            let raw = Double.random(in: -1...1)
            washLP += 0.30 * (raw - washLP)
            let whistle = sin(phase) * exp(-t * 4.6) * 0.55
            let wash = (raw - washLP) * exp(-t * 6.0) * 0.45
            // Fade in fast so the whistle doesn't pop when it starts.
            let env = min(1.0, t / 0.02)
            data[i] = Float((whistle + wash) * env * 0.5)
        }
        return buffer
    }

    /// Contact detonation: sub drop, sharp crack, debris crackle and a
    /// rolling dirt tail. Between a rifle shot and a structure collapse.
    private func missileDetonation() -> AVAudioPCMBuffer? {
        let dur = 0.6
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var crackLP = 0.0
        var bodyLP = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let k = t / dur
            let freq = 120.0 - 74.0 * k
            phase += 2.0 * .pi * freq / sampleRate
            let raw = Double.random(in: -1...1)
            crackLP += 0.62 * (raw - crackLP)
            bodyLP += 0.10 * (raw - bodyLP)
            let attack = min(1.0, t / 0.002)
            // Early sharp crack settling into a rolling body.
            let crack = (raw - crackLP) * max(0.0, 1.0 - k * 3.0) * exp(-t * 26.0)
            let body = (sin(phase) * 1.1 + bodyLP * 1.7) * exp(-t * 5.0)
            data[i] = Float(grit((crack * 0.9 + body) * attack * 0.5, 2.2) * 0.9)
        }
        return buffer
    }

    // MARK: - Movement foley synthesis (soft, never fights gunfire)

    /// Rotary-wing loop: a low blade-passage thump (the "wop wop") over a
    /// wash of filtered air. Runs ~2.4s so successive triggers overlap into
    /// a continuous rotor note.
    private func helicopterRotor() -> AVAudioPCMBuffer? {
        let dur = 2.4
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var thumpPhase = 0.0
        var washLP = 0.0
        var slapLP = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            // 3.55 blade passes per second, sharpened into a chop envelope.
            let blade = pow(max(0, sin(2.0 * .pi * 3.55 * t)), 3)
            let chop = 0.35 + 0.65 * blade
            let thumpFreq = 46.0 + 14.0 * blade
            thumpPhase += 2.0 * .pi * thumpFreq / sampleRate
            let rawWash = Double.random(in: -1...1)
            washLP += 0.055 * (rawWash - washLP)
            let rawSlap = Double.random(in: -1...1)
            slapLP += 0.35 * (rawSlap - slapLP)
            let slap = pow(blade, 4) * slapLP * 0.22
            let body = sin(thumpPhase) * 0.55
            let wash = washLP * 0.9 * chop
            let sample = (body + wash + slap) * (0.7 + 0.3 * blade)
            // Soft edges so overlapping triggers never click.
            let fade = min(1, t / 0.15) * min(1, (dur - t) / 0.15)
            data[i] = Float(grit(sample * 0.55, 1.2) * fade)
        }
        return buffer
    }

    /// Takeoff whoosh: short rising air sweep (noise + swelling sine up).
    private func jumpWhoosh() -> AVAudioPCMBuffer? {
        let dur = 0.16
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var lp = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let k = t / dur
            let freq = 220.0 + 480.0 * k
            phase += 2.0 * .pi * freq / sampleRate
            let raw = Double.random(in: -1...1)
            lp += 0.35 * (raw - lp)
            let swell = sin(.pi * min(1, k * 1.15))
            data[i] = Float((sin(phase) * 0.35 + lp * 0.5) * swell * 0.5)
        }
        return buffer
    }

    /// Touchdown thump: soft low sine + dirt grit. Volume scales impact.
    private func landThump() -> AVAudioPCMBuffer? {
        let dur = 0.12
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var lp = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            phase += 2.0 * .pi * 95.0 / sampleRate
            let env = exp(-t * 42.0)
            let raw = Double.random(in: -1...1)
            lp += 0.22 * (raw - lp)
            data[i] = Float(grit((sin(phase) * 0.9 + lp * 0.7) * env * 0.6, 1.6) * 0.8)
        }
        return buffer
    }

    /// Footfall tick: tiny filtered tap, felt more than heard.
    private func stepTick() -> AVAudioPCMBuffer? {
        let dur = 0.05
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var lp = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let raw = Double.random(in: -1...1)
            lp += 0.30 * (raw - lp)
            data[i] = Float(lp * exp(-t * 120.0) * 0.5)
        }
        return buffer
    }

    /// Cinematic structure explosion: sub drop + rolling body + early
    /// crackle, soft-clipped. One full second of weight.
    private func cinematicBoom() -> AVAudioPCMBuffer? {
        let dur = 0.9
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var lp = 0.0
        var lp2 = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let k = t / dur
            let freq = 90.0 - 62.0 * k
            phase += 2.0 * .pi * freq / sampleRate
            let attack = min(1.0, t / 0.003)
            let env = attack * exp(-t * 4.2)
            let raw = Double.random(in: -1...1)
            lp += 0.25 * (raw - lp)   // crackle
            lp2 += 0.06 * (raw - lp2) // rolling body
            // Early crackle that settles into a rolling boom.
            let crackleMix = max(0.0, 1.0 - k * 2.2)
            let mix = sin(phase) * env * 1.1 + lp * env * crackleMix + lp2 * env * 1.6
            data[i] = Float(grit(mix * 0.5, 2.5) * 0.9)
        }
        return buffer
    }

    /// Radio squelch for summons: filtered noise swell + low confirm blip.
    private func radioSquelch() -> AVAudioPCMBuffer? {
        let dur = 0.24
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var lp = 0.0
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let k = t / dur
            let raw = Double.random(in: -1...1)
            lp += 0.30 * (raw - lp)
            let swell = sin(.pi * k)
            var sample = lp * swell * 0.9
            if t > 0.16 {
                let bt = t - 0.16
                phase += 2.0 * .pi * 240.0 / sampleRate
                sample += sin(phase) * exp(-bt * 30.0) * 0.5
            }
            data[i] = Float(sample * 0.6)
        }
        return buffer
    }

    /// Tactile UI click: short tick + quiet body, no chirp.
    private func uiClick() -> AVAudioPCMBuffer? {
        let dur = 0.045
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            phase += 2.0 * .pi * 900.0 / sampleRate
            let raw = Double.random(in: -1...1)
            let env = exp(-t * 130.0)
            data[i] = Float((sin(phase) * 0.5 + raw * 0.25) * env * 0.5)
        }
        return buffer
    }

    /// Weapon handling: dry metal rack. Full reloads get a second heavier
    /// rack + low confirm thump; weapon swaps stay light and fast.
    private func rackPair(up: Bool, light: Bool = false) -> AVAudioPCMBuffer? {
        let dur = light ? 0.12 : (up ? 0.24 : 0.16)
        let gap = light ? 0.05 : (up ? 0.10 : 0.06)
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        for i in 0..<n {
            let t = Double(i) / sampleRate
            data[i] = Float(clack(at: t, when: 0, heavy: !light) +
                            clack(at: t, when: gap, heavy: up && !light) +
                            confirmThump(at: t, when: up && !light ? 0.16 : -1))
        }
        return buffer
    }

    /// One metal clack: bright strike + low thunk, fast decay.
    private func clack(at t: Double, when: Double, heavy: Bool) -> Double {
        guard t >= when else { return 0 }
        let lt = t - when
        let raw = Double.random(in: -1...1)
        let amp = heavy ? 0.9 : 0.6
        return (raw * exp(-lt * 110.0) * 0.7 + sin(2.0 * .pi * 170.0 * lt) * exp(-lt * 70.0) * 0.5) * amp * 0.5
    }

    /// Low confirm thump at the tail of a finished reload. `when` < 0 skips.
    private func confirmThump(at t: Double, when: Double) -> Double {
        guard when >= 0, t >= when else { return 0 }
        let lt = t - when
        return sin(2.0 * .pi * 140.0 * lt) * exp(-lt * 40.0) * 0.4
    }

    /// Tactical pickup confirm: tick head + two low solid tones.
    /// Deliberately an octave below coin-chime territory.
    private func tacticalConfirm() -> AVAudioPCMBuffer? {
        let notes = [330.0, 495.0]
        let noteDur = 0.07
        let dur = noteDur * Double(notes.count) + 0.06
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let idx = min(notes.count - 1, Int(t / noteDur))
            let lt = t - Double(idx) * noteDur
            phase += 2.0 * .pi * notes[idx] / sampleRate
            var sample = sin(phase) * exp(-lt * 24.0) * 0.8
            if t < 0.015 { sample += Double.random(in: -1...1) * 0.35 }
            data[i] = Float(sample * 0.5)
        }
        return buffer
    }

    /// Victory sting: war-drum thump under a rising E-major run
    /// (E–G#–B–E) with a final shimmering octave. Bold, not chirpy.
    private func triumph() -> AVAudioPCMBuffer? {
        let notes = [164.81, 207.65, 246.94, 329.63]
        let noteDur = 0.13
        let dur = noteDur * Double(notes.count) + 0.35
        guard let (buffer, _) = pcm(dur),
              let data = buffer.floatChannelData?[0] else { return nil }
        let n = Int(buffer.frameLength)
        var phase = 0.0
        var drumPhase = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let idx = min(notes.count - 1, Int(t / noteDur))
            let lt = t - Double(idx) * noteDur
            phase += 2.0 * .pi * notes[idx] / sampleRate
            // Brassy voice: fundamental + octave shimmer, swelling per note.
            let swell = min(1.0, lt / 0.02) * exp(-lt * 6.0)
            var sample = (sin(phase) + sin(phase * 2) * 0.35) * swell * 0.7
            // Final note blooms instead of dying.
            if idx == notes.count - 1 {
                sample = (sin(phase) + sin(phase * 2) * 0.4) * min(1.0, lt / 0.03) * 0.8
            }
            // War-drum heartbeat under the first and last notes.
            if idx == 0 || idx == notes.count - 1 {
                let dt = idx == 0 ? t : lt
                drumPhase += 2.0 * .pi * 65.0 / sampleRate
                sample += sin(drumPhase) * exp(-dt * 14.0) * 0.8
            }
            data[i] = Float(grit(sample * 0.5, 1.5) * 0.85)
        }
        return buffer
    }
}

// MARK: - Haptics

/// Destruction-only haptics: towers, HQs, and the hero. Nothing else
/// buzzes — no UI, reload, pickup, or kill ticks.
enum Haptics {
    /// Tower / HQ destroyed: heavy slam + success (enemy fell) or error (we fell).
    static func structureDestroyed(playerOwned: Bool) {
        guard GameSettings.hapticsEnabled else { return }
        impact(.heavy)
        dispatch {
            let note = UINotificationFeedbackGenerator()
            note.notificationOccurred(playerOwned ? .error : .success)
        }
    }

    static func heroDeath() {
        guard GameSettings.hapticsEnabled else { return }
        impact(.heavy)
        dispatch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    /// Shop: purchase succeeded — light tap + success notification.
    static func purchaseSuccess() {
        guard GameSettings.hapticsEnabled else { return }
        impact(.medium)
        dispatch {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    /// Shop: purchase failed / unverified — single error notification.
    static func purchaseFailed() {
        guard GameSettings.hapticsEnabled else { return }
        dispatch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    /// Shop: light selection tick for taps and deal popups.
    static func shopTap() {
        guard GameSettings.hapticsEnabled else { return }
        impact(.light)
    }

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        dispatch {
            let gen = UIImpactFeedbackGenerator(style: style)
            gen.impactOccurred()
        }
    }

    private static func dispatch(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
