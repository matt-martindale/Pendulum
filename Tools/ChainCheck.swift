import AppKit
import SpriteKit
import Metal

typealias UIColor = NSColor

@main
enum ChainCheck {
    static func main() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "chainSettings")
        defer { defaults.set(saved, forKey: "chainSettings") }
        defaults.removeObject(forKey: "chainSettings")
        precondition(ChainSettings.load() == ChainSettings(count: 100, speed: 25, radius: 35, duration: 3.5))
        for speed in stride(from: 10, through: 160, by: 5) {
            let settings = ChainSettings(count: 65, speed: speed, radius: 32, duration: 5)
            defaults.set(try! JSONEncoder().encode(settings), forKey: "chainSettings")
            precondition(ChainSettings.load() == settings)
        }
        print("Defaults and speed range passed")

        let check = GameModel(candidate: SurvivalLevel.levels[0])
        check.mode = .shockwave
        for settings in [ChainSettings(), ChainSettings(count: 95), ChainSettings(speed: 30),
                         ChainSettings(radius: 36), ChainSettings(duration: 3.6)] {
            check.chainSettings = settings
            check.chainTargetsCleared = settings.count - 1
            precondition(!check.earnsShockwave)
            check.chainTargetsCleared += 1
            precondition(check.earnsShockwave == (settings == ChainSettings()))
        }
        check.chainSettings = ChainSettings()
        check.mode = .infection
        precondition(!check.earnsShockwave)
        print("Shockwave trophy eligibility passed")

        guard let device = MTLCreateSystemDefaultDevice() else {
            print("Metal unavailable")
            return
        }
        for settings in [ChainSettings(), ChainSettings(count: 150, speed: 10, radius: 80, duration: 1),
                         ChainSettings(count: 10, speed: 160, radius: 15, duration: 5)] {
            let model = GameModel(candidate: SurvivalLevel.levels[0])
            model.mode = .shockwave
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
                            target.physicsBody!.velocity = CGVector(dx: -CGFloat(settings.speed), dy: 0)
                            seed.physicsBody!.velocity = CGVector(dx: CGFloat(settings.speed), dy: 0)
                        }
                        scene.pauseRun()
                        precondition(model.phase == .paused && scene.isPaused)
                        scene.resumeRun()
                        precondition(model.phase == .running && !scene.isPaused)
                    }
                    precondition(frame - start < 3600)
                } while model.phase != .finished
                print(settings.count, model.chainTargetsCleared, model.chainTargetsLeft)
                if settings.count == 150 { precondition(model.chainProgress == 1) }
                precondition(model.chainTargetsLeft == model.balls)
                precondition(model.earnsShockwave == (model.balls == 0 && settings == ChainSettings()))
                precondition((model.chainProgress == 1) == (model.balls == 0))
                precondition(scene.children.filter { $0.name?.hasPrefix("ball") == true }.count == model.balls)
                scene.reset()
                precondition(model.chainProgress == 0 && model.chainTargetsLeft == settings.count && model.phase == .ready)
            }
        }
    }
}
