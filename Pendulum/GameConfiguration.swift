import SwiftUI
import SpriteKit

struct GameConfiguration: Codable, Equatable {
    struct Piston: Codable, Equatable {
        var descent: Double
        var returnTime: Double
        var widthPercent: CGFloat = 36
        var thickness: CGFloat = 22

        // Preserve the original timing for saved games and Survival levels.
        init(swingDuration: Double) {
            descent = 0.65 * swingDuration
            returnTime = 1.2 * swingDuration
        }
    }
    struct Corners: Codable, Equatable {
        var angle: CGFloat = 45
        var reach: CGFloat = 28
        var radians: CGFloat { angle * .pi / 180 }
        var height: CGFloat { reach * tan(radians) }

        func path(in rect: CGRect, scale: CGFloat = 1) -> CGPath {
            guard reach > 0 else { return CGPath(rect: rect, transform: nil) }
            let x = reach * scale, y = height * scale
            let path = CGMutablePath()
            path.addLines(between: [
                CGPoint(x: rect.minX + x, y: rect.minY), CGPoint(x: rect.maxX - x, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY + y), CGPoint(x: rect.maxX, y: rect.maxY - y),
                CGPoint(x: rect.maxX - x, y: rect.maxY), CGPoint(x: rect.minX + x, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY - y), CGPoint(x: rect.minX, y: rect.minY + y)
            ])
            path.closeSubpath()
            return path
        }
    }
    var corners = Corners()
    var piston = Piston(swingDuration: 1.5)
    var arenaRadius: CGFloat = 184
    var ballRadius: CGFloat = 7
    var hubRadius: CGFloat = 25
    var swingDuration: Double = 1.5
    var swingAngle: CGFloat = 0.72
    var bladeLength: CGFloat = 150
    var bladeHalfAngle: CGFloat = 0.19
    var gravity: CGFloat = -9.8
    var gravityEnabled = false
    var zeroGravityLaunchSpeed: CGFloat = 150
    var effectiveGravity: CGFloat { gravityEnabled ? gravity : 0 }
    var initialVelocity: CGVector {
        guard !gravityEnabled else { return .zero }
        // Fixed diagonal direction keeps placement and timing meaningful.
        let component = zeroGravityLaunchSpeed / sqrt(CGFloat(2))
        return CGVector(dx: component, dy: -component)
    }
    var restitution: CGFloat = 0.94
    var maximumBalls: Int = 650
    var pivot: CGPoint { CGPoint(x: 200, y: 220 - arenaRadius + 22) }
    static let defaults = GameConfiguration()

    // Records for the original physics were stored without a configuration suffix.
    static let originalRecordKey: String = {
        var original = GameConfiguration()
        original.ballRadius = 4.5
        original.gravityEnabled = true
        return original.recordKey
    }()
    init() {}

    // Older configurations used the pendulum timing for both arenas.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        arenaRadius = try c.decode(CGFloat.self, forKey: .arenaRadius)
        ballRadius = try c.decode(CGFloat.self, forKey: .ballRadius)
        hubRadius = try c.decode(CGFloat.self, forKey: .hubRadius)
        swingDuration = try c.decode(Double.self, forKey: .swingDuration)
        corners = try c.decodeIfPresent(Corners.self, forKey: .corners) ?? Corners()
        piston = try c.decodeIfPresent(Piston.self, forKey: .piston) ?? Piston(swingDuration: swingDuration)
        swingAngle = try c.decode(CGFloat.self, forKey: .swingAngle)
        bladeLength = try c.decode(CGFloat.self, forKey: .bladeLength)
        bladeHalfAngle = try c.decode(CGFloat.self, forKey: .bladeHalfAngle)
        gravity = try c.decode(CGFloat.self, forKey: .gravity)
        restitution = try c.decode(CGFloat.self, forKey: .restitution)
        maximumBalls = try c.decode(Int.self, forKey: .maximumBalls)
        gravityEnabled = try c.decodeIfPresent(Bool.self, forKey: .gravityEnabled) ?? true
        zeroGravityLaunchSpeed = try c.decodeIfPresent(CGFloat.self, forKey: .zeroGravityLaunchSpeed) ?? 120
    }
    var recordKey: String {
        let values: [Double] = [Double(arenaRadius), Double(ballRadius), Double(hubRadius), swingDuration, Double(swingAngle), Double(bladeLength), Double(bladeHalfAngle), Double(effectiveGravity), Double(restitution), Double(maximumBalls)]
        var base = values.map { String($0) }.joined(separator: "|")
        if piston != Piston(swingDuration: swingDuration) {
            base += "|piston|\(piston.descent)|\(piston.returnTime)|\(piston.widthPercent)|\(piston.thickness)"
        }
        if corners != Corners() {
            base += "|corners|\(corners.reach)|\(corners.reach == 0 ? 0 : corners.angle)"
        }
        return gravityEnabled ? base : base + "|zeroGravity|" + String(Double(zeroGravityLaunchSpeed))
    }

    static let sceneSize = CGSize(width: 400, height: 440)
    static let center = CGPoint(x: 200, y: 220)
    static let palette: [UIColor] = [.systemPink, .systemPurple, .systemCyan, .systemGreen, .systemOrange]
    static let survivorPalette = palette + [.systemYellow]
    static let outline = UIColor(red: 0.88, green: 0.90, blue: 0.96, alpha: 1)
    static let background = UIColor(red: 0.075, green: 0.087, blue: 0.135, alpha: 1)
}

