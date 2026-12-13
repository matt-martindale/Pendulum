// macOS command-line runner. Never uses the player's saved settings or progress.
import AppKit
import SpriteKit
import Metal

typealias UIColor = NSColor

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var x = state
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        return x ^ (x >> 31)
    }
}

private struct Candidate {
    let level: SurvivalLevel
    let source: String

    init(_ arena: GameModel.Arena, gravityEnabled: Bool, rng: inout Seeded) {
        let seconds = Int.random(in: 10...59, using: &rng)
        let size = Int.random(in: 4...10, using: &rng)
        let speed = Int.random(in: 9...24, using: &rng) * 10
        let gravity = gravityEnabled ? -Int.random(in: 3...12, using: &rng) : 0
        let bounce = Double(Int.random(in: 80...100, using: &rng)) / 100
        let args = "ballSize: \(size), ballSpeed: \(speed), gravity: \(gravity), restitution: \(bounce)"
        switch arena {
        case .round:
            level = .vibeball(seconds: Double(seconds), swingDuration: 1.2, swingAngleDegrees: 35,
                              ballSize: CGFloat(size), ballSpeed: CGFloat(speed), gravity: CGFloat(gravity), restitution: bounce)
            source = ".vibeball(seconds: \(seconds), swingDuration: 1.2, swingAngleDegrees: 35, \(args)),"
        case .piston:
            level = .piston(seconds: Double(seconds), descentTime: 0.65, returnTime: 1.2,
                            ballSize: CGFloat(size), ballSpeed: CGFloat(speed), gravity: CGFloat(gravity), restitution: bounce)
            source = ".piston(seconds: \(seconds), descentTime: 0.65, returnTime: 1.2, \(args)),"
        case .spinner:
            level = .spinner(seconds: Double(seconds), ballSize: CGFloat(size), ballSpeed: CGFloat(speed),
                             gravity: CGFloat(gravity), restitution: bounce)
            source = ".spinner(seconds: \(seconds), \(args)),"
        default: preconditionFailure("Expected a Survival arena")
        }
    }
}

private func trial(_ level: SurvivalLevel, device: MTLDevice, seed: UInt64) -> (Bool, String) {
    var rng = Seeded(state: seed)
    let model = GameModel(candidate: level)
    let scene = ArenaScene(model: model)
    let renderer = SKRenderer(device: device)
    renderer.scene = scene
    scene.prepareTrial()
    let delay = Int.random(in: 1...360, using: &rng)
    for frame in 0...delay { scene.stepTrial(renderer, frame: frame, launchFrame: delay) }
    let arena = level.arena
    let angle = CGFloat.random(in: 0..<(2 * .pi), using: &rng)
    let speed = arena.gravityEnabled ? CGFloat.random(in: 30...210, using: &rng) : arena.zeroGravityLaunchSpeed
    let velocity = CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed)
    let range = -arena.arenaRadius...arena.arenaRadius
    var start = CGPoint.zero
    for _ in 0..<10000 {
        start = CGPoint(x: C.center.x + CGFloat.random(in: range, using: &rng),
                        y: C.center.y + CGFloat.random(in: range, using: &rng))
        if scene.launchTrial(at: start, velocity: velocity) { break }
    }
    precondition(model.phase == .running, "No valid placement")
    for frame in 1...Int(level.seconds * 60) {
        scene.stepTrial(renderer, frame: frame + delay, launchFrame: delay)
        if model.phase == .finished { break }
        if frame == 5 {
            guard let ball = scene.childNode(withName: "ball0"), ball.position != start else {
                fatalError("SpriteKit did not move the ball")
            }
        }
    }
    precondition(model.phase == .finished, "Simulation did not reach an outcome")
    let won = model.elapsed >= level.seconds
    return (won, "\(seed),\(delay),\(start.x),\(start.y),\(velocity.dx),\(velocity.dy),\(model.elapsed),\(won)")
}

@main
enum SurvivalBench {
    static func main() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { fatalError("A Metal device is required") }
        let args = CommandLine.arguments
        let seed = args.count > 1 ? UInt64(args[1]) : 20261212
        let count = args.count > 2 ? Int(args[2]) : 6
        guard let seed, let count, count > 0 else { fatalError("Expected numeric seed and positive level count") }
        var rng = Seeded(state: seed)
        var bag: [(GameModel.Arena, Bool)] = []
        var report = "# Survival candidates · seed \(seed)\n\n100 random launches per candidate at 60 Hz. Easy ≥70%, Medium ≥40%, Hard ≥15%, Expert <15%.\n"
        var csv = "candidate,trial,seed,idleFrames,x,y,vx,vy,seconds,won\n"
        for id in 1...count {
            if bag.isEmpty {
                let arenas: [GameModel.Arena] = [.round, .piston, .spinner]
                bag = arenas.flatMap { [($0, true), ($0, false)] }.shuffled(using: &rng)
            }
            let (arena, gravity) = bag.removeLast()
            let candidate = Candidate(arena, gravityEnabled: gravity, rng: &rng)
            var wins = 0
            for n in 1...100 {
                let seed = rng.next()
                let (won, row) = autoreleasepool { trial(candidate.level, device: device, seed: seed) }
                if won { wins += 1 }
                csv += "\(id),\(n),\(row)\n"
            }
            let grade = wins >= 70 ? "Easy" : wins >= 40 ? "Medium" : wins >= 15 ? "Hard" : "Expert"
            let summary = "\(id). \(candidate.level.arenaType.rawValue) · \(Int(candidate.level.seconds))s · \(wins)/100 · \(grade)"
            print(summary)
            report += "\n## \(summary)\n\n```swift\n\(candidate.source)\n```\n"
        }
        try report.write(toFile: "Survival-\(seed).md", atomically: true, encoding: .utf8)
        try csv.write(toFile: "Survival-\(seed).csv", atomically: true, encoding: .utf8)
    }
}
