import SwiftUI

// Release switches. Set a mode to true to include it in the next build.
struct GameCatalog {
    static let current = GameCatalog(
        infection: true,
        colorWars: true,
        shockwave: true
    )

    let modes: [GameModel.Mode]
    let achievements: [Achievement]

    init(infection: Bool, colorWars: Bool, shockwave: Bool) {
        let enabled = GameModel.Mode.allCases.filter { mode in
            switch mode {
            case .infection: infection
            case .colorWars: colorWars
            case .shockwave: shockwave
            case .arenaFill, .survival, .notes, .lastBallStanding: true
            }
        }
        modes = enabled
        achievements = Achievement.allCases.filter { enabled.contains($0.mode) }
    }

    func restoredMode(_ name: String?) -> GameModel.Mode {
        let saved: GameModel.Mode
        switch name {
        case "Arena Fill": saved = .arenaFill
        case "Note Hunt": saved = .notes
        case "Chain Reaction": saved = .shockwave
        default: saved = GameModel.Mode(rawValue: name ?? "") ?? .arenaFill
        }
        return modes.contains(saved) ? saved : .arenaFill
    }
}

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
    var laser = LaserSettings()
    var count = 16
    var sizePercent = 100.0
    var speedPercent = 100.0

    func changesLayout(from old: NoteSettings) -> Bool {
        count != old.count || sizePercent != old.sizePercent
    }
}

struct ChainSettings: Codable, Equatable {
    static let countRange = 10...150
    static let speedRange = 10...160
    static let radiusRange = 15...80
    static let durationRange = 1.0...5.0
    static let durationStep = 0.1

    var count = 100
    var speed = 25
    var radius = 35
    var duration = 3.5

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "chainSettings"),
              let saved = try? JSONDecoder().decode(Self.self, from: data),
              countRange.contains(saved.count), speedRange.contains(saved.speed),
              radiusRange.contains(saved.radius), durationRange.contains(saved.duration) else { return Self() }
        return saved
    }
}

struct InfectionSettings: Codable, Equatable {
    // Cap the spiral before neighboring balls start to overlap.
    static let countRange = 1...150
    static let safehouseRange = 0...6
    static let radiusRange: ClosedRange<CGFloat> = 3...6
    static let speedRange: ClosedRange<Double> = 5...100
    static let durationRange: ClosedRange<Double> = 0.5...10
    static let neutralColor = UIColor(red: 0.17, green: 0.32, blue: 0.26, alpha: 1)
    var uninfected = 99
    var radius: CGFloat = 5
    var speed = 20.0
    var duration = 7.0
    var safehouses = 0
    var total: Int { uninfected + 1 }

    var isCustom: Bool { self != InfectionSettings() }

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: "infectionSettings"),
              var saved = try? JSONDecoder().decode(Self.self, from: data),
              countRange.contains(saved.uninfected), saved.radius >= radiusRange.lowerBound,
              safehouseRange.contains(saved.safehouses),
              saved.speed >= speedRange.lowerBound,
              durationRange.contains(saved.duration) else { return Self() }
        saved.radius = min(saved.radius, radiusRange.upperBound)
        saved.speed = min(saved.speed, speedRange.upperBound)
        return saved
    }

    func save(to defaults: UserDefaults) {
        // Leave defaults implicit so future tuning takes effect automatically.
        if isCustom {
            defaults.set(try? JSONEncoder().encode(self), forKey: "infectionSettings")
        } else {
            defaults.removeObject(forKey: "infectionSettings")
        }
    }
}

struct InfectionRun {
    let settings: InfectionSettings
    // The launcher is added after all the white balls.
    var seed: Int { settings.uninfected }

    init(settings: InfectionSettings = InfectionSettings()) {
        self.settings = settings
    }

    private var infected = Set<Int>()
    private var deadlines: [Int: TimeInterval] = [:]
    var count: Int { infected.count }
    var contagious: Int { deadlines.count }
    var won: Bool { count == settings.total }
    var earnsOutbreak: Bool { won && !settings.isCustom }
    var finished: Bool { won || (count > 0 && contagious == 0) }

    mutating func start() {
        infected = [seed]
        deadlines = [seed: settings.duration]
    }

    mutating func contact(_ a: Int, _ b: Int, at time: TimeInterval) -> Int? {
        let target: Int
        if let end = deadlines[a], time < end { target = b }
        else if let end = deadlines[b], time < end { target = a }
        else { return nil }
        guard infected.insert(target).inserted else { return nil }
        deadlines[target] = time + settings.duration
        return target
    }

    mutating func expire(at time: TimeInterval) -> [Int] {
        let expired = deadlines.compactMap { id, end in time >= end ? id : nil }
        for id in expired { deadlines[id] = nil }
        return expired
    }
}

