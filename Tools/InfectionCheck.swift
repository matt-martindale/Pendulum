import AppKit
import SpriteKit
import Metal

typealias UIColor = NSColor

@main
enum InfectionCheck {
    static func main() {
        var run = InfectionRun(settings: InfectionSettings(duration: 4))
        let seed = run.seed
        run.start()
        precondition(run.contact(0, seed, at: 0.25) == 0)
        precondition(run.contact(seed, 1, at: 0.5) == 1)
        precondition(run.contact(0, 2, at: 0.5) == 2)
        precondition(run.contact(seed, 0, at: 3.9) == nil)
        precondition(run.contact(seed, 3, at: 4.0) == nil)
        precondition(run.expire(at: 4.0) == [seed])
        precondition(run.contact(0, seed, at: 4.1) == nil)
        precondition(run.contact(0, 3, at: 4.2) == 3)
        precondition(run.expire(at: 4.25) == [0])
        precondition(run.contagious == 3 && run.count == 5)
        _ = run.expire(at: 8.2)
        precondition(run.finished && !run.won)
        run.start()
        _ = run.expire(at: 4.0)
        precondition(run.finished && run.count == 1)
        run.start()
        for id in 0..<seed {
            precondition(run.contact(seed, id, at: 1) == id)
        }
        precondition(run.won && run.finished)
        let custom = InfectionSettings(uninfected: 2, speed: 80, duration: 3)
        var pair = InfectionRun(settings: custom)
        pair.start()
        precondition(pair.contact(pair.seed, 0, at: 2.9) == 0 && !pair.won)
        precondition(pair.expire(at: 3) == [pair.seed])
        precondition(pair.contact(0, 1, at: 5) == 1 && pair.won)
        precondition(custom.isCustom && !InfectionSettings().isCustom)
        precondition(InfectionSettings(radius: 8).isCustom)
        for settings in [InfectionSettings(), InfectionSettings(uninfected: 98),
                         InfectionSettings(radius: 6), InfectionSettings(speed: 30),
                         InfectionSettings(duration: 7)] {
            var trial = InfectionRun(settings: settings)
            trial.start()
            _ = trial.expire(at: settings.duration)
            precondition(trial.finished && !trial.earnsOutbreak)
            trial.start()
            for id in 0..<trial.seed {
                _ = trial.contact(trial.seed, id, at: 0.25)
            }
            precondition(trial.won && trial.earnsOutbreak == (settings == InfectionSettings()))
        }
        print("Infection timing, outcomes and Outbreak eligibility passed")

        guard let device = MTLCreateSystemDefaultDevice() else {
            print("No Metal device available for SpriteKit trials")
            return
        }
        for settings in [InfectionSettings(), InfectionSettings(uninfected: 1, radius: 3, speed: 10, duration: 0.5),
                         InfectionSettings(uninfected: 150, radius: 10, speed: 250, duration: 10)] {
            for arena in GameModel.Arena.infectionArenas {
                simulate(settings, arena: arena, device: device)
            }
        }
    }

    static func simulate(_ settings: InfectionSettings, arena: GameModel.Arena, device: MTLDevice) {
        let model = GameModel(candidate: SurvivalLevel.levels[0])
        model.mode = .infection
        precondition(model.arenaType == .hexagon)
        model.infectionArena = arena
        model.applyInfectionSettings(settings)
        precondition(InfectionSettings.load(from: .standard) == settings)
        precondition(model.arenaConfiguration.zeroGravityLaunchSpeed == settings.speed)
        precondition(model.arenaConfiguration.ballRadius == settings.radius)
        let scene = ArenaScene(model: model)
        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        scene.prepareTrial()
        let positions = scene.children.filter { $0.name?.hasPrefix("ball") == true }.map { $0.position }
        precondition(positions.count == settings.uninfected)
        for (index, point) in positions.enumerated() {
            let dx = abs(point.x - C.center.x), dy = abs(point.y - C.center.y)
            if arena == .hexagon {
                let projection = max(dy, dx * cos(.pi / 6) + dy * 0.5)
                precondition(projection + settings.radius <= model.arenaConfiguration.hexagonApothem)
            } else {
                precondition(hypot(dx, dy) + settings.radius <= model.arenaConfiguration.arenaRadius)
            }
            for other in positions.prefix(index) {
                precondition(hypot(point.x - other.x, point.y - other.y) > 2 * settings.radius)
            }
        }
        var frame = 0
        for _ in 0..<(settings == InfectionSettings() ? 10 : 2) {
            frame += 1
            let launch = frame
            scene.stepTrial(renderer, frame: frame, launchFrame: launch)
            if arena == .hexagon {
                let outside = CGPoint(x: C.center.x, y: C.center.y + model.arenaConfiguration.hexagonApothem + 1)
                precondition(!scene.launchTrial(at: outside, velocity: .zero))
            }
            precondition(scene.launchTrial(at: C.center, velocity: CGVector(dx: 1, dy: 1)))
            precondition(model.balls == model.infectionSettings.total && model.contagiousCount == 1)
            for _ in 0..<(settings.total * (Int(ceil(settings.duration * 60)) + 1)) {
                frame += 1
                scene.stepTrial(renderer, frame: frame, launchFrame: launch)
                if model.phase == .finished { break }
            }
            precondition(model.phase == .finished)
            precondition(model.infectedCount == model.infectionSettings.total || model.contagiousCount == 0)
            print(arena.rawValue, model.infectedCount, "infected in", model.elapsed, "seconds")
            scene.reset()
            precondition(model.phase == .ready && model.infectedCount == 0 && model.contagiousCount == 0)
        }
    }
}
