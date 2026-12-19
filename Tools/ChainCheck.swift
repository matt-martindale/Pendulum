import AppKit
import SpriteKit
import Metal

typealias UIColor = NSColor

@main
enum ChainCheck {
    static func main() {
        var score = ChainScore()
        for n in 1...60 {
            score.hit(total: 80)
            let factor = n < 10 ? 1 : n < 25 ? 2 : n < 50 ? 3 : 5
            precondition(score.points == n * factor)
        }
        for _ in 0..<20 { score.hit(total: 80) }
        precondition(score.cleared && score.points == 800)
        print("Multipliers and clear bonus passed")

        guard let device = MTLCreateSystemDefaultDevice() else {
            print("Metal unavailable")
            return
        }
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "chainSettings")
        defer { defaults.set(saved, forKey: "chainSettings") }
        let legacy = #"{"count":65,"speed":70,"radius":32,"duration":0.55,"launches":3}"#
        defaults.set(Data(legacy.utf8), forKey: "chainSettings")
        precondition(ChainSettings.load() == ChainSettings(count: 65, speed: 70, radius: 32, duration: 1))
        for settings in [ChainSettings(), ChainSettings(count: 150, speed: 20, radius: 80, duration: 1),
                         ChainSettings(count: 10, speed: 20, radius: 15, duration: 3)] {
            let model = GameModel(candidate: SurvivalLevel.levels[0])
            model.mode = .chainReaction
            model.chainSettings = settings
            precondition(ChainSettings.load() == settings)
            let scene = ArenaScene(model: model)
            let renderer = SKRenderer(device: device)
            renderer.scene = scene
            scene.prepareTrial()
            var frame = 0
            for _ in 0..<5 {
                let start = frame
                repeat {
                    frame += 1
                    scene.stepTrial(renderer, frame: frame, launchFrame: start)
                    if model.phase == .ready {
                        precondition(frame == start + 1)
                        let spot = ([0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5]).map { CGPoint(x: C.center.x + CGFloat($0) * 25, y: C.center.y) }
                            .first { scene.launchTrial(at: $0, velocity: CGVector(dx: 1, dy: 1)) }
                        precondition(spot != nil, "No launch point for \(settings.count) on first shot")
                        if settings.count == 150 {
                            // Aim at the first target and drive it into the projectile.
                            let target = scene.childNode(withName: "ball0")!
                            let seed = scene.childNode(withName: "ball150")!
                            target.physicsBody!.velocity = CGVector(dx: -20, dy: 0)
                            seed.physicsBody!.velocity = CGVector(dx: 20, dy: 0)
                        }
                        scene.pauseRun()
                        precondition(model.phase == .paused && scene.isPaused)
                        scene.resumeRun()
                        precondition(model.phase == .running && !scene.isPaused)
                    }
                    precondition(frame - start < 3600)
                } while model.phase != .finished
                let result = model.chainScore
                print(settings.count, result.destroyed, result.points)
                if settings.count == 150 { precondition(result.cleared && result.points == 1500) }
                precondition(result.destroyed + model.balls == settings.count)
                precondition(scene.children.filter { $0.name?.hasPrefix("ball") == true }.count == model.balls)
                scene.reset()
                precondition(model.chainScore.points == 0 && model.phase == .ready)
            }
        }
    }
}
