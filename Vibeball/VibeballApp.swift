import SwiftUI
import SpriteKit
import StoreKit

private struct LoadingBall: UIViewRepresentable {
    func makeUIView(context: Context) -> BallView { BallView() }
    func updateUIView(_ view: BallView, context: Context) {}

    final class BallView: UIView {
        private let ball = CALayer()
        private let physics = GameConfiguration.defaults
        private let start = CGPoint(x: CGFloat.random(in: 0...1), y: CGFloat.random(in: 0...1))
        private let angle = CGFloat.random(in: 0..<(2 * .pi))
        private var animatedSize = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            let radius = physics.ballRadius
            ball.bounds = CGRect(x: 0, y: 0, width: 2 * radius, height: 2 * radius)
            ball.cornerRadius = radius
            ball.backgroundColor = GameConfiguration.palette[0].cgColor
            ball.shadowColor = ball.backgroundColor
            ball.shadowOffset = .zero
            ball.shadowRadius = 5
            ball.shadowOpacity = 0.9
            ball.shadowPath = CGPath(ellipseIn: ball.bounds, transform: nil)
            let highlight = CALayer()
            highlight.frame = CGRect(x: 0.38 * radius, y: 0.38 * radius, width: 0.6 * radius, height: 0.6 * radius)
            highlight.cornerRadius = 0.3 * radius
            highlight.backgroundColor = UIColor.white.withAlphaComponent(0.65).cgColor
            ball.addSublayer(highlight)
            layer.addSublayer(ball)
        }

        required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

        override func layoutSubviews() {
            super.layoutSubviews()
            let r = physics.ballRadius
            guard bounds.size != animatedSize, bounds.width > 2 * r, bounds.height > 2 * r else { return }
            animatedSize = bounds.size
            let speed = physics.zeroGravityLaunchSpeed
            ball.position = CGPoint(x: r + start.x * (bounds.width - 2 * r),
                                    y: r + start.y * (bounds.height - 2 * r))
            // Independent linear tracks let the compositor bounce both axes without app-frame callbacks.
            animate("position.x", length: bounds.width, fraction: start.x, velocity: speed * cos(angle))
            animate("position.y", length: bounds.height, fraction: start.y, velocity: speed * sin(angle))
        }

        private func animate(_ key: String, length: CGFloat, fraction: CGFloat, velocity: CGFloat) {
            let r = physics.ballRadius
            guard abs(velocity) > 0.0001 else { return }
            let track = CABasicAnimation(keyPath: key)
            track.fromValue = velocity > 0 ? r : length - r
            track.toValue = velocity > 0 ? length - r : r
            track.duration = Double((length - 2 * r) / abs(velocity))
            track.timeOffset = track.duration * Double(velocity > 0 ? fraction : 1 - fraction)
            track.timingFunction = CAMediaTimingFunction(name: .linear)
            track.autoreverses = true
            track.repeatCount = .infinity
            ball.add(track, forKey: key)
        }
    }
}

private struct ArenaPreview: Shape {
    let arena: GameModel.Arena
    var showsSpinner = true

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let box = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        var path = Path()
        switch arena {
        case .laser:
            path.addEllipse(in: box)
            path.addEllipse(in: box.insetBy(dx: side * 0.39, dy: side * 0.39))
            path.move(to: CGPoint(x: box.midX + side * 0.08, y: box.midY - side * 0.08))
            path.addLine(to: CGPoint(x: box.midX + side * 0.35, y: box.midY - side * 0.35))
        case .hexagon: return Path(C.hexagonPath(in: box))
        case .circle, .square, .octagon, .vortex:
            path.addLines(arena.noteVertices(in: box))
            path.closeSubpath()
            if arena == .vortex {
                let y = side / 2 * C.spinnerFloorRatio
                let x = sqrt(side * side / 4 - y * y)
                path.move(to: CGPoint(x: box.midX - x, y: box.midY + y))
                path.addQuadCurve(to: CGPoint(x: box.midX + x, y: box.midY + y),
                                  control: CGPoint(x: box.midX, y: box.midY + y + side * C.spinnerFloorDepth))
            }
            guard showsSpinner else {
                if arena == .square {
                    path.move(to: CGPoint(x: box.midX, y: box.minY))
                    path.addLine(to: CGPoint(x: box.midX, y: box.maxY))
                }
                return path
            }
            let r = side * 0.115
            for sign: CGFloat in [-1, 1] {
                path.move(to: CGPoint(x: box.midX - sign * r, y: box.midY - 1.8 * r))
                path.addCurve(to: CGPoint(x: box.midX, y: box.midY),
                              control1: CGPoint(x: box.midX + sign * r, y: box.midY - 2.4 * r),
                              control2: CGPoint(x: box.midX + sign * 1.6 * r, y: box.midY - 0.5 * r))
                path.addCurve(to: CGPoint(x: box.midX + sign * r, y: box.midY + 1.8 * r),
                              control1: CGPoint(x: box.midX - sign * 1.6 * r, y: box.midY + 0.5 * r),
                              control2: CGPoint(x: box.midX - sign * r, y: box.midY + 2.4 * r))
            }
        case .round:
            path.addEllipse(in: box)
            path.move(to: CGPoint(x: box.minX, y: box.midY))
            path.addLine(to: CGPoint(x: box.midX, y: box.maxY - side * 0.13))
            path.addLine(to: CGPoint(x: box.maxX, y: box.midY))
            path.addEllipse(in: CGRect(x: box.midX - side * 0.065, y: box.maxY - side * 0.13,
                                       width: side * 0.13, height: side * 0.13))
        case .piston:
            path.addRect(box)
            path.addRect(CGRect(x: box.minX, y: box.minY + side * 0.22, width: side, height: side * 0.08))
            path.move(to: CGPoint(x: box.midX, y: box.minY + side * 0.22))
            path.addLine(to: CGPoint(x: box.midX, y: box.minY))
        }
        return path
    }
}

@main struct VibeballApp: App {
    var body: some Scene { WindowGroup { ContentView().preferredColorScheme(.dark) } }
}

private extension Color {
    static let achievementGold = Color(red: 1, green: 0.77, blue: 0.16)
}

private struct AchievementToasts: View {
    let unlocked: Set<Achievement>
    @State private var pending: [Achievement] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            if let achievement = pending.first {
                HStack(spacing: 12) {
                    Image(systemName: "trophy.fill")
                        .font(.title2)
                        .foregroundStyle(Color.achievementGold)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Achievement unlocked").font(.caption).foregroundStyle(.secondary)
                        Text(achievement.details.title).font(.headline)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                .accessibilityElement(children: .combine)
                .id(achievement)
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                .task(id: achievement) {
                    UIAccessibility.post(notification: .announcement,
                                         argument: "Achievement unlocked. \(achievement.details.title)")
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    if pending.first == achievement { pending.removeFirst() }
                }
            }
        }
        .padding(.top, 8)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: pending.first)
        .onChange(of: unlocked) { old, new in
            pending += GameCatalog.current.achievements.filter { new.contains($0) && !old.contains($0) }
        }
    }
}

