import AppKit
import SpriteKit
import Metal

typealias UIColor = NSColor

@main
enum ColorWarsCheck {
    static func main() {
        let defaults = ColorWarsSettings()
        precondition(defaults.speed == 100)
        for speed in [nil, 260, 150] as [Int?] {
            var fields = ["layers": 4, "ballsPerTeam": 6]
            fields["speed"] = speed
            let saved = try! JSONEncoder().encode(fields)
            let restored = try! JSONDecoder().decode(ColorWarsSettings.self, from: saved)
            precondition(restored == ColorWarsSettings(layers: 4, ballsPerTeam: 6, speed: speed == 150 ? 150 : defaults.speed))
        }
        print("Default and saved speeds passed")
        var score = WarScore()
        var brick = WarBrick.center(nil)
        precondition(brick.hit(by: .cyan, score: &score) == .painted)
        precondition(brick.hit(by: .pink, score: &score) == .painted)
        precondition(brick.hit(by: .pink, score: &score) == .shattered)
        precondition(brick.hit(by: .pink, score: &score) == .blocked)
        precondition(score == WarScore())
        for i in 1...WarScore.targetCount {
            var goal = WarBrick.target(.pink)
            precondition(goal.hit(by: .cyan, score: &score) == .blocked && goal == .target(.pink))
            precondition(goal.hit(by: .pink, score: &score) == .shattered)
            precondition(goal.hit(by: .pink, score: &score) == .blocked)
            precondition(score[.pink] == i && score[.cyan] == 0)
            precondition(score.winner == (i == WarScore.targetCount ? .pink : nil))
        }
        precondition(score.playerWon)
        var loss = WarScore()
        for _ in 1...WarScore.targetCount {
            precondition(!loss.playerWon)
            loss.score(for: .cyan)
        }
        precondition(loss.winner == .cyan && !loss.playerWon)
        print("Center wall, targets and win conditions passed")
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        checkAim(device)
        checkCrossing(device)
        for settings in [ColorWarsSettings(), ColorWarsSettings(layers: 1, ballsPerTeam: 1, speed: ColorWarsSettings.speedRange.lowerBound),
                         ColorWarsSettings(layers: 5, ballsPerTeam: 8, speed: ColorWarsSettings.speedRange.upperBound)] {
            let model = GameModel(candidate: SurvivalLevel.levels[0])
            model.mode = .colorWars
            model.warSettings = settings
            let scene = ArenaScene(model: model)
            let renderer = SKRenderer(device: device)
            renderer.scene = scene
            scene.prepareTrial()
            var frame = 0
            for _ in 0..<3 {
                frame += 1
                let start = frame
                scene.stepTrial(renderer, frame: frame, launchFrame: start)
                precondition(scene["//centerBrick"].count == settings.layers * WarScore.targetCount)
                precondition(scene["//target"].count == 2 * WarScore.targetCount)
                let lastID = 2 * settings.ballsPerTeam - 1
                for id in 0..<lastID {
                    let ball = scene.childNode(withName: "ball\(id)")!
                    precondition((ball.position.x - C.center.x) * WarTeam.team(forBall: id).startSide > 0)
                }
                precondition(scene.childNode(withName: "ball\(lastID)") == nil)
                scene.startColorWars(at: C.center)
                scene.startColorWars(at: CGPoint(x: C.center.x - 80, y: C.center.y))
                precondition(model.phase == .ready)
                scene.startColorWars(at: CGPoint(x: C.center.x + 80, y: C.center.y))
                for id in 0...lastID {
                    let v = scene.childNode(withName: "ball\(id)")!.physicsBody!.velocity
                    precondition(abs(hypot(v.dx, v.dy) - CGFloat(settings.speed)) < 0.1)
                }
                precondition(model.phase == .running && model.balls == settings.ballsPerTeam * 2)
                scene.pauseRun()
                precondition(model.phase == .paused)
                scene.resumeRun()
                // Give slower rounds the same travel distance before timing out.
                let seconds = max(600, Int(600 * ColorWarsSettings.defaultSpeed / settings.speed))
                for _ in 0..<(60 * seconds) {
                    frame += 1
                    scene.stepTrial(renderer, frame: frame, launchFrame: start)
                    if model.phase == .finished { break }
                }
                print(settings, model.elapsed, model.warScore)
                precondition(model.phase == .finished && model.warScore.winner != nil, "\(settings) timed out at \(model.warScore)")
                precondition(scene["//target"].count == 2 * WarScore.targetCount - model.warScore[.cyan] - model.warScore[.pink])
                scene.reset()
                precondition(model.phase == .ready && model.warScore == WarScore())
            }
        }
    }

