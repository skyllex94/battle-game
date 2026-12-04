import SpriteKit
import SwiftUI

/// MainMenu — live pixel-art battlefield backdrop (MainMenuBattleScene:
/// twilight sky, mountain + ruin panorama, treeline, moss lane, blue vs
/// red towers trading fire) with a pixel-command UI on top.
/// Landscape: war-room title left, DEPLOY + SETTINGS right.
struct MainMenuView: View {
    @State private var blink = false
    /// Campaign navigation path: menu → map → briefing → battle.
    /// Continue swaps the finished battle for the next briefing, so BACK
    /// from a briefing always lands on the map.
    @State private var path = NavigationPath()
    /// Daily-deal popup: delayed once-per-day overlay above the menu.
    @State private var showDealPopup = false

    // One shared scene so the battlefield doesn't restart on redraw.
    private static let battleScene: MainMenuBattleScene = {
        let s = MainMenuBattleScene(size: CGSize(width: 1334, height: 750))
        return s
    }()

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                // Living battlefield, edge-to-edge: this layer ignores the
                // safe area so there are no black bars at the notch / home
                // bar. (Sizing it inside a safe-area GeometryReader was
                // what letterboxed it.)
                SpriteView(scene: Self.battleScene, options: [.ignoresSiblingOrder])
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(edges: .all)
                // Readability grade: lift the left for text, keep the
                // right fight visible. Plus a bottom shade for the footer.
                LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.18)],
                               startPoint: .leading, endPoint: .trailing)
                    .ignoresSafeArea(edges: .all)
                    .allowsHitTesting(false)
                LinearGradient(colors: [.clear, .black.opacity(0.45)],
                               startPoint: .center, endPoint: .bottom)
                    .ignoresSafeArea(edges: .all)
                    .allowsHitTesting(false)

                // Content respects the safe area (text/buttons stay clear
                // of the notch); only the backdrop above goes full-bleed.
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        // Left: war-room title block
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Rectangle().fill(.cyan).frame(width: 8, height: 8)
                                Text("BATTLE OF EMRA // SECTOR 01")
                                    .font(.system(size: 11, weight: .black, design: .monospaced))
                                    .tracking(2)
                                    .foregroundStyle(.cyan)
                            }
                            Text("BATTLE")
                                .font(.system(size: 52, weight: .black, design: .monospaced))
                                .foregroundStyle(.white)
                                .shadow(color: .cyan.opacity(0.6), radius: 12)
                            Text("OF EMRA")
                                .font(.system(size: 52, weight: .black, design: .monospaced))
                                .foregroundStyle(.yellow)
                                .shadow(color: .red.opacity(0.6), radius: 12)
                                .offset(y: -12)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            // Pixel divider: line — diamond — line.
                            HStack(spacing: 6) {
                                Rectangle().fill(.cyan.opacity(0.6)).frame(width: 52, height: 2)
                                Rectangle().fill(.cyan).frame(width: 8, height: 8)
                                Rectangle().fill(.cyan.opacity(0.6)).frame(width: 52, height: 2)
                            }
                            Text("Hero-led lane battler — hold the line, push mid, break their HQ.")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.85))
                            Text(blink ? "▶ TAP CAMPAIGN TO TAKE BACK EMRA" : "  TAP CAMPAIGN TO TAKE BACK EMRA")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .tracking(1)
                                .foregroundStyle(.yellow)
                                .onAppear {
                                    withAnimation(.easeInOut(duration: 0.7).repeatForever()) {
                                        blink.toggle()
                                    }
                                }
                            Spacer()
                            Text("3 MISSIONS • 6 HEROES • BLUE VS RED")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(1)
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .padding(28)

                        Spacer()

                        // Right: command buttons
                        VStack(spacing: 14) {
                            Spacer()
                            Button {
                                SoundEngine.shared.uiTap()
                                // First CAMPAIGN entry auto-plays the prologue;
                                // afterwards it goes straight to the map.
                                if CampaignData.hasSeenIntro {
                                    path.append(Route.map)
                                } else {
                                    path.append(Route.intro)
                                }
                            } label: {
                                PixelCommandButton(title: "CAMPAIGN", systemIcon: "flag.fill",
                                                   style: .war)
                            }
                            Button {
                                SoundEngine.shared.uiTap()
                                path.append(Route.shop)
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    PixelCommandButton(title: "SHOP", systemIcon: "diamond.fill",
                                                       style: .ghost)
                                    // Persistent deal badge — mirrors the
                                    // daily-deal popup so the offer survives
                                    // dismissal and stays visible in-shop too.
                                    Text("DEAL")
                                        .font(.system(size: 8, weight: .black, design: .monospaced))
                                        .tracking(1)
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(.yellow)
                                        .offset(x: 6, y: -8)
                                }
                            }
                            Button {
                                SoundEngine.shared.uiTap()
                                path.append(Route.cutscene)
                            } label: {
                                PixelCommandButton(title: "CUTSCENE", systemIcon: "film.fill",
                                                   style: .ghost)
                            }
                            Button {
                                SoundEngine.shared.uiTap()
                                path.append(Route.endscene)
                            } label: {
                                PixelCommandButton(title: "END SCENE", systemIcon: "flag.checkered",
                                                   style: .ghost)
                            }
                            Button {
                                SoundEngine.shared.uiTap()
                                path.append(Route.settings)
                            } label: {
                                PixelCommandButton(title: "SETTINGS", systemIcon: "gearshape.fill",
                                                   style: .ghost)
                            }
                            Button {
                                SoundEngine.shared.uiTap()
                                path.append(Route.about)
                            } label: {
                                PixelCommandButton(title: "ABOUT", systemIcon: "info.circle.fill",
                                                   style: .ghost)
                            }
                            HStack(spacing: 6) {
                                Rectangle().fill(.white.opacity(0.25)).frame(width: 30, height: 2)
                                Text("v1.0 • BATTLE OF EMRA")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .tracking(1)
                                    .foregroundStyle(.white.opacity(0.45))
                                Rectangle().fill(.white.opacity(0.25)).frame(width: 30, height: 2)
                            }
                        }
                        .padding(28)
                        .frame(width: min(320, geo.size.width * 0.36))
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task {
                // Warm the audio engine + next screen's map art in the
                // background so the first DEPLOY tap pushes instantly.
                SoundEngine.shared.warmUp()
                await Task.detached(priority: .utility) {
                    _ = ImportedArt.uiImage(named: "MapBG")
                }.value
            }
            .onAppear {
                // Delayed once-daily deal popup: lets the menu settle
                // first (~1.2s) instead of slamming on launch frame.
                DailyDealStore.shared.refresh()
                Task {
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    if DailyDealStore.shared.shouldShowPopup {
                        Haptics.shopTap()
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                            showDealPopup = true
                        }
                    }
                }
            }
            .overlay {
                if showDealPopup {
                    DailyDealPopup(
                        onViewDeal: {
                            showDealPopup = false
                            path.append(Route.shop)
                        },
                        onLater: { showDealPopup = false }
                    )
                    .transition(.scale.combined(with: .opacity))
                    .zIndex(10)
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .map:
                    LevelMapView(path: $path)
                case .cutscene:
                    CutsceneView()
                case .intro:
                    // Guided prologue: SKIP / final line lands on the map,
                    // MENU bails out. Seen either way — no re-nag.
                    CutsceneView(
                        onFinish: { goToMap in
                            CampaignData.markIntroSeen()
                            if !path.isEmpty { path.removeLast() }
                            if goToMap { path.append(Route.map) }
                        }
                    )
                case .endscene:
                    EndCutsceneView()
                case .ending:
                    // Final-victory ending: SKIP / finish pops the spent
                    // battle back to the map.
                    EndCutsceneView(onFinish: {
                        var p = path
                        while p.count > 1 { p.removeLast() }
                        path = p
                    })
                case .settings:
                    SettingsView()
                case .about:
                    AboutView()
                case .shop:
                    ShopView()
                case .detail(let id):
                    LevelDetailView(level: CampaignData.levels.first(where: { $0.id == id })
                        ?? CampaignData.levels[0], path: $path)
                case .prep(let id):
                    BattlePrepView(level: CampaignData.levels.first(where: { $0.id == id })
                        ?? CampaignData.levels[0], path: $path)
                case .game(let lid, let hid):
                    GameView(level: lid == Balance.playgroundLevelId
                        ? CampaignData.playgroundDef
                        : CampaignData.levels.first(where: { $0.id == lid })
                            ?? CampaignData.levels[0],
                             hero: HeroRoster.heroes.first(where: { $0.id == hid })
                        ?? HeroRoster.selectedHero, path: $path)
                }
            }
        }
    }
}