enum Achievement: String, CaseIterable {
    case firstCrush,
         instantSquish,
         overload,
         survivor,
         veteran,
         againstAllOdds,
         perfectHarmony,
         outbreak,
         colorChampion,
         shockwave,
         unstoppable

    var mode: GameModel.Mode {
        switch self {
        case .firstCrush, .instantSquish, .overload: .arenaFill
        case .survivor, .veteran, .unstoppable: .survival
        case .againstAllOdds: .lastBallStanding
        case .perfectHarmony: .notes
        case .outbreak: .infection
        case .colorChampion: .colorWars
        case .shockwave: .shockwave
        }
    }

    static func qualifiesForInstantSquish(_ elapsed: TimeInterval) -> Bool {
        (0...0.05).contains(elapsed)
    }

    var requiredSurvivalWins: Int? {
        switch self {
        case .survivor: return 10
        case .veteran: return 24 // Completing level 24 unlocks level 25.
        case .unstoppable: return 50
        default: return nil
        }
    }

    var details: (title: String, goal: String) {
        switch self {
        case .firstCrush: return ("First Crush", "Crush your first ball.")
        case .instantSquish: return ("Instant Squish", "Get your ball crushed within 0.05 seconds of launch.")
        case .overload: return ("Overload", "Reach \(GameConfiguration.ballLimit) balls in Sandbox.")
        case .survivor: return ("Survivor", "Beat 10 Survival levels.")
        case .veteran: return ("Veteran", "Reach level 25 in Survival.")
        case .againstAllOdds: return ("Against All Odds", "Pick the winner in Last Ball Standing.")
        case .perfectHarmony: return ("Perfect Harmony", "Light all 64 Soundwave notes with one ball.")
        case .colorChampion: return ("Color Champion", "Win a game of Color Wars.")
        case .shockwave: return ("Chain Reaction", "Clear every target in Shockwave using the default settings.")
        case .outbreak: return ("Outbreak", "Infect every ball in Infection using the default settings.")
        case .unstoppable: return ("Unstoppable", "Beat 50 Survival levels.")
        }
    }
}

// Frequent timer ticks only invalidate views that display the clock.
final class RunClock: ObservableObject {
    @Published var elapsed: Double = 0
}

final class GameModel: ObservableObject {
    // Keep hidden trophies on disk when another trophy is awarded.
    @Published private var earnedAchievements: Set<Achievement> = []
    var achievements: Set<Achievement> { earnedAchievements.intersection(GameCatalog.current.achievements) }

    // A count alone can hide a new unlock when a mode leaves the catalog.
    @Published private var seenAchievements: Set<Achievement> = []
    var hasNewAchievements: Bool { !achievements.isSubset(of: seenAchievements) }

    func markAchievementsSeen() {
        seenAchievements.formUnion(achievements)
        UserDefaults.standard.set(seenAchievements.map { $0.rawValue }, forKey: "seenAchievements")
    }

    func unlock(_ achievement: Achievement) {
        #if !SURVIVAL_BENCHMARK
        guard GameCatalog.current.achievements.contains(achievement), !earnedAchievements.contains(achievement) else { return }
        earnedAchievements.insert(achievement)
        UserDefaults.standard.set(earnedAchievements.map { $0.rawValue }, forKey: "achievements")
        #endif
    }

    private func checkSurvivalAchievements() {
        for achievement in GameCatalog.current.achievements {
            if let wins = achievement.requiredSurvivalWins, completedSurvivalLevels >= wins {
                unlock(achievement)
            }
        }
    }

    private func restoreAchievements(from defaults: UserDefaults) {
        earnedAchievements = Set((defaults.stringArray(forKey: "achievements") ?? []).compactMap(Achievement.init(rawValue:)))
        if let seen = defaults.stringArray(forKey: "seenAchievements") {
            seenAchievements = Set(seen.compactMap(Achievement.init(rawValue:)))
        } else if defaults.integer(forKey: "seenAchievementCount") >= earnedAchievements.count {
            seenAchievements = earnedAchievements
        }
        checkSurvivalAchievements()
        guard !defaults.bool(forKey: "importedRunAchievements.v2") else { return }
        // Sandbox history is stored separately for each arena and configuration.
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix("history") {
            guard let data = value as? Data,
                  let runs = try? JSONDecoder().decode([GameResult].self, from: data) else { continue }
            if runs.contains(where: { $0.firstCrush != nil }) { unlock(.firstCrush) }
            if runs.contains(where: { $0.firstCrush.map(Achievement.qualifiesForInstantSquish) == true }) {
                unlock(.instantSquish)
            }
            if runs.contains(where: { $0.balls >= GameConfiguration.ballLimit }) { unlock(.overload) }
        }
        defaults.set(true, forKey: "importedRunAchievements.v2")
    }

