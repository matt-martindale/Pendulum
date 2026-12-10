import SwiftUI
import SpriteKit

private enum ArenaPicker: Hashable {
    case mode
    case arena
    #if SURVIVAL_PLAYTEST
    case level
    #endif
}

private struct ArenaPickerAnchors: PreferenceKey {
    static let defaultValue: [ArenaPicker: Anchor<CGRect>] = [:]
    static func reduce(value: inout [ArenaPicker: Anchor<CGRect>], nextValue: () -> [ArenaPicker: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct PopupButtonStyle: ButtonStyle {
    let border: Color

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Color(uiColor: C.background), in: shape)
            .overlay {
                shape.strokeBorder(border, lineWidth: configuration.isPressed ? 3 : 1.5)
            }
            .contentShape(shape)
    }
}

@main struct PendulumApp: App {
    var body: some Scene { WindowGroup { ContentView().preferredColorScheme(.dark) } }
}

struct ContentView: View {
    @StateObject private var model: GameModel
    @State private var arena: ArenaScene
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSettings = false
    @State private var showHistory = false
    @State private var openPicker: ArenaPicker?
    @State private var modeBeforeLastBallStanding: GameModel.Mode = .survival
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
                    Button { showHistory = true } label: { Image(systemName: "trophy").frame(width:44,height:44) }.accessibilityLabel("Record history").disabled(model.hasRunInProgress)
                    Spacer()
                    Text("P E N D U L U M").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button { showSettings = true } label: { Image(systemName:"gearshape").frame(width:44,height:44) }.accessibilityLabel("Settings").disabled(model.hasRunInProgress || !model.resourcesReady)
                }.padding(.horizontal, 12)
                modePicker
                Text(GameModel.format(model.elapsed)).font(.system(size: 46, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.identity)
                switch model.mode {
                case .survival:
                    survivalHeading
                case .arenaFill:
                    Text("LONGEST RUN  \(GameModel.format(model.best))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                case .lastBallStanding:
                    Text(model.survivorPick.map { "Your pick: \($0.title)" } ?? "Pick a survivor")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(model.survivorPick?.tint ?? Color.secondary)
                }
                arenaPicker
                arenaView
                Text("\(model.balls) \(model.balls == 1 ? "BALL" : "BALLS")").font(.system(size:32,weight:.black,design:.rounded)).monospacedDigit()
                ProgressView(value: progress)
                    .tint(model.mode == .lastBallStanding ? model.survivorPick?.tint ?? .pink : .pink)
                    .frame(maxWidth: 200)
                Text(gameHint).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer(minLength:12)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(.white)
        }
        .overlayPreferenceValue(ArenaPickerAnchors.self) { anchors in
            if let openPicker, let anchor = anchors[openPicker], model.phase == .ready {
                GeometryReader { geometry in
                    let heading = geometry[anchor]
                    ZStack(alignment: .top) {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { self.openPicker = nil }
                            .accessibilityHidden(true)
                        pickerOptions(openPicker)
                            .padding(.top, heading.maxY + 6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(Color(uiColor:C.background).ignoresSafeArea())
        .onChange(of:scenePhase) { _, value in arena.setActive(value == .active && !showHistory && !showSettings) }
        .onChange(of:showSettings) { _, value in arena.setActive(!value && !showHistory && scenePhase == .active) }
        .onChange(of:showHistory) { _, value in arena.setActive(!value && !showSettings && scenePhase == .active) }
        .sheet(isPresented:$showSettings) {
            SettingsView(model: model) { config in
                if model.mode != .survival, config != model.configuration {
                    model.apply(config)
                    rebuildArena()
                }
                showSettings = false
            }
        }
        .sheet(isPresented:$showHistory) { NavigationStack { List { Section("Longest run") { Text(GameModel.format(model.best)).font(.largeTitle.monospacedDigit()) }; Section("Recent runs") { if model.history.isEmpty { Text("No completed runs yet.").foregroundStyle(.secondary) }; ForEach(model.history) { r in HStack { VStack(alignment:.leading) { Text(GameModel.format(r.duration)).monospacedDigit(); Text(r.date,style:.date).font(.caption).foregroundStyle(.secondary) }; Spacer(); if r.newRecord { Image(systemName:"trophy.fill").foregroundStyle(.yellow) } } } } }.navigationTitle("Records").toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { showHistory=false } } } } }
        .accessibilityHidden(model.phase == .paused || model.phase == .finished || choosingSurvivor)
        .overlay {
            if model.phase == .running {
                Button(action: arena.pauseRun) {
                    Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause game")
            } else if model.phase == .paused {
                if model.showingSurvivorLoss {
                    survivorLoss
                } else {
                    pauseMenu
                }
            } else if choosingSurvivor {
                survivorPicker
            } else if model.phase == .finished {
                if model.mode == .survival {
                    survivalResults
                } else if model.mode == .lastBallStanding {
                    survivorResults
                } else if let result = model.result {
                    results(result)
                }
            }
        }
    }
    private var arenaView: some View {
        GeometryReader { geometry in
            // Fit the view itself so SpriteKit has no leftover area to letterbox.
            let scale = min(geometry.size.width / C.sceneSize.width,
                            geometry.size.height / C.sceneSize.height)
            SpriteView(scene: arena, options: [.ignoresSiblingOrder, .allowsTransparency])
                .id(ObjectIdentifier(arena))
                .frame(width: C.sceneSize.width * scale, height: C.sceneSize.height * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(model.arenaType == .round ? "Circular physics arena" : "Square piston arena")
        }
        .frame(maxWidth: 600, maxHeight: .infinity)
        .background(Color(uiColor: C.background))
        .overlay {
            if !model.resourcesReady {
                ZStack {
                    Color(uiColor: C.background)
                    ProgressView("Preparing arena…").tint(.white)
                }
            }
        }
    }
    private var gameHint: String {
        guard model.resourcesReady else { return "Loading physics resources" }
        switch model.phase {
        case .ready: return model.mode == .lastBallStanding ? "Pick the last ball standing" : "Tap to place a ball, or pull back to aim"
        case .running: return "Tap anywhere to pause"
        case .paused: return "Game paused"
        case .finished: return model.mode == .arenaFill ? "Arena full" : "Round complete"
        }
    }
    private var progress: Double {
        switch model.mode {
        case .survival: return min(model.elapsed / model.survivalTarget, 1)
        case .arenaFill: return Double(model.balls) / Double(model.configuration.maximumBalls)
        case .lastBallStanding: return Double(model.balls) / Double(SurvivorColor.allCases.count)
        }
    }
    private var modeHeading: String {
        switch model.mode {
        case .survival: return "SURVIVAL"
        case .arenaFill: return "TIME TO FULL"
        case .lastBallStanding: return "LAST BALL STANDING"
        }
    }
    private func selectMode(_ mode: GameModel.Mode) {
        guard model.phase == .ready, mode != model.mode else { return }
        if mode == .lastBallStanding { modeBeforeLastBallStanding = model.mode }
        let previousConfiguration = model.arenaConfiguration
        let previousObstacles = model.arenaObstacles
        model.mode = mode
        if model.arenaConfiguration != previousConfiguration || model.arenaObstacles != previousObstacles {
            rebuildArena()
        }
    }
    private func rebuildArena() {
        model.resourcesReady = false
        arena = ArenaScene(model: model)
        arena.setActive(scenePhase == .active && !showHistory && !showSettings)
    }
    private var choosingSurvivor: Bool {
        model.resourcesReady && model.phase == .ready && model.mode == .lastBallStanding
    }
    private var modePicker: some View {
        Button {
            openPicker = .mode
        } label: {
            HStack(spacing: 5) {
                Text(modeHeading)
                    .tracking(3)
                Image(systemName: "chevron.up.chevron.down")
                    .accessibilityHidden(true)
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Game mode")
        .accessibilityValue(model.mode.rawValue)
        .disabled(model.phase != .ready || !model.resourcesReady)
        .anchorPreference(key: ArenaPickerAnchors.self, value: .bounds) { [.mode: $0] }
    }
    private var survivalHeading: some View {
        HStack(spacing: 6) {
            #if SURVIVAL_PLAYTEST
            Button {
                openPicker = .level
            } label: {
                HStack(spacing: 4) {
                    Text("LEVEL \(model.survivalLevel)")
                    Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Playtest level")
            .accessibilityValue("\(model.survivalLevel)")
            .disabled(model.phase != .ready || !model.resourcesReady)
            .anchorPreference(key: ArenaPickerAnchors.self, value: .bounds) { [.level: $0] }
            #else
            Text("LEVEL \(model.survivalLevel)")
            #endif
            Text("·")
            Text("TARGET \(GameModel.format(model.survivalTarget))")
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
    private var arenaPicker: some View {
        Button {
            openPicker = .arena
        } label: {
            HStack(spacing: 5) {
                Text(model.arenaType.rawValue)
                Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Arena")
        .accessibilityValue(model.arenaType.rawValue)
        .disabled(model.phase != .ready || !model.resourcesReady)
        .anchorPreference(key: ArenaPickerAnchors.self, value: .bounds) { [.arena: $0] }
    }
    private func pickerOptions(_ picker: ArenaPicker) -> some View {
        VStack(spacing: 0) {
            switch picker {
            case .mode:
                ForEach(GameModel.Mode.allCases, id: \.self) { mode in
                    pickerRow(mode.rawValue, selected: model.mode == mode) { selectMode(mode) }
                    if mode != .lastBallStanding { Divider() }
                }
            case .arena:
                ForEach(GameModel.Arena.allCases, id: \.self) { arena in
                    pickerRow(arena.rawValue, selected: model.arenaType == arena) {
                        guard arena != model.arenaType else { return }
                        model.selectArena(arena)
                        rebuildArena()
                    }
                    if arena == .round { Divider() }
                }
            #if SURVIVAL_PLAYTEST
            case .level:
                ForEach(1...model.survivalLevels.count, id: \.self) { level in
                    pickerRow("Level \(level)", selected: model.survivalLevel == level) {
                        if model.selectPlaytestLevel(level) { rebuildArena() }
                    }
                    if level < model.survivalLevels.count { Divider() }
                }
            #endif
            }
        }
        .frame(width: 216)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
    private func pickerRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            openPicker = nil
            action()
        } label: {
            HStack {
                Text(title)
                Spacer()
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private var survivorPicker: some View {
        ZStack {
            Button {
                selectMode(modeBeforeLastBallStanding)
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
    private var survivalResults: some View {
        let won = model.elapsed >= model.survivalTarget
        let hasNextLevel = model.survivalLevel < model.survivalLevels.count
        return ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: won ? "trophy.fill" : "hourglass")
                    .font(.system(size: 44))
                    .foregroundStyle(won ? Color.yellow : Color.pink)
                    .accessibilityHidden(true)
                Text(won ? "You won Level \(model.survivalLevel)!" : "Your ball was squished")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(GameModel.format(model.elapsed))
                    .font(.title.monospacedDigit())
                if won && !hasNextLevel {
                    Text("All five levels complete").font(.subheadline).foregroundStyle(.secondary)
                }
                Button(won ? (hasNextLevel ? "Next Level" : "Play Again") : "Try Again") {
                    let previousConfiguration = model.arenaConfiguration
                    let previousObstacles = model.arenaObstacles
                    arena.reset()
                    if won && hasNextLevel { model.advanceSurvivalLevel() }
                    if model.arenaConfiguration != previousConfiguration || model.arenaObstacles != previousObstacles {
                        rebuildArena()
                    }
                }
                .buttonStyle(PopupButtonStyle(border: won ? .yellow : .pink))
            }
            .multilineTextAlignment(.center)
            .padding(28).frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26)).padding(24)
        }
    }
    private var survivorResults: some View {
        let survivor = model.survivingColor
        let won = survivor != nil && survivor == model.survivorPick
        return ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    if won {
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
                    Image(systemName: won ? "party.popper.fill" : "flag.checkered")
                        .font(.system(size: 50))
                        .foregroundStyle(won ? Color.yellow : Color.secondary)
                }
                .frame(height: 68)
                .accessibilityHidden(true)
                Text(won ? "You picked the winner!" : survivor == nil ? "No balls survived" : "\(survivor?.title ?? "") wins")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if let survivor {
                    Label("\(survivor.title) was the last ball standing", systemImage: "circle.fill")
                        .foregroundStyle(survivor.tint)
                }
                Text(GameModel.format(model.elapsed)).font(.title3.monospacedDigit())
                Button("Play Again", action: arena.reset)
                    .buttonStyle(PopupButtonStyle(border: survivor?.tint ?? .pink))
            }
            .multilineTextAlignment(.center)
            .padding(28).frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26)).padding(24)
        }
        .onAppear {
            if won {
                withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.58)) {
                    confettiExpanded = true
                }
            }
        }
        .onDisappear { confettiExpanded = false }
    }
    private var survivorLoss: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("You lost").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if let pick = model.survivorPick {
                    Label("\(pick.title) was squished", systemImage: "circle.fill")
                        .foregroundStyle(pick.tint)
                }
                Button("Play Again", action: arena.reset)
                    .buttonStyle(PopupButtonStyle(border: .pink))
                Button("Continue Watching", action: arena.continueWatching)
                    .buttonStyle(PopupButtonStyle(border: .cyan))
            }
            .multilineTextAlignment(.center)
            .padding(28).frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26)).padding(24)
        }
    }
    private var pauseMenu: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 18) {
                Text("Game paused").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Button("Resume", action: arena.resumeRun)
                    .buttonStyle(PopupButtonStyle(border: .pink))
                Button("End Game and Reset", role: .destructive, action: arena.reset)
                    .buttonStyle(PopupButtonStyle(border: .red))
            }
            .padding(28).frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26)).padding(24)
        }
    }
    private func results(_ r:GameResult) -> some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing:18) {
                Image(systemName:r.newRecord ? "trophy.fill" : "hourglass").font(.system(size:38)).foregroundStyle(r.newRecord ? Color.yellow : Color.pink)
                Text(r.newRecord ? "NEW LONGEST RUN" : "ARENA FULL").font(.caption.weight(.bold)).tracking(2)
                Text(GameModel.format(r.duration)).font(.system(size:46,weight:.bold,design:.rounded)).monospacedDigit()
                HStack(spacing:24) { stat("BALLS", "\(r.balls)"); stat("FIRST CRUSH",r.firstCrush.map(GameModel.format) ?? "—") }
                Button("Play Again", action: arena.reset)
                    .buttonStyle(PopupButtonStyle(border: .pink))
            }.padding(28).frame(maxWidth:340).background(.regularMaterial,in:RoundedRectangle(cornerRadius:26)).padding(24)
        }
    }
    private func stat(_ label:String,_ value:String) -> some View { VStack(spacing:4) { Text(value).font(.headline.monospacedDigit()); Text(label).font(.caption2).foregroundStyle(.secondary) } }
}


