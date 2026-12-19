import AppKit
import SpriteKit
import Metal

typealias UIColor = NSColor

@main
enum LaserCheck {
    static func main() throws {
        let levels = SurvivalLevel.levels.filter { $0.arenaType == .laser }
        precondition(levels.count == 3 && !GameModel.Mode.survival.supportsCustomization)
        var config = GameConfiguration.defaults
        config.laser = LaserSettings(degreesPerSecond: 240, burst: 0.1, interval: 0.5)
        let restored = try JSONDecoder().decode(GameConfiguration.self, from: JSONEncoder().encode(config))
        precondition(restored == config && restored.recordKey != GameConfiguration.defaults.recordKey)
        precondition(GameModel.Arena.noteArenas.contains(.laser))
        guard let device = MTLCreateSystemDefaultDevice() else { print("Metal unavailable"); return }
        checkBeam(device)
        for level in levels {
            let model = GameModel(candidate: level)
            let scene = ArenaScene(model: model)
            let renderer = SKRenderer(device: device)
            renderer.scene = scene
            scene.prepareTrial()
            var frame = 0
            var wins = 0
            for trial in 0..<40 {
                let start = frame
                scene.stepTrial(renderer, frame: frame, launchFrame: start)
                precondition(!scene.launchTrial(at: C.center, velocity: .zero))
                let angle = CGFloat(trial) * 2.4
                let point = CGPoint(x: C.center.x + 95 * cos(angle), y: C.center.y + 95 * sin(angle))
                let aim = CGFloat(trial) * 0.47
                precondition(scene.launchTrial(at: point, velocity: CGVector(dx: cos(aim), dy: sin(aim))))
                for _ in 0...Int(level.seconds * 60) {
                    frame += 1
                    scene.stepTrial(renderer, frame: frame, launchFrame: start)
                    if model.phase == .finished { break }
                }
                precondition(model.phase == .finished && model.elapsed >= level.arena.laser.interval - 0.02)
                if model.elapsed >= level.seconds { wins += 1 }
                scene.reset()
                precondition(scene.childNode(withName: "//laserBeam")?.isHidden == true)
                frame += 1
            }
            print("Survival", level.seconds, "seconds:", wins, "of 40 survived")
        }
        for mode: GameModel.Mode in [.arenaFill, .notes, .lastBallStanding] {
            let model = GameModel(candidate: levels[0])
            model.mode = mode
            if mode == .notes { model.noteArena = .laser } else { model.selectArena(.laser) }
            let scene = ArenaScene(model: model)
            let renderer = SKRenderer(device: device)
            renderer.scene = scene
            scene.prepareTrial()
            let beam = scene.childNode(withName: "//laserBeam")!
            for frame in 0...180 {
                scene.stepTrial(renderer, frame: frame, launchFrame: 180)
                precondition(beam.isHidden)
            }
            if mode == .lastBallStanding {
                model.survivorPick = .pink
                scene.startLastBallStanding()
                precondition(model.balls == 6)
            } else {
                precondition(scene.launchTrial(at: CGPoint(x: C.center.x + 105, y: C.center.y),
                                               velocity: CGVector(dx: 1, dy: 1)))
            }
            let fast = LaserSettings(degreesPerSecond: 240, burst: 2, interval: 0.5)
            var live = model.arenaConfiguration
            live.laser = fast
            scene.updatePhysics(live)
            var fired = false
            for frame in 181...3780 {
                scene.stepTrial(renderer, frame: frame, launchFrame: 180)
                if !beam.isHidden && !fired {
                    fired = true
                    scene.pauseRun()
                    precondition(scene.isPaused)
                    scene.resumeRun()
                }
                if model.showingSurvivorLoss { scene.continueWatching() }
                if mode == .arenaFill && model.balls >= 200 { break }
                if model.phase == .finished { break }
            }
            print(mode.rawValue, model.balls, model.litNotes, model.phase)
            precondition(fired)
            switch mode {
            case .arenaFill: precondition(model.balls >= 200)
            case .notes: precondition(model.litNotes == model.noteCount && model.balls <= GameModel.noteBallLimit)
            case .lastBallStanding: precondition(model.phase == .finished && model.balls <= 1)
            default: preconditionFailure()
            }
            scene.reset()
            precondition(beam.isHidden && model.balls == 0 && model.phase == .ready)
        }
    }

    static func checkBeam(_ device: MTLDevice) {
        // At half a second the ray points up. The opposite side must remain safe.
        let level = SurvivalLevel.laser(seconds: 2, rotation: 180, burst: 0.1, interval: 0.5, ballSpeed: 30)
        for side: CGFloat in [1, -1] {
            let model = GameModel(candidate: level)
            let scene = ArenaScene(model: model)
            let renderer = SKRenderer(device: device)
            renderer.scene = scene
            scene.prepareTrial()
            let beam = scene.childNode(withName: "//laserBeam")!
            scene.stepTrial(renderer, frame: 0, launchFrame: 0)
            let origin = CGPoint(x: C.center.x, y: C.center.y + side * 90)
            precondition(scene.launchTrial(at: origin, velocity: CGVector(dx: 0, dy: side)))
            for frame in 1...75 {
                scene.stepTrial(renderer, frame: frame, launchFrame: 0)
                if frame == 29 { precondition(beam.isHidden && model.balls == 1) }
                if frame == 32 { precondition(!beam.isHidden) }
                if frame == 38 { precondition(beam.isHidden) }
                if frame == 68 { precondition(!beam.isHidden) }
                if model.phase == .finished { break }
            }
            if side > 0 {
                precondition(model.balls == 0 && abs(model.elapsed - 0.5) < 0.02)
            } else {
                precondition(model.phase == .running && model.balls == 1)
            }
        }
        print("Burst duration, cooldown, forward hit and rear clearance passed")
    }
}