/// Pixel command button: chamfered hard corners, chunky border, uppercase
/// monospaced label. War = red assault style, ghost = dark outline style.
private struct PixelCommandButton: View {
    enum Style { case war, ghost }
    let title: String
    let systemIcon: String
    let style: Style
    private let shape = PixelMenuPanelShape(cut: 8)

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemIcon)
                .font(.system(size: 15, weight: .black))
            Text(title)
                .font(.system(size: 16, weight: .black, design: .monospaced))
                .tracking(2)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(bg)
        .foregroundStyle(fg)
        .clipShape(shape)
        .overlay(shape.stroke(border, lineWidth: 3))
        .shadow(color: shadow, radius: 10)
    }

    private var bg: Color {
        switch style {
        case .war: return .red
        case .ghost: return .black.opacity(0.65)
        }
    }

    private var border: Color {
        switch style {
        case .war: return .white.opacity(0.7)
        case .ghost: return .cyan.opacity(0.6)
        }
    }

    private var fg: Color {
        switch style {
        case .war: return .white
        case .ghost: return .cyan
        }
    }

    private var shadow: Color {
        switch style {
        case .war: return .red.opacity(0.45)
        case .ghost: return .cyan.opacity(0.2)
        }
    }
}

/// Pixel panel: all four corners chamfered — the dialog/card shape.
private struct PixelMenuPanelShape: Shape {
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
    MainMenuView()
}