private struct AchievementsView: View {
    @ObservedObject var model: GameModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                HStack(spacing: 14) {
                    let complete = model.achievements.count == GameCatalog.current.achievements.count
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(model.achievements.count) of \(GameCatalog.current.achievements.count) unlocked")
                            .font(.headline)
                        ProgressView(value: Double(model.achievements.count), total: Double(GameCatalog.current.achievements.count))
                            .tint(complete ? Color.achievementGold : Color.pink)
                    }
                    Image(systemName: "trophy.fill")
                        .font(.largeTitle)
                        .foregroundStyle(LinearGradient(
                            colors: complete
                                ? [Color(red: 0.15, green: 0.36, blue: 0.91),
                                    Color(red: 0.48, green: 0.19, blue: 0.88)]
                                : [.gray.opacity(0.55)],
                            startPoint: .top, endPoint: .bottom
                        ))
                        .shadow(color: complete ? Color.indigo.opacity(0.65) : .clear, radius: 6)
                        .accessibilityLabel(complete ? "Master trophy unlocked" : "Master trophy locked")
                }
                .padding(.vertical, 6)
                ForEach(GameCatalog.current.achievements, id: \.self) { achievement in
                    let earned = model.achievements.contains(achievement)
                    let details = achievement.details
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(details.title).font(.headline)
                            Text(details.goal).font(.subheadline).foregroundStyle(.secondary)
                            if !earned, let wins = achievement.requiredSurvivalWins {
                                Text("\(model.completedSurvivalLevels) / \(wins) levels completed")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "trophy.fill")
                            .font(.title2)
                            .foregroundStyle(earned ? Color.achievementGold : Color.gray.opacity(0.55))
                            .accessibilityLabel(earned ? "Unlocked" : "Locked")
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle("Achievements")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct GameCardEntrance: ViewModifier {
    let reduceMotion: Bool
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(visible || reduceMotion ? 1 : 0.92)
            .opacity(visible ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) {
                    visible = true
                }
            }
    }
}

private struct GameStats: View {
    @ObservedObject var model: GameModel
    let accent: Color

    private var meter: (title: String, fraction: Double, tint: Color) {
        switch model.mode {
        case .shockwave:
            return ("Targets cleared", model.chainProgress, .orange)
        case .colorWars:
            return ("Your targets cleared", Double(model.warScore[.pink]) / Double(WarScore.targetCount), WarTeam.pink.tint)
        case .infection:
            return ("Infected", Double(model.infectedCount) / Double(model.infectionSettings.total), .green)
        case .arenaFill:
            return ("Arena capacity", Double(model.balls) / Double(model.configuration.maximumBalls), .pink)
        case .survival:
            return ("Time survived", min(model.elapsed / model.survivalTarget, 1), accent)
        case .notes:
            return ("Notes lit", Double(model.litNotes) / Double(model.noteCount), .cyan)
        case .lastBallStanding:
            return ("Balls remaining", Double(model.balls) / Double(SurvivorColor.allCases.count), model.survivorPick?.tint ?? accent)
        }
    }

    var body: some View {
        let bar = meter
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                switch model.mode {
                case .shockwave:
                    metric("Cleared", "\(model.chainTargetsCleared)/\(model.chainSettings.count)").foregroundStyle(.orange)
                    metric("Remaining", "\(model.chainTargetsLeft)")
                    metric("Time", GameModel.format(model.elapsed))
                case .colorWars:
                    metric("Cyan", "\(model.warScore[.cyan])/\(WarScore.targetCount)").foregroundStyle(WarTeam.cyan.tint)
                    metric("Time", GameModel.format(model.elapsed))
                    metric("Pink · You", "\(model.warScore[.pink])/\(WarScore.targetCount)").foregroundStyle(WarTeam.pink.tint)
                case .infection:
                    metric("Time", GameModel.format(model.elapsed))
                    metric("Infected", "\(model.infectedCount)")
                    metric("Left", "\(model.infectionSettings.total - model.infectedCount)")
                case .arenaFill:
                    metric("Time", GameModel.format(model.elapsed))
                    metric("Balls", "\(model.balls)")
                    if let result = model.result {
                        metric(model.arenaType == .laser ? "First pop" : "First crush", result.firstCrush.map(GameModel.format) ?? "—")
                    } else {
                        metric("Limit", "\(model.configuration.maximumBalls)")
                    }
                case .survival:
                    metric("Level", "\(model.survivalLevel)")
                    if model.phase == .finished {
                        metric("Time", GameModel.format(model.elapsed))
                    } else {
                        metric("Time left", GameModel.format(max(0, model.survivalTarget - model.elapsed)))
                    }
                    metric("Gravity", model.arenaConfiguration.gravityEnabled ? "On" : "Off")
                case .notes:
                    if model.phase == .finished { metric("Time", GameModel.format(model.elapsed)) }
                    metric("Lit", "\(model.litNotes)")
                    metric("Total", "\(model.noteCount)")
                case .lastBallStanding:
                    if model.phase == .finished { metric("Time", GameModel.format(model.elapsed)) }
                    metric("Your pick", model.survivorPick?.title ?? "—").foregroundStyle(bar.tint)
                    metric("Remaining", "\(model.balls) / \(SurvivorColor.allCases.count)")
                }
            }
            ProgressView(value: bar.fraction) {
                HStack {
                    Text(bar.title)
                    Spacer()
                    Text(bar.fraction, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                }
                .font(.caption.weight(.medium))
            }
            .tint(bar.tint)
        }
        .padding(14)
        .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 16))
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(.headline, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value))
    }
}

private struct RunTimer: View {
    @ObservedObject var clock: RunClock

    var body: some View {
        Text(GameModel.format(clock.elapsed))
            .font(.system(size: 46, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.identity)
    }
}

private struct SurvivalProgress: View {
    @ObservedObject var clock: RunClock
    let target: TimeInterval

