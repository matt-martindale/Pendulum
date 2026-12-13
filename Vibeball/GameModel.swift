import SwiftUI

enum SurvivorColor: Int, CaseIterable, Identifiable {
    case pink, purple, cyan, green, orange, yellow

    var id: Int { rawValue }
    var title: String { String(describing: self).capitalized }
    var tint: Color { Color(GameConfiguration.survivorPalette[rawValue]) }
}

struct GameResult: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let duration: Double
    let balls: Int
    let firstCrush: Double?
    let newRecord: Bool
}

struct NoteSettings: Equatable {
    static let sizeRange: ClosedRange<Double> = 50...150
    static let speedRange: ClosedRange<Double> = 25...200
    var count = 16
    var sizePercent = 100.0
    var speedPercent = 100.0

    func changesLayout(from old: NoteSettings) -> Bool {
        count != old.count || sizePercent != old.sizePercent
    }
}

final class GameModel: ObservableObject {
    enum Arena: String, CaseIterable {
        static let noteArenas: [Arena] = [.octagon, .circle, .square]
        case vortex = "Vortex"
        case circle = "Circle"
        case square = "Square"
        case octagon = "Octagon"
        case round = "Pendulum"
        case piston = "Piston"
    }
    enum Mode: String, CaseIterable {
        case survival = "Survival"
        case arenaFill = "Sandbox"
        case lastBallStanding = "Last Ball Standing"
        case notes = "Soundwave"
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
    @Published var noteArena: Arena = .octagon {
        didSet { UserDefaults.standard.set(noteArena.rawValue, forKey: "noteArena") }
    }
    @Published var litNotes = 0
    @Published var noteSettings = NoteSettings() {
        didSet {
            let d = UserDefaults.standard
            d.set(noteSettings.count, forKey: "noteCount")
            d.set(noteSettings.sizePercent, forKey: "noteCrusherSize")
            d.set(noteSettings.speedPercent, forKey: "noteCrusherSpeed")
        }
    }
    var noteCount: Int { noteSettings.count }
    static let noteBallLimit = 32
    static let noteRange = 1...64
    var arenaType: Arena {
        if mode == .notes { return noteArena }
        if mode == .survival { return currentLevel.arenaType }
        return manualArena
    }
    @Published private(set) var survivalLevel = 1
    let survivalLevels: [SurvivalLevel]
    @Published private(set) var completedSurvivalLevels = 0
    private var currentLevel: SurvivalLevel { survivalLevels[survivalLevel - 1] }
    var survivalTarget: TimeInterval { currentLevel.seconds }
    var arenaConfiguration: GameConfiguration {
        if mode == .notes { return .defaults }
        return mode == .survival ? currentLevel.arena : configuration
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
        if arena == .vortex { return "gameConfiguration.spinner" }
        return arena == .round ? "gameConfiguration" : "gameConfiguration.squarePiston"
    }
    private static func savedConfiguration(for arena: Arena) -> GameConfiguration {
        guard let data = UserDefaults.standard.data(forKey: configurationKey(for: arena)),
              let config = try? JSONDecoder().decode(GameConfiguration.self, from: data) else { return .defaults }
        return config
    }
    #if SURVIVAL_BENCHMARK
    init(candidate: SurvivalLevel) {
        survivalLevels = [candidate]
        configuration = candidate.arena
        showPlacementHint = false
        sound = false
        haptics = false
        best = 0
        history = []
    }
    #endif
    init() {
        survivalLevels = SurvivalLevel.levels
        let d = UserDefaults.standard
        let savedArena = d.string(forKey: "arenaType") ?? ""
        let selectedArena: Arena
        switch savedArena {
        case "Spinning S": selectedArena = .vortex
        case "Square Piston": selectedArena = .piston
        default: selectedArena = Arena(rawValue: savedArena) ?? .round
        }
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
        let savedMode = d.string(forKey: "gameMode") ?? ""
        switch savedMode {
        case "Arena Fill": mode = .arenaFill
        case "Note Hunt": mode = .notes
        default: mode = Mode(rawValue: savedMode) ?? .survival
        }
        manualArena = selectedArena
        best = 0
        history = []
        sound = d.object(forKey: "sound") as? Bool ?? true
        haptics = d.object(forKey: "haptics") as? Bool ?? true
        if let saved = Arena(rawValue: d.string(forKey: "noteArena") ?? ""), Arena.noteArenas.contains(saved) {
            noteArena = saved
        }
        var notes = NoteSettings()
        let count = d.integer(forKey: "noteCount")
        let size = d.double(forKey: "noteCrusherSize")
        let speed = d.double(forKey: "noteCrusherSpeed")
        if Self.noteRange.contains(count) { notes.count = count }
        if NoteSettings.sizeRange.contains(size) { notes.sizePercent = size }
        if NoteSettings.speedRange.contains(speed) { notes.speedPercent = speed }
        let completed = d.integer(forKey: "completedSurvivalLevels")
        completedSurvivalLevels = min(max(0, completed), survivalLevels.count)
        if !SurvivalLevel.playtestEnabled {
            survivalLevel = min(completedSurvivalLevels + 1, survivalLevels.count)
        }
        noteSettings = notes
        loadRecords()
    }
    func canSelectSurvivalLevel(_ level: Int) -> Bool {
        (1...survivalLevels.count).contains(level) &&
            (SurvivalLevel.playtestEnabled || level <= completedSurvivalLevels + 1)
    }
    func selectSurvivalLevel(_ level: Int) {
        guard mode == .survival, phase == .ready, canSelectSurvivalLevel(level) else { return }
        survivalLevel = level
    }
    func recordSurvivalWinIfEarned() {
        guard !SurvivalLevel.playtestEnabled, mode == .survival, phase == .running,
              elapsed >= survivalTarget, survivalLevel == completedSurvivalLevels + 1 else { return }
        completedSurvivalLevels = survivalLevel
        UserDefaults.standard.set(completedSurvivalLevels, forKey: "completedSurvivalLevels")
    }
    private var recordSuffix: String {
        let configurationSuffix = configuration.recordKey == GameConfiguration.originalRecordKey ? "" : "." + configuration.recordKey
        if manualArena == .vortex { return ".spinner" + configurationSuffix }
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