    static func checkAim(_ device: MTLDevice) {
        let model = GameModel(candidate: SurvivalLevel.levels[0])
        model.mode = .colorWars
        model.warSettings = ColorWarsSettings(ballsPerTeam: 1)
        let scene = ArenaScene(model: model)
        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        scene.prepareTrial()
        let point = CGPoint(x: C.center.x + 95, y: C.center.y)
        let shots = [CGVector(dx: -80, dy: 0), CGVector(dx: 0, dy: 80),
                     CGVector(dx: -80, dy: 4), CGVector(dx: 3, dy: -80), CGVector(dx: -60, dy: 60)]
        for (index, aim) in shots.enumerated() {
            let start = index * 14
            scene.stepTrial(renderer, frame: start, launchFrame: start)
            scene.startColorWars(at: point, aim: aim)
            let pink = scene.childNode(withName: "ball1")!
            for frame in 1...12 {
                scene.stepTrial(renderer, frame: start + frame, launchFrame: start)
                let x = pink.position.x - point.x, y = pink.position.y - point.y
                precondition(abs(x * aim.dy - y * aim.dx) / hypot(aim.dx, aim.dy) < 0.1)
            }
            let dx = pink.position.x - point.x, dy = pink.position.y - point.y
            precondition(dx * aim.dx + dy * aim.dy > 0 && hypot(dx, dy) > CGFloat(model.warSettings.speed) * 0.15)
            scene.reset()
        }
        print("Pink ball follows all five aim directions before impact")
    }

    // Direct a single pink ball at one row and isolate each contact from random bounces.
    static func checkCrossing(_ device: MTLDevice) {
        let model = GameModel(candidate: SurvivalLevel.levels[0])
        model.mode = .colorWars
        model.warSettings = ColorWarsSettings(layers: 1, ballsPerTeam: 1)
        let scene = ArenaScene(model: model)
        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        scene.prepareTrial()
        scene.stepTrial(renderer, frame: 0, launchFrame: 0)
        scene.startColorWars(at: CGPoint(x: C.center.x + 80, y: C.center.y), aim: CGVector(dx: -4, dy: 3))
        let launch = scene.childNode(withName: "ball1")!.physicsBody!.velocity
        let speed = CGFloat(model.warSettings.speed)
        precondition(abs(launch.dx + speed * 0.8) < 0.1 && abs(launch.dy - speed * 0.6) < 0.1)
        scene.childNode(withName: "ball0")?.removeFromParent()
        let pink = scene.childNode(withName: "ball1")!
        let brick = scene["//centerBrick"][4] as! SKShapeNode
        let targets = scene["//target"].compactMap { $0 as? SKShapeNode }
        let left = targets.first { $0.position.x < C.center.x && $0.position.y == brick.position.y }!
        let right = targets.first { $0.position.x > C.center.x && $0.position.y == brick.position.y }!
        // SKShapeNode resolves dynamic system colors to a concrete color space.
        let pinkFill = left.fillColor, cyanFill = right.fillColor
        precondition(pinkFill.usingColorSpace(.sRGB)!.redComponent > cyanFill.usingColorSpace(.sRGB)!.redComponent)
        var frame = 0
        func shoot(x: CGFloat, dx: CGFloat, distance: CGFloat) {
            pink.position = CGPoint(x: x, y: brick.position.y)
            for _ in 0..<(Int(distance * 60 / speed) + 5) {
                frame += 1
                pink.physicsBody?.velocity = CGVector(dx: dx, dy: 0)
                scene.stepTrial(renderer, frame: frame, launchFrame: 0)
                if pink.physicsBody!.velocity.dx * dx < 0 { break }
            }
            precondition(pink.physicsBody!.velocity.dx * dx < 0)
        }
        shoot(x: C.center.x + 100, dx: speed, distance: 100)
        precondition(right.parent != nil && right.fillColor == cyanFill)
        shoot(x: C.center.x + 80, dx: -speed, distance: 100)
        precondition(brick.parent != nil && brick.fillColor == pinkFill && pink.position.x > C.center.x)
        shoot(x: C.center.x + 80, dx: -speed, distance: 100)
        precondition(brick.parent == nil && model.warScore == WarScore())
        shoot(x: C.center.x + 80, dx: -speed, distance: 270)
        precondition(pink.position.x < C.center.x && left.parent == nil && model.warScore[.pink] == 1)
        print("Board layout, target protection, wall breach and crossing passed")
    }
}