    enum Arena: String, CaseIterable {
        static let infectionArenas: [Arena] = [.hexagon, .circle]
        static let noteArenas: [Arena] = [.octagon, .circle, .square, .laser]
        case hexagon = "Hexagon"
        case laser = "Laser"
        case vortex = "Vortex"
        case circle = "Circle"
        case square = "Square"
        case octagon = "Octagon"
        case round = "Pendulum"
        case piston = "Piston"
    }
    enum Mode: String, CaseIterable {
        case arenaFill = "Sandbox"
        case survival = "Survival"
        case notes = "Soundwave"
        case lastBallStanding = "Last Ball Standing"
        case infection = "Infection"
        case colorWars = "Color Wars"
        case shockwave = "Shockwave"

        var supportsCustomization: Bool { self != .survival }
    }
    enum Phase { case ready, running, paused, finished }
    var hasRunInProgress: Bool { phase == .running || phase == .paused }
    @Published private(set) var configuration: GameConfiguration
    @Published var showPlacementHint: Bool
    @Published var resourcesReady = false
    @Published var phase: Phase = .ready
    @Published var mode: Mode = .arenaFill
    @Published private(set) var manualArena: Arena = .round
    @Published var infectionArena: Arena = .hexagon {
        didSet { UserDefaults.standard.set(infectionArena.rawValue, forKey: "infectionArena") }
    }
    @Published var noteArena: Arena = .octagon {
        didSet { UserDefaults.standard.set(noteArena.rawValue, forKey: "noteArena") }
    }
    @Published var litNotes = 0
    @Published var noteSettings = NoteSettings() {
        didSet {
            let d = UserDefaults.standard
            d.set(try? JSONEncoder().encode(noteSettings.laser), forKey: "noteLaser")
            d.set(noteSettings.count, forKey: "noteCount")
            d.set(noteSettings.sizePercent, forKey: "noteCrusherSize")
            d.set(noteSettings.speedPercent, forKey: "noteCrusherSpeed")
        }
    }
    var noteCount: Int { noteSettings.count }
    static let noteBallLimit = 32
    static let noteRange = 1...64
    var arenaType: Arena {
        if mode == .shockwave { return .circle }
        if mode == .colorWars { return .square }
        if mode == .infection { return infectionArena }
        if mode == .notes { return noteArena }
        if mode == .survival { return currentLevel.arenaType }
        return manualArena
    }
    @Published private(set) var survivalLevel = 1
    let survivalLevels: [SurvivalLevel]
    @Published private(set) var completedSurvivalLevels = 0
    private var currentLevel: SurvivalLevel { survivalLevels[survivalLevel - 1] }
    var survivalTarget: TimeInterval { currentLevel.seconds }
    @Published var warScore = WarScore()
    @Published var warSettings = ColorWarsSettings.load() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(warSettings), forKey: "colorWarsSettings") }
    }

    @Published var chainTargetsCleared = 0
    var chainTargetsLeft: Int { chainSettings.count - chainTargetsCleared }
    var earnsShockwave: Bool {
        mode == .shockwave && chainTargetsLeft == 0 && chainSettings == ChainSettings()
    }
    var chainProgress: Double { Double(chainTargetsCleared) / Double(chainSettings.count) }
    @Published var chainSettings = ChainSettings.load() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(chainSettings), forKey: "chainSettings") }
    }

    var arenaConfiguration: GameConfiguration {
        if mode == .shockwave {
            var arena = GameConfiguration.defaults
            arena.maximumBalls = chainSettings.count + 1
            arena.ballRadius = 6
            arena.zeroGravityLaunchSpeed = CGFloat(chainSettings.speed)
            return arena
        }
        if mode == .colorWars {
            var arena = GameConfiguration.defaults
            arena.maximumBalls = 2 * warSettings.ballsPerTeam
            arena.zeroGravityLaunchSpeed = CGFloat(warSettings.speed)
            arena.ballRadius = 7
            return arena
        }
        if mode == .infection {
            var arena = GameConfiguration.defaults
            // Keep enough room between the flat sides for the largest starting layout.
            if infectionArena == .hexagon { arena.arenaRadius = 194 }
            arena.ballRadius = infectionSettings.radius
            arena.zeroGravityLaunchSpeed = CGFloat(infectionSettings.speed)
            arena.maximumBalls = infectionSettings.total
            return arena
        }
        if mode == .notes {
            var arena = GameConfiguration.defaults
            if noteArena == .laser { arena.laser = noteSettings.laser }
            return arena
        }
        return mode == .survival ? currentLevel.arena : configuration
    }
    var arenaObstacles: [ArenaObstacle] {
        if mode == .infection { return InfectionShelters(count: infectionSettings.safehouses).walls }
        return mode == .survival ? currentLevel.obstacles : []
    }
    @Published var survivorPick: SurvivorColor?
    @Published var survivingColor: SurvivorColor?
    @Published var showingSurvivorLoss = false
    @Published var infectedCount = 0
    @Published var contagiousCount = 0
    @Published private(set) var infectionSettings = InfectionSettings()

    func applyInfectionSettings(_ settings: InfectionSettings) {
        infectionSettings = settings
        settings.save(to: .standard)
        infectedCount = 0
        contagiousCount = 0
        balls = 0
        elapsed = 0
        phase = .ready
    }

    let clock = RunClock()
    var elapsed: Double {
        get { clock.elapsed }
        set { clock.elapsed = newValue }
    }
    @Published var balls = 0
    @Published var best: Double
    @Published var history: [GameResult]
    @Published var result: GameResult?
    @Published var sound: Bool { didSet { UserDefaults.standard.set(sound, forKey: "sound") } }
    @Published var haptics: Bool { didSet { UserDefaults.standard.set(haptics, forKey: "haptics") } }
    private static func configurationKey(for arena: Arena) -> String {
        if arena == .laser { return "gameConfiguration.laser" }
        if arena == .vortex { return "gameConfiguration.spinner" }
        return arena == .round ? "gameConfiguration" : "gameConfiguration.squarePiston"
    }
    private static func savedConfiguration(for arena: Arena) -> GameConfiguration {
        guard let data = UserDefaults.standard.data(forKey: configurationKey(for: arena)),
              var config = try? JSONDecoder().decode(GameConfiguration.self, from: data) else { return .defaults }
        if arena == .piston {
            let range = GameConfiguration.Piston.descentRange
            config.piston.descent = min(range.upperBound, max(range.lowerBound, config.piston.descent))
            config.piston.returnTime = min(config.piston.returnTime, GameConfiguration.Piston.returnTimeRange.upperBound)
        }
        return config
    }
    #if SURVIVAL_BENCHMARK
    init(candidate: SurvivalLevel) {
        survivalLevels = [candidate]
        mode = .survival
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
        infectionSettings = InfectionSettings.load(from: d)
        if let saved = Arena(rawValue: d.string(forKey: "infectionArena") ?? ""), Arena.infectionArenas.contains(saved) {
            infectionArena = saved
        }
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
        mode = GameCatalog.current.restoredMode(d.string(forKey: "gameMode"))
        manualArena = selectedArena
        best = 0
        history = []
        sound = d.object(forKey: "sound") as? Bool ?? true
        haptics = d.object(forKey: "haptics") as? Bool ?? true
        if let saved = Arena(rawValue: d.string(forKey: "noteArena") ?? ""), Arena.noteArenas.contains(saved) {
            noteArena = saved
        }
        var notes = NoteSettings()
        if let data = d.data(forKey: "noteLaser"), let laser = try? JSONDecoder().decode(LaserSettings.self, from: data) {
            notes.laser = laser
        }
        let count = d.integer(forKey: "noteCount")
        let size = d.double(forKey: "noteCrusherSize")
        let speed = d.double(forKey: "noteCrusherSpeed")
        if Self.noteRange.contains(count) { notes.count = count }
        if NoteSettings.sizeRange.contains(size) { notes.sizePercent = size }
        if NoteSettings.speedRange.contains(speed) { notes.speedPercent = speed }
        let completed = d.integer(forKey: "completedSurvivalLevels")
        completedSurvivalLevels = min(max(0, completed), survivalLevels.count)
        survivalLevel = min(completedSurvivalLevels + 1, survivalLevels.count)
        restoreAchievements(from: d)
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
        guard mode == .survival, phase == .running, elapsed >= survivalTarget,
              survivalLevel > completedSurvivalLevels, canSelectSurvivalLevel(survivalLevel) else { return }
        completedSurvivalLevels = survivalLevel
        checkSurvivalAchievements()
        UserDefaults.standard.set(completedSurvivalLevels, forKey: "completedSurvivalLevels")
    }
    private var recordSuffix: String {
        let configurationSuffix = configuration.recordKey == GameConfiguration.originalRecordKey ? "" : "." + configuration.recordKey
        if manualArena == .laser { return ".laser" + configurationSuffix }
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
    var minimumCapacity: Int {
        guard mode == .arenaFill, hasRunInProgress else { return 50 }
        return min(GameConfiguration.ballLimit, max(50, (balls / 25 + 1) * 25))
    }

    func safeConfiguration(_ proposed: GameConfiguration) -> GameConfiguration {
        guard mode == .arenaFill, hasRunInProgress, proposed.maximumBalls <= balls else { return proposed }
        var adjusted = proposed
        adjusted.maximumBalls = max(configuration.maximumBalls, minimumCapacity)
        return adjusted
    }

    func apply(_ proposed: GameConfiguration) {
        let config = safeConfiguration(proposed)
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