struct SettingsView: View {
    @ObservedObject var model: GameModel
    @State private var draft: GameConfiguration
    @Environment(\.dismiss) private var dismiss
    let onApply: (GameConfiguration) -> Void

    init(model: GameModel, onApply: @escaping (GameConfiguration) -> Void) {
        self.model = model
        self.onApply = onApply
        _draft = State(initialValue: model.configuration)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Feedback") {
                    Toggle("Sound", isOn: $model.sound)
                    Toggle("Haptics", isOn: $model.haptics)
                }
                if model.mode != .survival {
                    Section("Ball physics") {
                        control("Ball radius", $draft.ballRadius, 3...7, step: 0.5, unit: "pt")
                        Toggle("Gravity", isOn: $draft.gravityEnabled)
                        if draft.gravityEnabled {
                            control("Gravity strength", Binding(get: { -draft.gravity }, set: { draft.gravity = -$0 }), 2...20, step: 0.2, unit: "")
                        } else {
                            control("Ball speed", $draft.zeroGravityLaunchSpeed, 30...300, step: 10, unit: "pt/s")
                            Text("Your first ball launches diagonally down and right. All balls keep this speed as they bounce.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        control("Bounciness", $draft.restitution, 0.5...1, step: 0.01, unit: "")
                    }
                    Section("Pendulum") {
                        control("Swing duration", $draft.swingDuration, 0.8...4, step: 0.1, unit: "s")
                        control("Swing angle", degrees($draft.swingAngle), 25...50, step: 1, unit: "°")
                        control("Blade length", $draft.bladeLength, 100...165, step: 5, unit: "pt")
                        control("Blade half-angle", degrees($draft.bladeHalfAngle), 7...15, step: 0.5, unit: "°")
                        control("Hub radius", $draft.hubRadius, 18...30, step: 1, unit: "pt")
                    }
                    Section {
                        control("Arena radius", $draft.arenaRadius, 170...190, step: 2, unit: "pt")
                        Stepper("Maximum balls: \(draft.maximumBalls)", value: $draft.maximumBalls, in: 50...650, step: 25)
                    } header: { Text("Arena") } footer: {
                        Text("Capacity is a fixed ball-count limit, not measured fullness. Large balls and high limits can cause crowding.")
                    }
                    Section {
                        Button("Restore default physics", role: .destructive) { draft = .defaults }
                    } footer: {
                        Text("Physics changes start a fresh arena. Each configuration has its own longest run and history. Default records are preserved. Sound and haptics save immediately.")
                    }
                    Section("How to play") { Text("Place one ball. Every genuine pinch creates two new balls. Aim for the longest time before the arena reaches capacity.") }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                if model.mode != .survival {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { onApply(draft) } }
            }
        }
    }

    private func degrees(_ value: Binding<CGFloat>) -> Binding<Double> {
        Binding(get: { Double(value.wrappedValue) * 180 / .pi }, set: { value.wrappedValue = CGFloat($0 * .pi / 180) })
    }

    private func control<T: BinaryFloatingPoint>(_ title: String, _ value: Binding<T>, _ range: ClosedRange<T>, step: T, unit: String) -> some View  {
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
}
