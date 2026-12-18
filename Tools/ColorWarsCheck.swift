import AppKit
import SpriteKit
import Metal

typealias UIColor = NSColor

@main
enum ColorWarsCheck {
    static func main() {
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
        print("Center wall, targets and win conditions passed")
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        checkCrossing(device)
        for settings in [ColorWarsSettings(), ColorWarsSettings(layers: 1, ballsPerTeam: 1),
                         ColorWarsSettings(layers: 5, ballsPerTeam: 8)] {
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
                for id in 0..<(2 * settings.ballsPerTeam) {
                    let ball = scene.childNode(withName: "ball\(id)")!
                    precondition((ball.position.x - C.center.x) * WarTeam.team(forBall: id).startSide > 0)
                }
                scene.startColorWars()
                precondition(model.phase == .running && model.balls == settings.ballsPerTeam * 2)
                scene.pauseRun()
                precondition(model.phase == .paused)
                scene.resumeRun()
                for _ in 0..<(60 * 600) {
                    frame += 1
                    scene.stepTrial(renderer, frame: frame, launchFrame: start)
                    if model.phase == .finished { break }
                }
                print(settings, model.elapsed, model.warScore)
                precondition(model.phase == .finished && model.warScore.winner != nil)
                precondition(scene["//target"].count == 2 * WarScore.targetCount - model.warScore[.cyan] - model.warScore[.pink])
                scene.reset()
                precondition(model.phase == .ready && model.warScore == WarScore())
            }
        }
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
        scene.startColorWars()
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
        func shoot(x: CGFloat, dx: CGFloat, frames: Int) {
            pink.position = CGPoint(x: x, y: brick.position.y)
            for _ in 0..<frames {
                frame += 1
                pink.physicsBody?.velocity = CGVector(dx: dx, dy: 0)
                scene.stepTrial(renderer, frame: frame, launchFrame: 0)
                if pink.physicsBody!.velocity.dx * dx < 0 { break }
            }
            precondition(pink.physicsBody!.velocity.dx * dx < 0)
        }
        shoot(x: C.center.x + 100, dx: 260, frames: 25)
        precondition(right.parent != nil && right.fillColor == cyanFill)
        shoot(x: C.center.x + 80, dx: -260, frames: 25)
        precondition(brick.parent != nil && brick.fillColor == pinkFill && pink.position.x > C.center.x)
        shoot(x: C.center.x + 80, dx: -260, frames: 25)
        precondition(brick.parent == nil && model.warScore == WarScore())
        shoot(x: C.center.x + 80, dx: -260, frames: 70)
        precondition(pink.position.x < C.center.x && left.parent == nil && model.warScore[.pink] == 1)
        print("Board layout, target protection, wall breach and crossing passed")
    }
}
