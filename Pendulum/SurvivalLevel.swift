import Foundation

final class SurvivalLevel {
    // Set to false to test normal progression. Release builds always use progression.
    #if SURVIVAL_PLAYTEST
    static let playtestEnabled = false
    #else
    static let playtestEnabled = false
    #endif

    // Edit this list in play order. The first entry is Level 1.
    // Override any defaults below, e.g. .piston(seconds: 30, descentTime: 0.6,
    // returnTime: 1.2, ballSize: 8, ballSpeed: 150, headWidth: 45).
    static let levels: [SurvivalLevel] = [
        .pendulum(seconds: 10, swingDuration: 1, swingAngleDegrees: 35),
        .piston(seconds: 15, descentTime: 0.65, returnTime: 1.2),
        .pendulum(seconds: 25, swingDuration: 1.2, swingAngleDegrees: 35, bladeLength: 155),
        .spinner(seconds: 25, sizePercent: 100, speedPercent: 100),
        .piston(seconds: 25, descentTime: 0.78, returnTime: 1.44),
        .pendulum(seconds: 10, swingDuration: 1, swingAngleDegrees: 38, bladeLength: 155),
        .piston(seconds: 10, descentTime: 0.65, returnTime: 1.2),
        .pendulum(
            seconds: 35,
            swingDuration: 0.9,
            swingAngleDegrees: 40,
            bladeLength: 160,
            obstacles: [
                ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: -64, y: 58)),
                ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: 64, y: 58))
            ]
        ),
        .piston(seconds: 35, descentTime: 0.585, returnTime: 1.08),
        .pendulum(
            seconds: 45,
            swingDuration: 0.8,
            swingAngleDegrees: 42,
            bladeLength: 165,
            obstacles: [
                ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: -64, y: 58)),
                ArenaObstacle(
                    shape: .rectangle(width: 40, height: 12),
                    offset: CGPoint(x: 63, y: 80),
                    rotationDegrees: 28
                )
            ]
        ),
        .piston(seconds: 45, descentTime: 0.52, returnTime: 0.96),
    ]

    let seconds: TimeInterval
    let arenaType: GameModel.Arena
    let arena: GameConfiguration
    let obstacles: [ArenaObstacle]

    private init(seconds: TimeInterval, arenaType: GameModel.Arena, arena: GameConfiguration, obstacles: [ArenaObstacle]) {
        self.seconds = seconds
        self.arenaType = arenaType
        self.arena = arena
        self.obstacles = obstacles
    }

    // MARK: - Level defaults

    // Ball speed applies with gravity off. Negative gravity pulls down.
    private static func physics(size: CGFloat, speed: CGFloat, gravity: CGFloat, restitution: CGFloat) -> GameConfiguration {
        var arena = GameConfiguration()
        arena.ballRadius = size
        arena.gravityEnabled = gravity != 0
        arena.gravity = gravity
        arena.zeroGravityLaunchSpeed = speed
        arena.restitution = restitution
        return arena
    }

    // Size and rotation speed are percentages of the standard Spinning S.
    private static func spinner(
        seconds: TimeInterval,
        sizePercent: Double = 100,
        speedPercent: Double = 100,
        ballSize: CGFloat = 7,
        ballSpeed: CGFloat = 120,
        gravity: CGFloat = 0,
        restitution: CGFloat = 0.94,
        arenaRadius: CGFloat = 184,
        obstacles: [ArenaObstacle] = []
    ) -> SurvivalLevel {
        var arena = physics(size: ballSize, speed: ballSpeed, gravity: gravity, restitution: restitution)
        arena.arenaRadius = arenaRadius
        arena.spinnerSize = sizePercent
        arena.spinnerSpeed = speedPercent
        return SurvivalLevel(seconds: seconds, arenaType: .spinner, arena: arena, obstacles: obstacles)
    }

    private static func pendulum(
        seconds: TimeInterval,
        swingDuration: TimeInterval,
        swingAngleDegrees: CGFloat,
        ballSize: CGFloat = 7,
        ballSpeed: CGFloat = 120,
        gravity: CGFloat = 0,
        restitution: CGFloat = 0.94,
        arenaRadius: CGFloat = 184,
        hubRadius: CGFloat = 25,
        bladeHalfAngleDegrees: CGFloat = 15,
        bladeLength: CGFloat = 150,
        obstacles: [ArenaObstacle] = []
    ) -> SurvivalLevel {
        var arena = physics(size: ballSize, speed: ballSpeed, gravity: gravity, restitution: restitution)
        arena.arenaRadius = arenaRadius
        arena.hubRadius = hubRadius
        arena.swingDuration = swingDuration
        arena.swingAngle = swingAngleDegrees * .pi / 180
        arena.bladeHalfAngle = bladeHalfAngleDegrees * .pi / 180
        arena.bladeLength = bladeLength
        return SurvivalLevel(seconds: seconds, arenaType: .round, arena: arena, obstacles: obstacles)
    }

    // Head width is a percentage. Keep obstacles outside the head’s path.
    private static func piston(
        seconds: TimeInterval,
        descentTime: TimeInterval,
        returnTime: TimeInterval,
        ballSize: CGFloat = 7,
        ballSpeed: CGFloat = 120,
        gravity: CGFloat = 0,
        restitution: CGFloat = 0.94,
        sideLength: CGFloat = 368,
        headWidth: CGFloat = 36,
        headThickness: CGFloat = 22,
        cornerAngle: CGFloat = 45,
        cornerReach: CGFloat = 28,
        obstacles: [ArenaObstacle] = []
    ) -> SurvivalLevel {
        var arena = physics(size: ballSize, speed: ballSpeed, gravity: gravity, restitution: restitution)
        arena.arenaRadius = sideLength / 2
        arena.piston.descent = descentTime
        arena.piston.returnTime = returnTime
        arena.piston.widthPercent = headWidth
        arena.piston.thickness = headThickness
        arena.corners = .init(angle: cornerAngle, reach: cornerReach)
        return SurvivalLevel(seconds: seconds, arenaType: .piston, arena: arena, obstacles: obstacles)
    }
}