    var body: some View {
        ProgressView(value: min(clock.elapsed / target, 1))
    }
}

struct ContentView: View {
    @StateObject private var model: GameModel
    @State private var arena: ArenaScene
    @State private var attachScene = false
    @State private var hasLoadedArena = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @AppStorage("completedGamesForReview") private var completedGamesForReview = 0
    @AppStorage("hasRequestedReview") private var hasRequestedReview = false
    @State private var countedCurrentGame = false
    private enum SurvivalReview { case idle, awaitingContinue, awaitingArena }
    @State private var survivalReview: SurvivalReview = .idle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSettings = false
    @State private var showPhysics = false
    @State private var showAchievements = false
    @State private var showSetup = false
    @State private var setupDetent: PresentationDetent = .large
    @State private var draftMode: GameModel.Mode = .arenaFill
    @State private var draftInfectionArena: GameModel.Arena = .hexagon
    @State private var draftNoteArena: GameModel.Arena = .octagon
    @State private var draftArena: GameModel.Arena = .round
    @State private var draftLevel = 1
    private let selectionFont = Font.subheadline.weight(.semibold)
    private let selectionColor = Color(red: 0.75, green: 0.68, blue: 1)
    @State private var showColorPicker = true
    @State private var confettiExpanded = false
    init() {
        let m = GameModel()
        _model = StateObject(wrappedValue: m)
        _arena = State(initialValue: ArenaScene(model: m))
    }
    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 8) {
                HStack {
                    Button {
                        model.markAchievementsSeen()
                        showAchievements = true
                    } label: {
                        let hasNew = model.hasNewAchievements
                        Image(systemName: hasNew ? "trophy.fill" : "trophy")
                            .foregroundStyle(hasNew ? Color.yellow : Color.primary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Achievements")
                    .accessibilityValue("\(model.achievements.count) of \(GameCatalog.current.achievements.count) unlocked")
                    Spacer()
                    Text("V I B E B A L L").accessibilityLabel("VIBEBALL").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button { showSettings = true } label: { Image(systemName:"gearshape").frame(width:44,height:44) }.accessibilityLabel("Settings").disabled(!model.resourcesReady)
                }.padding(.horizontal, 12)
                setupButton
                    .overlay {
                        if model.phase == .running { modeAndArenaLabel }
                    }
                RunTimer(clock: model.clock)
                switch model.mode {
                case .shockwave:
                    Text("Clear all \(model.chainSettings.count) targets")
                        .font(.headline.monospacedDigit()).foregroundStyle(.orange)
                case .colorWars:
                    VStack {
                        Text("You're Pink")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(WarTeam.pink.tint)
                            .multilineTextAlignment(.center)
                        Text("Clear the pink targets on the left")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WarTeam.pink.tint)
                            .multilineTextAlignment(.center)
                    }
                case .infection:
                    if model.phase == .ready {
                        Text("Infect all \(model.infectionSettings.total) balls").font(.headline)
                    } else {
                        HStack(spacing: 16) {
                            Label("\(model.infectedCount) infected", systemImage: "circle.fill").foregroundStyle(.green)
                            Label("\(model.infectionSettings.total - model.infectedCount) healthy", systemImage: "circle.fill")
                                .foregroundStyle(.white)
                        }
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                case .notes:
                    Text(model.litNotes == model.noteCount ? "All notes lit!" : "\(model.litNotes) / \(model.noteCount) notes lit")
                        .font(.headline.monospacedDigit())
                case .survival:
                    survivalHeading
                case .arenaFill:
                    Text("Max: \(model.configuration.maximumBalls)")
                        .font(.headline.monospacedDigit()).foregroundStyle(.secondary)
                case .lastBallStanding:
                    if model.phase == .ready {
                        Button("Select Color") { showColorPicker = true }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .tint(selectionColor)
                            .frame(minHeight: 44)
                            .disabled(!model.resourcesReady)
                    } else if let pick = model.survivorPick {
                        HStack(spacing: 8) {
                            Circle().fill(pick.tint).frame(width: 16, height: 16)
                            Text("Your pick").font(.subheadline.weight(.semibold))
                            Text(pick.title)
                                .font(.system(.title3, design: .rounded, weight: .bold))
                                .foregroundStyle(pick.tint)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(pick.tint.opacity(0.14), in: Capsule())
                        .overlay { Capsule().strokeBorder(pick.tint.opacity(0.65), lineWidth: 1.5) }
                        .accessibilityElement(children: .combine)
                        .frame(minHeight: 44)
                    }
                }
                Group {
                    if attachScene {
                        arenaView
                    } else {
                        Color.clear.onAppear {
                            // Commit the loading screen before attaching SpriteKit.
                            DispatchQueue.main.async { attachScene = true }
                        }
                    }
                }
                customizePhysicsButton
                    .opacity(model.phase == .ready || model.phase == .running ? 1 : 0)
                if model.mode == .shockwave {
                    Text("\(model.chainTargetsCleared) / \(model.chainSettings.count) cleared")
                        .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                        .padding(.vertical, 6)
                } else if model.mode == .colorWars {
                    ColorWarsScoreboard(score: model.warScore)
                } else if model.mode == .survival {
                    gravityIndicator
                        .padding(.vertical, 8)
                } else if model.mode == .infection {
                    Text("\(model.infectedCount) / \(model.infectionSettings.total) infected")
                        .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                        .padding(.vertical, 6)
                } else {
                    Text("\(model.balls) \(model.balls == 1 ? "BALL" : "BALLS")").font(.system(size:32,weight:.black,design:.rounded)).monospacedDigit()
                }
                progress
                    .tint(progressTint)
                    .frame(maxWidth: 200)
                Text(gameHint).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .opacity(showingPlacementHint ? 0 : 1)
                    .accessibilityHidden(showingPlacementHint)
                Spacer(minLength:12)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(.white)
        }
        .background(Color(uiColor:C.background).ignoresSafeArea())
        .onChange(of: arenaActive) { _, active in arena.setActive(active) }
        .onChange(of: model.completedSurvivalLevels) { previous, completed in
            // Saved progress advances only on the first win, never on replays.
            if previous < model.survivalLevels.count && completed == model.survivalLevels.count { survivalReview = .awaitingContinue }
        }
        .onChange(of: model.phase) { _, phase in
            if phase == .ready {
                countedCurrentGame = false
            }
            if phase == .running { survivalReview = .idle }
            // Continuing to watch after elimination can produce a second result.
            guard showingGameResult, !countedCurrentGame, completedGamesForReview < 3 else { return }
            countedCurrentGame = true
            completedGamesForReview += 1
        }
        .task(id: shouldRequestReview) {
            guard shouldRequestReview else { return }
            if survivalReview == .awaitingArena {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            } else {
                await Task.yield()
            }
            guard !Task.isCancelled, shouldRequestReview else { return }
            if completedGamesForReview == 3 { hasRequestedReview = true }
            survivalReview = .idle
            requestReview()
        }
        .onChange(of: model.resourcesReady) { _, ready in
            if ready { hasLoadedArena = true }
        }
        .sheet(isPresented: $showSetup) { setupSheet }
        .sheet(isPresented: $showSettings) {
            SettingsView(model: model)
        }
        .sheet(isPresented: $showPhysics) {
            if model.mode == .shockwave {
                ChainSettingsView(model: model) { settings in
                    arena.reset()
                    model.chainSettings = settings
                    rebuildArena()
                    showPhysics = false
                }
            } else if model.mode == .colorWars {
                ColorWarsSettingsView(model: model) { settings in
                    arena.reset()
                    model.warSettings = settings
                    rebuildArena()
                    showPhysics = false
                }
            } else if model.mode == .infection {
                InfectionSettingsView(model: model) { settings in
                    model.applyInfectionSettings(settings)
                    rebuildArena()
                    showPhysics = false
                }
            } else {
                PhysicsView(model: model) { config, notes in
                    let changed = model.mode == .notes ? notes != model.noteSettings : config != model.configuration
                    if changed && (model.phase == .finished || model.showingSurvivorLoss) {
                        arena.reset()
                    }
                    if model.mode == .notes {
                        let rebuild = notes.changesLayout(from: model.noteSettings)
                        model.noteSettings = notes
                        if rebuild {
                            if model.hasRunInProgress { arena.reset() }
                            rebuildArena()
                        } else if model.arenaType == .laser {
                            arena.updatePhysics(model.arenaConfiguration)
                        } else {
                            arena.updateCrusherSpeed(notes.speedPercent)
                        }
                    } else if model.mode.supportsCustomization, config != model.configuration {
                        model.apply(config)
                        if model.hasRunInProgress {
                            arena.updatePhysics(model.configuration)
                        } else {
                            rebuildArena()
                        }
                    }
                    showPhysics = false
                }
            }
        }
        .sheet(isPresented: $showAchievements) {
            AchievementsView(model: model)
        }
        .accessibilityHidden(model.phase == .paused || model.phase == .finished || choosingSurvivor)
        .overlay {
            if model.phase == .paused || model.phase == .finished {
                gameMenu
            } else if choosingSurvivor {
                survivorPicker
            }
        }
        .allowsHitTesting(model.resourcesReady)
        .accessibilityHidden(!model.resourcesReady)
        .overlay {
            if !model.resourcesReady && !hasLoadedArena {
                ZStack {
                    Color(uiColor: C.background).ignoresSafeArea()
                    if !reduceMotion {
                        LoadingBall().ignoresSafeArea()
                    }
                    VStack(spacing: 20) {
                        Text("V I B E B A L L").accessibilityLabel("VIBEBALL").font(.headline).foregroundStyle(.white)
                        ProgressView("Preparing arena…").tint(.white)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .overlay(alignment: .top) {
            AchievementToasts(unlocked: model.achievements)
        }
    }
    private var arenaView: some View {
        GeometryReader { geometry in
            // Fit the view itself so SpriteKit has no leftover area to letterbox.
            let scale = min(geometry.size.width / C.sceneSize.width,
                            geometry.size.height / C.sceneSize.height)
            SpriteView(scene: arena, preferredFramesPerSecond: 120, options: [.ignoresSiblingOrder])
                .id(ObjectIdentifier(arena))
                .accessibilityLabel(model.arenaType.rawValue + " arena")
                .frame(width: C.sceneSize.width * scale, height: C.sceneSize.height * scale)
                #if DEBUG_WATERMARK
                .overlay {
                    // Keep clear of the piston rod, pendulum tip and spinner hub.
                    let radius = model.arenaConfiguration.arenaRadius * scale
                    let offset: CGSize = switch model.arenaType {
                    case .square where model.mode == .colorWars: CGSize(width: -0.55 * radius, height: -0.32 * radius)
                    case .piston: CGSize(width: -0.39 * radius, height: 0)
                    case .round: CGSize(width: 0, height: -0.2 * radius)
                    default: CGSize(width: 0, height: -0.32 * radius)
                    }
                    Text("VibeBall app")
                        .font(.system(size: 16 * scale, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.38))
                        .shadow(color: .black.opacity(0.7), radius: 2)
                        .offset(offset)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                #endif
                .overlay {
                    if showingPlacementHint {
                        Text(placementHint)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                            .frame(maxWidth: 260)
                            .offset(y: -C.sceneSize.height * scale * 0.12)
                            .allowsHitTesting(false)
                            .onAppear { UserDefaults.standard.set(true, forKey: "hasSeenPlacementHint") }
                    } else if model.phase == .running {
                        let diameter = 2 * model.arenaConfiguration.arenaRadius * scale
                        let bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
                        let shape: AnyShape = switch model.arenaType {
                        case .round, .circle, .vortex, .laser: AnyShape(Circle())
                        case .square: AnyShape(Rectangle())
                        case .hexagon: AnyShape(Path(C.hexagonPath(in: bounds)))
                        case .octagon: AnyShape(Path { path in
                            path.addLines(model.arenaType.noteVertices(in: bounds))
                            path.closeSubpath()
                        })
                        case .piston: AnyShape(Path(model.arenaConfiguration.pistonOutline(in: bounds, yDown: true)))
                        }
                        Button(action: arena.pauseRun) {
                            Color.clear
                                .frame(width: diameter, height: diameter)
                                .contentShape(shape)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Pause game")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: 600, maxHeight: .infinity)
        .background(Color(uiColor: C.background))
    }
    private var placementHint: String {
        if model.mode == .shockwave { return "Tap an open spot or drag to aim the orange ball" }
        return model.mode == .infection ? "Tap an open spot or drag to aim the green ball" : "Tap to place a ball, or drag to aim"
    }
    private var showingPlacementHint: Bool {
        model.resourcesReady && model.showPlacementHint && model.phase == .ready && model.mode != .lastBallStanding && model.mode != .colorWars
    }
    private var gameHint: String {
        switch model.phase {
        case .ready:
            if model.mode == .colorWars { return "Tap on the right or drag to aim your pink ball" }
            return model.mode == .lastBallStanding ? "Pick the last ball standing" : placementHint
        case .running: return "Tap the arena to pause"
        case .paused: return "Game paused"
        case .finished: return model.mode == .arenaFill ? "Arena full" : "Round complete"
        }
    }
    private var progressTint: Color {
        switch model.mode {
        case .shockwave: .orange
        case .infection: .green
        case .lastBallStanding: model.survivorPick?.tint ?? .pink
        default: .pink
        }
    }

    @ViewBuilder private var progress: some View {
        switch model.mode {
        case .shockwave: ProgressView(value: model.chainProgress)
        case .colorWars: EmptyView()
        case .infection: ProgressView(value: Double(model.infectedCount) / Double(model.infectionSettings.total))
        case .notes: ProgressView(value: Double(model.litNotes) / Double(model.noteCount))
        case .survival: SurvivalProgress(clock: model.clock, target: model.survivalTarget)
        case .arenaFill: ProgressView(value: Double(model.balls) / Double(model.configuration.maximumBalls))
        case .lastBallStanding: ProgressView(value: Double(model.balls) / Double(SurvivorColor.allCases.count))
        }
    }
    private var showingGameResult: Bool {
        model.phase == .finished || (model.phase == .paused && model.showingSurvivorLoss)
    }
    private var shouldRequestReview: Bool {
        guard arenaActive else { return false }
        switch survivalReview {
        case .awaitingContinue: return false
        case .awaitingArena: return model.phase == .ready && model.resourcesReady
        case .idle:
            guard showingGameResult, completedGamesForReview == 3, !hasRequestedReview else { return false }
            // Progress and the third game can update in the same render pass.
            return !(model.mode == .survival && model.survivalLevel == model.survivalLevels.count && model.elapsed >= model.survivalTarget)
        }
    }
    private var arenaActive: Bool {
        scenePhase == .active && !showAchievements && !showSettings && !showPhysics && !showSetup
    }
    private func applySetup(mode: GameModel.Mode, arenaType: GameModel.Arena, level: Int) {
        guard model.phase == .ready, GameCatalog.current.modes.contains(mode) else { return }
        let changingMode = mode != model.mode
        if changingMode { showColorPicker = true }
        let previousConfiguration = model.arenaConfiguration
        let previousObstacles = model.arenaObstacles
        let previousArena = model.arenaType
        if mode == .infection { model.infectionArena = draftInfectionArena }
        if mode == .notes { model.noteArena = draftNoteArena }
        model.mode = mode
        model.selectArena(arenaType)
        model.selectSurvivalLevel(level)
        UserDefaults.standard.set(mode.rawValue, forKey: "gameMode")
        UserDefaults.standard.set(model.manualArena.rawValue, forKey: "arenaType")
        if changingMode || previousArena != model.arenaType || model.arenaConfiguration != previousConfiguration || model.arenaObstacles != previousObstacles {
            rebuildArena()
        }
    }
    private func rebuildArena() {
        model.resourcesReady = false
        arena = ArenaScene(model: model)
        arena.setActive(arenaActive)
    }
    private var choosingSurvivor: Bool {
        showColorPicker && model.resourcesReady && model.phase == .ready && model.mode == .lastBallStanding
    }
    private struct SelectionPillStyle: ButtonStyle {
        var compact = false

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font((compact ? Font.footnote : .subheadline).weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, compact ? 12 : 16)
                .padding(.vertical, 6)
                .frame(minHeight: compact ? 32 : 44)
                .background(.white.opacity(0.08), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }

    @ViewBuilder private var customizePhysicsButton: some View {
        if model.mode.supportsCustomization {
            Button { showPhysics = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text("Customize")
                }
            }
            .buttonStyle(SelectionPillStyle(compact: true))
            .disabled(!model.resourcesReady)
        }
    }

    private func openSetup() {
        draftInfectionArena = model.infectionArena
        draftNoteArena = model.noteArena
        draftMode = model.mode
        draftArena = model.manualArena
        draftLevel = model.survivalLevel
        setupDetent = .large
        showSetup = true
    }

    private var modeAndArenaLabel: some View {
        Text("\(model.mode.rawValue) · \(model.arenaType.rawValue)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    private var setupButton: some View {
        Button(action: openSetup) {
            HStack(spacing: 10) {
                ArenaPreview(arena: model.arenaType, showsSpinner: model.mode != .infection && model.mode != .colorWars && model.mode != .shockwave).stroke(lineWidth: 1.3).frame(width: 22, height: 22)
                Text(model.mode.rawValue)
                Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 18)
                Text(model.arenaType.rawValue)
                Image(systemName: "chevron.down").font(.caption.bold())
            }
        }
        .buttonStyle(SelectionPillStyle())
        .padding(.horizontal, 12)
        .accessibilityLabel("Game setup")
        .accessibilityValue("\(model.mode.rawValue), \(model.arenaType.rawValue)")
        .disabled(model.phase != .ready || !model.resourcesReady)
        .opacity(model.phase == .ready ? 1 : 0)
    }

    private var survivalHeading: some View {
        VStack(spacing: 3) {
            Text("Survive \(model.survivalTarget.formatted()) seconds")
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(selectionColor)
            Text("LEVEL \(model.survivalLevel)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var gravityIndicator: some View {
        HStack(spacing: 6) {
            Text("Gravity:")
            Text(model.arenaConfiguration.gravityEnabled ? "On" : "Off")
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(model.arenaConfiguration.gravityEnabled ? Color.cyan : Color.orange, in: Capsule())
        }
        .font(.system(.subheadline, design: .rounded, weight: .bold))
        .accessibilityElement(children: .combine)
    }

    private var survivalLevelGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SurvivalLevel.playtestEnabled ? "PLAYTEST LEVEL" : "LEVEL").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                ForEach(1...model.survivalLevels.count, id: \.self) { level in
                    let selected = draftLevel == level
                    let unlocked = model.canSelectSurvivalLevel(level)
                    Button { draftLevel = level } label: {
                        Text("\(level)")
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(.white.opacity(selected ? 0.08 : 0.02), in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(selected ? selectionColor : .white.opacity(0.15), lineWidth: 2)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(unlocked ? Color.primary : Color.gray)
                    .disabled(!unlocked)
                    .accessibilityLabel(unlocked ? "Level \(level)" : "Level \(level), locked")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private func arenaPicker(options: [GameModel.Arena], selection: Binding<GameModel.Arena>) -> some View {
        Text("ARENA").font(.caption).foregroundStyle(.secondary).padding(.top, 8)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: min(3, options.count))
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(options, id: \.self) { option in
                let selected = selection.wrappedValue == option
                Button { selection.wrappedValue = option } label: {
                    VStack(spacing: 12) {
                        ArenaPreview(arena: option, showsSpinner: draftMode != .infection).stroke(lineWidth: 1.5)
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 64, maxHeight: 64)
                        Text(option.rawValue).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(selected ? 0.08 : 0.02))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(selected ? selectionColor : .white.opacity(0.15), lineWidth: 2)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func modeDescription(_ title: String, icon: String, color: Color, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.headline).foregroundStyle(color)
            Text(detail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    private var setupSheet: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Game setup").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") {
                    applySetup(mode: draftMode, arenaType: draftArena, level: draftLevel)
                    showSetup = false
                }
                .font(.headline)
                .frame(minHeight: 44)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("MODE").font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                        ForEach(GameCatalog.current.modes, id: \.self) { mode in
                            let selected = draftMode == mode
                            Button { draftMode = mode } label: {
                                HStack(spacing: 8) {
                                    Group {
                                        switch mode {
                                        case .shockwave: Image(systemName: "sparkles")
                                        case .colorWars: Image(systemName: "square.split.2x1.fill")
                                        case .infection: Image(systemName: "circle.hexagongrid.fill")
                                        case .notes: Image(systemName: "music.note")
                                        case .survival: Image(systemName: "timer")
                                        case .arenaFill: Image(systemName: "square.stack.3d.up")
                                        case .lastBallStanding: Image(systemName: "trophy")
                                        }
                                    }.frame(width: 24).accessibilityHidden(true)
                                    Text(mode.rawValue)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .frame(minHeight: 46)
                                .background(.white.opacity(selected ? 0.08 : 0.02), in: RoundedRectangle(cornerRadius: 12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(selected ? selectionColor : .white.opacity(0.15), lineWidth: 2)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    if draftMode == .shockwave {
                        modeDescription("Shockwave", icon: "sparkles", color: .orange,
                                        detail: "Launch the orange ball to trigger a chain of shockwaves and clear the arena.")
                    } else if draftMode == .colorWars {
                        modeDescription("You’re Pink on the right", icon: "circle.fill", color: WarTeam.pink.tint,
                                        detail: "Break through the wall and clear all \(WarScore.targetCount) pink targets on the left before Cyan clears the right side.")
                    } else if draftMode == .infection {
                        arenaPicker(options: GameModel.Arena.infectionArenas, selection: $draftInfectionArena)
                        modeDescription("Infect all \(model.infectionSettings.total) balls", icon: "circle.hexagongrid.fill", color: .green,
                                        detail: "Launch the green ball and keep the infection spreading until no white balls remain.")
                    } else if draftMode == .survival {
                        let level = model.survivalLevels[draftLevel - 1]
                        HStack(spacing: 14) {
                            ArenaPreview(arena: level.arenaType).stroke(lineWidth: 1.5)
                                .frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Level \(draftLevel) · \(level.arenaType.rawValue)")
                                Text("Survive \(level.seconds.formatted()) seconds").foregroundStyle(selectionColor)
                            }
                        }
                        .padding(.vertical, 10)
                        survivalLevelGrid
                    } else {
                        let music = draftMode == .notes
                        let selection = music ? $draftNoteArena : $draftArena
                        let options = music ? GameModel.Arena.noteArenas : [.round, .piston, .vortex, .laser]
                        arenaPicker(options: options, selection: selection)
                        if music {
                            modeDescription("Play every note", icon: "music.note", color: selectionColor,
                                            detail: draftNoteArena == .laser
                                                ? "Each laser hit splits a ball in two, helping you hit more notes."
                                                : "Each crush splits a ball in two, helping you hit more notes.")
                        }
                    }
                }.font(selectionFont)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .tint(selectionColor)
        .preferredColorScheme(.dark)
        .presentationBackground(Color(uiColor: C.background))
        .presentationDetents([.height(480), .large], selection: $setupDetent)
        .presentationDragIndicator(.visible)
    }

    private var survivorPicker: some View {
        ZStack {
            Button {
                showColorPicker = false
            } label: {
                Color.black.opacity(0.68).ignoresSafeArea()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss color picker")
            VStack(spacing: 12) {
                Text("Pick the last ball standing")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Tap a color to start the round.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 0) {
                    ForEach(SurvivorColor.allCases) { color in
                        Button {
                            model.survivorPick = color
                            arena.startLastBallStanding()
                        } label: {
                            ZStack {
                                Circle().fill(color.tint).frame(width: 27, height: 27)
                                if model.survivorPick == color {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.title)
                        .accessibilityAddTraits(model.survivorPick == color ? .isSelected : [])
                    }
                }
            }
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26))
            .contentShape(RoundedRectangle(cornerRadius: 26))
            .onTapGesture {}
            .padding(16)
        }
    }
    private var survivalWon: Bool {
        model.elapsed >= model.survivalTarget
    }

    private var hasNextLevel: Bool {
        model.survivalLevel < model.survivalLevels.count
    }

    private func advanceSurvival() {
        if survivalReview == .awaitingContinue { survivalReview = .awaitingArena }
        let previousArena = model.arenaType
        let previousConfiguration = model.arenaConfiguration
        let previousObstacles = model.arenaObstacles
        let advance = survivalWon && hasNextLevel
        arena.reset()
        if advance { model.selectSurvivalLevel(model.survivalLevel + 1) }
        if model.arenaType != previousArena || model.arenaConfiguration != previousConfiguration || model.arenaObstacles != previousObstacles {
            rebuildArena()
        }
    }

    private var resultHeading: (title: String, icon: String, tint: Color) {
        switch model.mode {
        case .shockwave:
            return model.chainTargetsLeft == 0
                ? ("All targets cleared!", "sparkles", .orange)
                : ("\(model.chainTargetsLeft) \(model.chainTargetsLeft == 1 ? "target" : "targets") left", "flag.checkered", .orange)
        case .colorWars:
            return model.warScore.playerWon
                ? ("You won!", "trophy.fill", WarTeam.pink.tint)
                : ("Cyan wins", "flag.checkered", WarTeam.cyan.tint)
        case .infection:
            return model.infectedCount == model.infectionSettings.total
                ? ("All balls infected!", "circle.hexagongrid.fill", .green)
                : ("Infection died out", "hourglass", .pink)
        case .arenaFill:
            return model.result?.newRecord == true
                ? ("New longest run!", "trophy.fill", .yellow)
                : ("Arena full", "hourglass", .pink)
        case .survival:
            return survivalWon
                ? ("You beat Level \(model.survivalLevel)!", "trophy.fill", .yellow)
                : (model.arenaType == .laser ? "The laser popped your ball" : "Your ball was squished", "hourglass", .pink)
        case .notes:
            return ("All notes lit!", "music.note", .cyan)
        case .lastBallStanding:
            if model.showingSurvivorLoss { return ("You lost", "flag.checkered", .pink) }
            guard let winner = model.survivingColor else { return ("No balls survived", "flag.checkered", .secondary) }
            return winner == model.survivorPick
                ? ("You picked the winner!", "party.popper.fill", .yellow)
                : ("\(winner.title) wins", "flag.checkered", winner.tint)
        }
    }

    private var resultHeader: some View {
        let heading = resultHeading
        let celebrate = (model.mode == .shockwave && model.chainTargetsLeft == 0) || (model.mode == .colorWars && model.warScore.playerWon) || model.mode == .notes || (model.mode == .infection && model.infectedCount == model.infectionSettings.total) || (model.mode == .lastBallStanding &&
            model.survivingColor != nil && model.survivingColor == model.survivorPick)
        return VStack(spacing: 6) {
            ZStack {
                if celebrate {
                    ForEach(0..<18) { index in
                        let angle = Double(index) * 2 * .pi / 18
                        let radius = Double(35 + (index % 3) * 11)
                        RoundedRectangle(cornerRadius: 1)
                            .fill(SurvivorColor.allCases[index % SurvivorColor.allCases.count].tint)
                            .frame(width: 4, height: 8)
                            .rotationEffect(.radians(angle))
                            .offset(x: confettiExpanded ? cos(angle) * radius : 0,
                                    y: confettiExpanded ? sin(angle) * radius * 0.6 : 0)
                            .opacity(confettiExpanded ? 1 : 0)
                    }
                }
                Image(systemName: heading.icon)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(heading.tint)
                    .shadow(color: heading.tint.opacity(0.55), radius: 10)
            }
            .frame(height: celebrate ? 68 : 44)
            .accessibilityHidden(true)
            Text(heading.title)
                .font(.system(.title2, design: .rounded, weight: .black))
                .accessibilityAddTraits(.isHeader)
            modeAndArenaLabel
            if model.mode == .survival && survivalWon && !hasNextLevel {
                Text("All \(model.survivalLevels.count) levels complete")
                    .font(.headline).foregroundStyle(.yellow)
            } else if model.mode == .lastBallStanding, model.showingSurvivorLoss, let pick = model.survivorPick {
                Label(model.arenaType == .laser ? "\(pick.title) was popped" : "\(pick.title) was squished", systemImage: "circle.fill")
                    .foregroundStyle(pick.tint)
            }
        }
        .onAppear {
            if celebrate {
                withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.58)) {
                    confettiExpanded = true
                }
            }
        }
        .onDisappear { confettiExpanded = false }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selectionColor.gradient, in: Capsule())
                .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var gameActions: some View {
        if !showingGameResult {
            HStack(spacing: 10) {
                primaryButton("Resume", action: arena.resumeRun)
                Button("Restart", action: arena.reset)
                    .buttonStyle(SelectionPillStyle())
                    .fixedSize(horizontal: true, vertical: false)
            }
        } else if model.mode == .survival {
            let advance = survivalWon && hasNextLevel
            primaryButton(advance ? "Next Level" : (survivalWon ? "Play Again" : "Try Again"),
                          action: advanceSurvival)
        } else {
            HStack(spacing: 10) {
                primaryButton("Play Again", action: arena.reset)
                if model.showingSurvivorLoss {
                    Button("Continue Watching", action: arena.continueWatching)
                        .buttonStyle(SelectionPillStyle())
                }
            }
        }
    }

    private var gameMenu: some View {
        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()
                .onTapGesture { if !showingGameResult { arena.resumeRun() } }
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                gameCard
                ScrollView { gameCard }
                    .frame(maxWidth: 360)
            }
            .padding(16)
        }
    }

    private var gameCard: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let verticalPadding: CGFloat = 24
        return VStack(spacing: 14) {
            if showingGameResult {
                resultHeader
            } else {
                VStack(spacing: 6) {
                    let icon = Image(systemName: "pause.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(selectionColor)
                        .accessibilityHidden(true)
                    if reduceMotion {
                        icon
                    } else {
                        icon.phaseAnimator([false, true]) { image, bright in
                            image.shadow(color: selectionColor.opacity(bright ? 0.95 : 0.35), radius: bright ? 14 : 5)
                        } animation: { _ in .easeInOut(duration: 1.5) }
                    }
                    Text("PAUSED")
                        .font(.system(.title2, design: .rounded, weight: .black))
                        .tracking(3)
                        .accessibilityAddTraits(.isHeader)
                    modeAndArenaLabel
                }
            }
            if !showingGameResult || model.mode != .infection || !model.infectionSettings.isCustom {
                GameStats(model: model, accent: selectionColor)
            }
            gameActions
            if model.mode.supportsCustomization {
                Divider()
                customizePhysicsButton
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22).padding(.top, verticalPadding)
        .padding(.bottom, model.mode == .survival && (!showingGameResult || survivalWon) ? verticalPadding : 10)
        .frame(maxWidth: 360)
        .background(.regularMaterial, in: shape)
        .contentShape(shape)
        .overlay { shape.strokeBorder(selectionColor.opacity(0.48), lineWidth: 1) }
        .overlay(alignment: .topTrailing) {
            Button { showSettings = true } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings")
            .tint(selectionColor)
            .padding(10)
        }
        .shadow(color: .black.opacity(0.32), radius: 20, y: 10)
        .modifier(GameCardEntrance(reduceMotion: reduceMotion))
    }


}


struct SettingsView: View {
    @ObservedObject var model: GameModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Feedback") {
                    Toggle("Sound", isOn: $model.sound)
                    Toggle("Haptics", isOn: $model.haptics)
                }
                Section("About") {
                    Link(destination: URL(string: "https://matt-martindale.github.io/VibeBall/privacy/")!) {
                        LabeledContent("Privacy Policy") { Image(systemName: "arrow.up.right") }
                    }
                    Link(destination: URL(string: "https://matt-martindale.github.io/VibeBall/support/")!) {
                        LabeledContent("Contact Support") { Image(systemName: "arrow.up.right") }
                    }
                    Text("Sound effects from ZapSplat (www.zapsplat.com)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                       let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                        LabeledContent("Version", value: "\(version) (\(build))")
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct ChainSettingsView: View {
    @ObservedObject var model: GameModel
    @State private var draft: ChainSettings
    @State private var confirmRestart = false
    @Environment(\.dismiss) private var dismiss
    let onApply: (ChainSettings) -> Void

    init(model: GameModel, onApply: @escaping (ChainSettings) -> Void) {
        self.model = model
        self.onApply = onApply
        _draft = State(initialValue: model.chainSettings)
    }

    private func integerSlider(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>,
                               step: Double, unit: String = "") -> some View {
        let binding = Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) })
        return control(title, binding, Double(range.lowerBound)...Double(range.upperBound), step: step, unit: unit)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Shockwave") {
                    integerSlider("Targets", $draft.count, ChainSettings.countRange, step: 5)
                    integerSlider("Ball speed", $draft.speed, ChainSettings.speedRange, step: 5, unit: "pt/s")
                }
                Section {
                    integerSlider("Radius", $draft.radius, ChainSettings.radiusRange, step: 1, unit: "pt")
                    control("Duration", $draft.duration, ChainSettings.durationRange, step: ChainSettings.durationStep, unit: "s")
                } header: {
                    Text("Shockwaves")
                } footer: {
                    Text("Hit a white ball within five seconds to start a chain and clear every target.")
                }
                Button("Restore defaults") { draft = ChainSettings() }
            }
            .navigationTitle("Customize")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if draft == model.chainSettings { dismiss() }
                        else if model.hasRunInProgress { confirmRestart = true }
                        else { onApply(draft) }
                    }
                }
            }
            .alert("Restart Shockwave?", isPresented: $confirmRestart) {
                Button("Restart", role: .destructive) { onApply(draft) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Changing these settings resets the arena and restores all targets.")
            }
        }
    }
}

private struct InfectionSettingsView: View {
    @ObservedObject var model: GameModel
    @State private var draft: InfectionSettings
    @State private var confirmRestart = false
    @Environment(\.dismiss) private var dismiss
    let onApply: (InfectionSettings) -> Void

    init(model: GameModel, onApply: @escaping (InfectionSettings) -> Void) {
        self.model = model
        self.onApply = onApply
        _draft = State(initialValue: model.infectionSettings)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Uninfected balls: \(draft.uninfected)", value: $draft.uninfected, in: InfectionSettings.countRange)
                    Slider(value: Binding(get: { Double(draft.uninfected) },
                                          set: { draft.uninfected = Int($0.rounded()) }),
                           in: Double(InfectionSettings.countRange.lowerBound)...Double(InfectionSettings.countRange.upperBound), step: 1)
                        .accessibilityLabel("Uninfected balls")
                } header: {
                    Text("Infection")
                }
                Section {
                    Stepper(value: $draft.safehouses, in: InfectionSettings.safehouseRange) {
                        Label("Safehouses: \(draft.safehouses)", systemImage: "shield.fill")
                    }
                } footer: {
                    Text("Teal walls shield healthy balls. Launch outside the safehouses and aim through the openings. Any ball can enter or leave.")
                }
                Section {
                    control("Ball size", $draft.radius, InfectionSettings.radiusRange, step: 1, unit: "pt")
                    control("Ball speed", $draft.speed, InfectionSettings.speedRange, step: 5, unit: "pt/s")
                    control("Contagious time", $draft.duration, InfectionSettings.durationRange, step: 0.1, unit: "s")
                } footer: {
                    Text("Each ball spreads infection for this long before turning dark green. The timer starts separately for each ball.")
                }
                Section {
                    Button("Restore Infection defaults") { draft = InfectionSettings() }
                }
            }
            .navigationTitle("Customize")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if draft == model.infectionSettings { dismiss() }
                        else if model.hasRunInProgress { confirmRestart = true }
                        else { onApply(draft) }
                    }
                }
            }
            .alert("Restart Infection?", isPresented: $confirmRestart) {
                Button("Restart", role: .destructive) { onApply(draft) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Changing these settings clears the current round and resets the timer.")
            }
        }
    }
}

private struct PhysicsView: View {
    @ObservedObject var model: GameModel
    @State private var draft: GameConfiguration
    @State private var notes: NoteSettings
    @State private var confirmRestart = false
    @Environment(\.dismiss) private var dismiss
    let onApply: (GameConfiguration, NoteSettings) -> Void

    init(model: GameModel, onApply: @escaping (GameConfiguration, NoteSettings) -> Void) {
        self.model = model
        self.onApply = onApply
        _draft = State(initialValue: model.configuration)
        _notes = State(initialValue: model.noteSettings)
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.mode == .notes {
                    Section("Soundwave") {
                        control("Note pads", Binding(get: { Double(notes.count) },
                            set: { notes.count = Int($0.rounded()) }), 1...Double(GameModel.noteRange.upperBound), step: 1, unit: "")
                    }
                    if model.arenaType == .laser {
                        Section("Laser") { laserControls($notes.laser) }
                    } else {
                        Section("Vortex obstacle") {
                            control("Size", $notes.sizePercent, NoteSettings.sizeRange, step: 5, unit: "%")
                            control("Rotation speed", $notes.speedPercent, NoteSettings.speedRange, step: 5, unit: "%")
                        }
                    }
                    Section {
                        Button("Restore Soundwave defaults") { notes = NoteSettings() }
                    }
                } else if model.mode.supportsCustomization {
                    Section("Ball physics") {
                        control("Ball size", $draft.ballRadius, 3...10, step: 0.5, unit: "")
                        Toggle("Gravity", isOn: $draft.gravityEnabled)
                        if draft.gravityEnabled {
                            control("Gravity strength", Binding(get: { -draft.gravity }, set: { draft.gravity = -$0 }), 2...20, step: 0.2, unit: "")
                        } else {
                            control("Ball speed", $draft.zeroGravityLaunchSpeed, 30...300, step: 10, unit: "pt/s")
                            Text("All balls keep this speed as they bounce.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        control("Bounciness", $draft.restitution, 0.5...1, step: 0.01, unit: "")
                    }
                    Section(model.arenaType.rawValue) {
                        switch model.arenaType {
                        case .octagon, .circle, .square, .hexagon: EmptyView()
                        case .laser: laserControls($draft.laser)
                        case .vortex:
                            control("Size", $draft.spinnerSize, NoteSettings.sizeRange, step: 5, unit: "%")
                            control("Rotation speed", $draft.spinnerSpeed, NoteSettings.speedRange, step: 5, unit: "%")
                        case .round:
                            control("Swing duration", $draft.swingDuration, 0.8...4, step: 0.1, unit: "s")
                            control("Swing angle", degrees($draft.swingAngle), 25...50, step: 1, unit: "°")
                            control("Blade length", $draft.bladeLength, 100...165, step: 5, unit: "pt")
                            control("Blade half-angle", degrees($draft.bladeHalfAngle), 7...15, step: 0.5, unit: "°")
                            control("Hub radius", $draft.hubRadius, 18...30, step: 1, unit: "pt")
                            control("Arena radius", $draft.arenaRadius, 170...190, step: 2, unit: "pt")
                        case .piston:
                            control("Descent time", $draft.piston.descent, GameConfiguration.Piston.descentRange, step: 0.05, unit: "s")
                            control("Return time", $draft.piston.returnTime, GameConfiguration.Piston.returnTimeRange, step: 0.1, unit: "s")
                            control("Head width", $draft.piston.widthPercent, 20...65, step: 1, unit: "%")
                            control("Head thickness", $draft.piston.thickness, 12...36, step: 2, unit: "pt")
                            control("Arena side length", Binding(get: { draft.arenaRadius * 2 },
                                                                set: { draft.arenaRadius = $0 / 2 }), 340...380, step: 4, unit: "pt")
                        }
                    }
                    if model.arenaType == .piston {
                        Section {
                            control("Corner angle", $draft.corners.angle, 30...65, step: 1, unit: "°")
                                .disabled(draft.corners.reach == 0)
                            control("Corner reach", $draft.corners.reach, 0...60, step: 1, unit: "pt")
                        } header: {
                            Text("Corner bumpers")
                        } footer: {
                            Text("All four corners share the same angle and reach. Reach is measured along the top and bottom walls. Set it to zero to remove the corner bumpers.")
                        }
                    }
                    if model.mode == .arenaFill {
                        Section("Capacity") {
                            Stepper("Maximum balls: \(draft.maximumBalls)", value: $draft.maximumBalls, in: model.minimumCapacity...GameConfiguration.ballLimit, step: 25)
                        }
                    }
                    Section {
                        Button("Restore default physics", role: .destructive) { draft = model.safeConfiguration(.defaults) }
                    }
                }
            }
            .navigationTitle("Customize")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if model.mode == .notes && model.hasRunInProgress && notes.changesLayout(from: model.noteSettings) {
                            confirmRestart = true
                        } else {
                            onApply(draft, notes)
                        }
                    }
                }
            }
            .alert("Restart Soundwave?", isPresented: $confirmRestart) {
                Button("Restart", role: .destructive) { onApply(draft, notes) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Changing the pad count or obstacle size clears the balls, lit pads, and timer.")
            }
        }
    }

    @ViewBuilder private func laserControls(_ laser: Binding<LaserSettings>) -> some View {
        control("Rotation speed", laser.degreesPerSecond, 15...240, step: 5, unit: "°/s")
        control("Burst duration", laser.burst, 0.1...2, step: 0.05, unit: "s")
        control("Time between bursts", laser.interval, 0.5...5, step: 0.1, unit: "s")
        Text("The dotted line warns you before the beam fires. Only the solid beam pops balls.")
            .font(.footnote).foregroundStyle(.secondary)
    }

    private func degrees(_ value: Binding<CGFloat>) -> Binding<Double> {
        Binding(get: { Double(value.wrappedValue) * 180 / .pi }, set: { value.wrappedValue = CGFloat($0 * .pi / 180) })
    }

}

func control<T: BinaryFloatingPoint>(_ title: String, _ value: Binding<T>, _ range: ClosedRange<T>, step: T, unit: String) -> some View  {
    VStack(alignment: .leading, spacing: 6) {
        HStack {
            Text(title)
            Spacer()
            Text(Double(value.wrappedValue).formatted(.number.precision(.fractionLength(0...2))) + (unit.isEmpty ? "" : " " + unit)).monospacedDigit().foregroundStyle(.secondary)
        }
        Slider(value: Binding<Double>(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = T($0) }), in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
            .accessibilityLabel(title)
    }
}