struct ArenaObstacle: Equatable {
    enum Shape: Equatable {
        case circle(radius: CGFloat)
        case rectangle(width: CGFloat, height: CGFloat)
        // Vertices must describe a convex polygon in counterclockwise order.
        case polygon(vertices: [CGPoint])
    }

    let shape: Shape
    // Offset in points from the arena center. Positive x is right and positive y is up.
    let offset: CGPoint
    var rotationDegrees: CGFloat = 0
}

struct SurvivalLevel {
    let seconds: Double
    let arena: GameConfiguration
    let obstacles: [ArenaObstacle]

    // Presets are played in order. Supply any initializer argument to tune a single level.
    static let presets: [SurvivalLevel] = [
        SurvivalLevel(seconds: 15, swingDuration: 1, swingAngleDegrees: 35),
        SurvivalLevel(seconds: 25, swingDuration: 1.2, swingAngleDegrees: 35, bladeLength: 155),
        SurvivalLevel(seconds: 10, swingDuration: 1, swingAngleDegrees: 38, bladeLength: 155),
        SurvivalLevel(seconds: 35, swingDuration: 0.9, swingAngleDegrees: 40, bladeLength: 160, obstacles: [
            ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: -64, y: 58)),
            ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: 64, y: 58))
        ]),
        SurvivalLevel(seconds: 45, swingDuration: 0.8, swingAngleDegrees: 42, bladeLength: 165, obstacles: [
            ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: -64, y: 58)),
            ArenaObstacle(shape: .rectangle(width: 40, height: 12),
                          offset: CGPoint(x: 63, y: 80), rotationDegrees: 28)
        ])
    ]

    // Distances are in points. A negative gravity value pulls down.
    private init(
        seconds: Double,
        ballRadius: CGFloat = 7,
        zeroGravityBallSpeed: CGFloat = 120,
        gravity: CGFloat = 0,
        restitution: CGFloat = 0.94,
        arenaRadius: CGFloat = 184,
        hubRadius: CGFloat = 25,
        swingDuration: Double,
        swingAngleDegrees: CGFloat,
        bladeHalfAngleDegrees: CGFloat = 15,
        bladeLength: CGFloat = 150,
        obstacles: [ArenaObstacle] = []
    ) {
        var arena = GameConfiguration()
        arena.ballRadius = ballRadius
        arena.gravityEnabled = gravity != 0
        arena.gravity = gravity
        arena.zeroGravityLaunchSpeed = zeroGravityBallSpeed
        arena.restitution = restitution
        arena.arenaRadius = arenaRadius
        arena.hubRadius = hubRadius
        arena.swingDuration = swingDuration
        arena.piston = .init(swingDuration: swingDuration)
        arena.swingAngle = swingAngleDegrees * .pi / 180
        arena.bladeHalfAngle = bladeHalfAngleDegrees * .pi / 180
        arena.bladeLength = bladeLength
        self.seconds = seconds
        self.arena = arena
        self.obstacles = obstacles
    }
}

enum PhysicsCategory {
    static let ball: UInt32 = 1
    static let wall: UInt32 = 2
    static let blade: UInt32 = 4
    static let paddle: UInt32 = 8
}
