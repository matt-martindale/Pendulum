import SwiftUI

enum SurvivorColor: Int, CaseIterable, Identifiable {
    case pink, purple, cyan, green, orange, yellow

    var id: Int { rawValue }
    var title: String { String(describing: self).capitalized }
    var tint: Color { Color(uiColor: GameConfiguration.survivorPalette[rawValue]) }
}

struct GameResult: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let duration: Double
    let balls: Int
    let firstCrush: Double?
    let newRecord: Bool
}

final class GameModel: ObservableObject {
    enum Arena: String, CaseIterable {
        case round = "Round Pendulum"
        case piston = "Square Piston"
    }
    enum Mode: String, CaseIterable {
        case survival = "Survival"
        case arenaFill = "Arena Fill"
        case lastBallStanding = "Last Ball Standing"
    }
    enum Phase { case ready, running, paused, finished }
    var hasRunInProgress: Bool { phase == .running || phase == .paused }
    @Published private(set) var configuration: GameConfiguration
    @Published var showPlacementHint: Bool
    @Published var resourcesReady = false
    @Published var audioPreparationFailed = false
    @Published var phase: Phase = .ready
    @Published var mode: Mode = .survival
    @Published private(set) var manualArena: Arena = .round
    var arenaType: Arena { mode == .survival ? currentLevel.arenaType : manualArena }
    @Published private(set) var survivalLevel = 1
    let survivalLevels = SurvivalLevel.levels
    private var currentLevel: SurvivalLevel { survivalLevels[survivalLevel - 1] }
    var survivalTarget: TimeInterval { currentLevel.seconds }
    var arenaConfiguration: GameConfiguration {
        mode == .survival ? currentLevel.arena : configuration
    }
    var arenaObstacles: [ArenaObstacle] {
        mode == .survival ? currentLevel.obstacles : []
    }
    @Published var survivorPick: SurvivorColor?
    @Published var survivingColor: SurvivorColor?
    @Published var showingSurvivorLoss = false
    @Published var elapsed: Double = 0
    @Published var balls = 0
    @Published var best: Double
    @Published var history: [GameResult]
    @Published var result: GameResult?
    @Published var sound: Bool { didSet { UserDefaults.standard.set(sound, forKey: "sound") } }
    @Published var haptics: Bool { didSet { UserDefaults.standard.set(haptics, forKey: "haptics") } }
    private static func configurationKey(for arena: Arena) -> String {
        arena == .round ? "gameConfiguration" : "gameConfiguration.squarePiston"
    }
    private static func savedConfiguration(for arena: Arena) -> GameConfiguration {
        guard let data = UserDefaults.standard.data(forKey: configurationKey(for: arena)),
              let config = try? JSONDecoder().decode(GameConfiguration.self, from: data) else { return .defaults }
        return config
    }
    init() {
        let d = UserDefaults.standard
        let selectedArena = Arena(rawValue: d.string(forKey: "arenaType") ?? "") ?? .round
        let pistonKey = Self.configurationKey(for: .piston)
        // Existing installations already saved an arena configuration before onboarding was added.
        if d.object(forKey: "hasSeenPlacementHint") == nil {
            let existingInstall = d.data(forKey: pistonKey) != nil || d.data(forKey: Self.configurationKey(for: .round)) != nil
            d.set(existingInstall, forKey: "hasSeenPlacementHint")
        }
        showPlacementHint = !d.bool(forKey: "hasSeenPlacementHint")
        if d.data(forKey: pistonKey) == nil {
            // Snapshot the formerly shared settings before either arena can change.
            let shared = Self.savedConfiguration(for: .round)
            d.set(try? JSONEncoder().encode(shared), forKey: pistonKey)
        }
        configuration = Self.savedConfiguration(for: selectedArena)
        mode = Mode(rawValue: d.string(forKey: "gameMode") ?? "") ?? .survival
        manualArena = selectedArena
        best = 0
        history = []
        sound = d.object(forKey: "sound") as? Bool ?? true
        haptics = d.object(forKey: "haptics") as? Bool ?? true
        loadRecords()
    }
    func advanceSurvivalLevel() {
        guard survivalLevel < survivalLevels.count else { return }
        survivalLevel += 1
    }
    #if SURVIVAL_PLAYTEST
    func selectPlaytestLevel(_ level: Int) -> Bool {
        guard mode == .survival, phase == .ready, level != survivalLevel,
              (1...survivalLevels.count).contains(level) else { return false }
        survivalLevel = level
        return true
    }
    #endif
    private var recordSuffix: String {
        let configurationSuffix = configuration.recordKey == GameConfiguration.originalRecordKey ? "" : "." + configuration.recordKey
        return manualArena == .piston ? ".squarePiston" + configurationSuffix : configurationSuffix
    }
    func selectArena(_ arena: Arena) {
        guard phase == .ready, mode != .survival, manualArena != arena else { return }
        manualArena = arena
        configuration = Self.savedConfiguration(for: arena)
        loadRecords()
    }
    private func loadRecords() {
        let d = UserDefaults.standard
        best = d.double(forKey: "best" + recordSuffix)
        history = (try? JSONDecoder().decode([GameResult].self, from: d.data(forKey: "history" + recordSuffix) ?? Data())) ?? []
    }
    func apply(_ config: GameConfiguration) {
        guard mode != .survival, configuration != config else { return }
        configuration = config
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(config) { d.set(data, forKey: Self.configurationKey(for: arenaType)) }
        loadRecords()
        guard !hasRunInProgress else { return }
        resourcesReady = false; elapsed = 0; balls = 0; result = nil; phase = .ready
    }
    func finish(time: Double, count: Int, first: Double?) {
        guard phase == .running else { return }
        elapsed = time; balls = count
        let record = time > best
        if record { best = time; UserDefaults.standard.set(best, forKey: "best" + recordSuffix) }
        let entry = GameResult(date: Date(), duration: time, balls: count, firstCrush: first, newRecord: record)
        result = entry; history.insert(entry, at: 0)
        history = Array(history.prefix(100))
        if let data = try? JSONEncoder().encode(history) { UserDefaults.standard.set(data, forKey: "history" + recordSuffix) }
        phase = .finished
    }
    static func format(_ t: Double) -> String {
        let cs = Int(max(0,t) * 100)
        return String(format: "%02d:%02d.%02d", cs / 6000, (cs / 100) % 60, cs % 100)
    }
}
