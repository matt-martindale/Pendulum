import Foundation

final class SurvivalLevel {
    // Set to false to test normal progression. Release builds always use progression.
    #if SURVIVAL_PLAYTEST
    static let playtestEnabled = true
    #else
    static let playtestEnabled = false
    #endif

    // Ranked by survival in 100 random launches per configuration at 60 Hz.
    // Each trial ran until a crush or 59 seconds. Rates use the target time below.
    static let levels: [SurvivalLevel] = [
        // Level 1 · 94% survived
        .pendulum(seconds: 8, swingDuration: 2.5, swingAngleDegrees: 49,
            ballSize: 9, ballSpeed: 160, restitution: 0.82,
            arenaRadius: 180, hubRadius: 30, bladeHalfAngleDegrees: 9, bladeLength: 104),

        // Level 2 · 88% survived
        .piston(seconds: 10, descentTime: 1.5, returnTime: 2.9,
            ballSize: 4, ballSpeed: 260, restitution: 0.65,
            sideLength: 360, headWidth: 27, headThickness: 32, cornerAngle: 55, cornerReach: 24, obstacles: ramps),

        // Level 3 · 78% survived
        .vortex(seconds: 10, sizePercent: 55, speedPercent: 80,
            ballSize: 5, gravity: -18, restitution: 0.9,
            arenaRadius: 166),

        // Level 4 · 72% survived
        .pendulum(seconds: 12, swingDuration: 2.1, swingAngleDegrees: 37,
            ballSize: 9, ballSpeed: 90, restitution: 0.65,
            arenaRadius: 180, hubRadius: 18, bladeHalfAngleDegrees: 12, bladeLength: 112, obstacles: funnel),

        // Level 5 · 69% survived
        .piston(seconds: 15, descentTime: 0.75, returnTime: 3.3,
            ballSize: 4, ballSpeed: 65, restitution: 0.9,
            sideLength: 332, headWidth: 24, headThickness: 18, cornerAngle: 55, cornerReach: 33),

        // Level 6 · 64% survived
        .vortex(seconds: 10, sizePercent: 105, speedPercent: 55,
            ballSize: 8, ballSpeed: 210, restitution: 1,
            arenaRadius: 180, obstacles: rails),

        // Level 7 · 61% survived
        .pendulum(seconds: 16, swingDuration: 1.4, swingAngleDegrees: 48,
            ballSize: 4, ballSpeed: 210, restitution: 1,
            arenaRadius: 180, hubRadius: 30, bladeHalfAngleDegrees: 14, bladeLength: 156),

        // Level 8 · 60% survived
        .piston(seconds: 12, descentTime: 0.65, returnTime: 2.4,
            ballSize: 10, ballSpeed: 260, restitution: 1,
            sideLength: 360, headWidth: 45, headThickness: 35, cornerAngle: 30, cornerReach: 52, obstacles: sides),

        // Level 9 · 58% survived
        .vortex(seconds: 20, sizePercent: 75, speedPercent: 175,
            ballSize: 5, ballSpeed: 65, gravity: -4, restitution: 0.95,
            arenaRadius: 190, obstacles: gate),

        // Level 10 · 57% survived
        .pendulum(seconds: 12, swingDuration: 1.05, swingAngleDegrees: 31,
            ballSize: 5, gravity: -18, restitution: 0.72,
            arenaRadius: 180, hubRadius: 30, bladeHalfAngleDegrees: 18, bladeLength: 162, obstacles: funnel),

        // Level 11 · 56% survived
        .piston(seconds: 20, descentTime: 1.5, returnTime: 2.9,
            ballSize: 9, ballSpeed: 160, restitution: 0.9,
            sideLength: 380, headWidth: 27, headThickness: 32, cornerAngle: 55, cornerReach: 46),

        // Level 12 · 49% survived
        .vortex(seconds: 23, sizePercent: 55, speedPercent: 120,
            ballSize: 6, gravity: -8, restitution: 0.8,
            arenaRadius: 166, obstacles: rails),

        // Level 13 · 54% survived
        .pendulum(seconds: 17, swingDuration: 1.15, swingAngleDegrees: 27,
            ballSize: 6, ballSpeed: 295, restitution: 0.65,
            arenaRadius: 166, hubRadius: 30, bladeHalfAngleDegrees: 17, bladeLength: 128),

        // Level 14 · 52% survived
        .piston(seconds: 16, descentTime: 0.65, returnTime: 2.4,
            ballSize: 9, ballSpeed: 65, restitution: 0.65,
            sideLength: 360, headWidth: 45, headThickness: 35, cornerAngle: 30, cornerReach: 24, obstacles: staggered),

        // Level 15 · 51% survived
        .pendulum(seconds: 9, swingDuration: 1.4, swingAngleDegrees: 48,
            ballSize: 6, gravity: -18, restitution: 0.72,
            arenaRadius: 180, hubRadius: 23, bladeHalfAngleDegrees: 14, bladeLength: 156, obstacles: diamond),

        // Level 16 · 49% survived
        .vortex(seconds: 8, sizePercent: 75, speedPercent: 175,
            ballSize: 8, ballSpeed: 65, restitution: 1,
            arenaRadius: 154, obstacles: gate),

        // Level 17 · 49% survived
        .pendulum(seconds: 15, swingDuration: 1.05, swingAngleDegrees: 31,
            ballSize: 5, gravity: -18, restitution: 1,
            arenaRadius: 166, hubRadius: 23, bladeHalfAngleDegrees: 18, bladeLength: 151),

        // Level 18 · 47% survived
        .piston(seconds: 7, descentTime: 1.1, returnTime: 1.5,
            ballSize: 4, ballSpeed: 210, restitution: 1,
            sideLength: 380, headWidth: 56, headThickness: 22, cornerAngle: 50, cornerReach: 25),

        // Level 19 · 45% survived
        .vortex(seconds: 13, sizePercent: 105, speedPercent: 55,
            ballSize: 4, gravity: -4, restitution: 1,
            arenaRadius: 190, obstacles: rails),

        // Level 20 · 44% survived
        .pendulum(seconds: 18, swingDuration: 1.65, swingAngleDegrees: 27,
            ballSize: 9, ballSpeed: 65, restitution: 0.82,
            arenaRadius: 166, hubRadius: 30, bladeHalfAngleDegrees: 17, bladeLength: 128, obstacles: funnel),

        // Level 21 · 42% survived
        .piston(seconds: 12, descentTime: 0.55, returnTime: 1.2,
            ballSize: 5, gravity: -13, restitution: 1,
            sideLength: 360, headWidth: 34, headThickness: 14, cornerAngle: 38, cornerReach: 24, obstacles: ramps),

        // Level 22 · 41% survived
        .vortex(seconds: 13, sizePercent: 140, speedPercent: 105,
            ballSize: 8, ballSpeed: 260, restitution: 0.82,
            arenaRadius: 190),

        // Level 23 · 34% survived
        .pendulum(seconds: 35, swingDuration: 2.1, swingAngleDegrees: 37,
            ballSize: 4, ballSpeed: 65, restitution: 0.95,
            arenaRadius: 170, hubRadius: 23, bladeHalfAngleDegrees: 12, bladeLength: 112, obstacles: diamondAndPegs),

        // Level 24 · 39% survived
        .piston(seconds: 30, descentTime: 2.2, returnTime: 3.3,
            ballSize: 9, ballSpeed: 125, restitution: 0.96,
            sideLength: 380, headWidth: 24, headThickness: 18, cornerAngle: 55, cornerReach: 33, obstacles: staggered),

        // Level 25 · 38% survived
        .vortex(seconds: 18, sizePercent: 75, speedPercent: 175,
            ballSize: 4, gravity: -8, restitution: 0.9,
            arenaRadius: 166, obstacles: pinwheel),

        // Level 26 · 37% survived
        .pendulum(seconds: 12, swingDuration: 0.85, swingAngleDegrees: 43,
            ballSize: 6, ballSpeed: 295, restitution: 1,
            arenaRadius: 166, hubRadius: 18, bladeHalfAngleDegrees: 8, bladeLength: 142, obstacles: pegs),

        // Level 27 · 36% survived
        .vortex(seconds: 14, sizePercent: 90, speedPercent: 195,
            ballSize: 4, ballSpeed: 210, restitution: 0.65,
            arenaRadius: 190),

        // Level 28 · 35% survived
        .piston(seconds: 16, descentTime: 1.1, returnTime: 1.5,
            ballSize: 10, gravity: -4, restitution: 0.96,
            sideLength: 360, headWidth: 56, headThickness: 22, cornerAngle: 50, cornerReach: 25),

        // Level 29 · 34% survived
        .pendulum(seconds: 14, swingDuration: 1.4, swingAngleDegrees: 48,
            ballSize: 6, ballSpeed: 90, restitution: 1,
            arenaRadius: 166, hubRadius: 30, bladeHalfAngleDegrees: 14, bladeLength: 151, obstacles: funnel),

        // Level 30 · 33% survived
        .vortex(seconds: 18, sizePercent: 75, speedPercent: 175,
            ballSize: 10, ballSpeed: 295, restitution: 0.95,
            arenaRadius: 180, obstacles: pinwheel),

        // Level 31 · 31% survived
        .piston(seconds: 30, descentTime: 0.55, returnTime: 1.2,
            ballSize: 8, ballSpeed: 65, restitution: 0.95,
            sideLength: 360, headWidth: 34, headThickness: 14, cornerAngle: 38, cornerReach: 24, obstacles: ramps),

        // Level 32 · 30% survived
        .vortex(seconds: 18, sizePercent: 125, speedPercent: 145,
            ballSize: 4, ballSpeed: 210, restitution: 0.95,
            arenaRadius: 180),

        // Level 33 · 29% survived
        .pendulum(seconds: 17, swingDuration: 0.85, swingAngleDegrees: 43,
            ballSize: 9, ballSpeed: 160, restitution: 0.82,
            arenaRadius: 166, hubRadius: 23, bladeHalfAngleDegrees: 8, bladeLength: 142, obstacles: pegs),

        // Level 34 · 27% survived
        .piston(seconds: 22, descentTime: 0.65, returnTime: 2.4,
            ballSize: 5, ballSpeed: 295, restitution: 0.95,
            sideLength: 380, headWidth: 45, headThickness: 35, cornerAngle: 30, cornerReach: 52),

        // Level 35
        .vortex(seconds: 16, sizePercent: 90, speedPercent: 195,
            ballSize: 10, ballSpeed: 125, gravity: -8, restitution: 0.65,
            arenaRadius: 190, obstacles: rails),

        // Level 36 · 24% survived
        .pendulum(seconds: 18, swingDuration: 1.05, swingAngleDegrees: 31,
            ballSize: 6, gravity: -8, restitution: 1,
            arenaRadius: 154, hubRadius: 18, bladeHalfAngleDegrees: 18, bladeLength: 139, obstacles: funnel),

        // Level 37 · 23% survived
        .piston(seconds: 33, descentTime: 2.2, returnTime: 3.3,
            ballSize: 4, ballSpeed: 65, restitution: 0.82,
            sideLength: 360, headWidth: 24, headThickness: 18, cornerAngle: 55, cornerReach: 33, obstacles: ramps),

        // Level 38 · 21% survived
        .vortex(seconds: 15, sizePercent: 125, speedPercent: 145,
            ballSize: 6, gravity: -8, restitution: 0.72,
            arenaRadius: 190),

        // Level 39 · 20% survived
        .pendulum(seconds: 20, swingDuration: 1.4, swingAngleDegrees: 48,
            ballSize: 9, ballSpeed: 90, restitution: 0.95,
            arenaRadius: 190, hubRadius: 30, bladeHalfAngleDegrees: 14, bladeLength: 156, obstacles: diamond),

        // Level 40 · 19% survived
        .piston(seconds: 14, descentTime: 1.1, returnTime: 1.5,
            ballSize: 6, gravity: -4, restitution: 0.9,
            sideLength: 360, headWidth: 56, headThickness: 22, cornerAngle: 50, cornerReach: 25),

        // Level 41 · 17% survived
        .vortex(seconds: 25, sizePercent: 105, speedPercent: 55,
            ballSize: 8, ballSpeed: 295, restitution: 0.95,
            arenaRadius: 166, obstacles: gate),

        // Level 42 · 16% survived
        .pendulum(seconds: 22, swingDuration: 0.85, swingAngleDegrees: 43,
            ballSize: 5, gravity: -13, restitution: 0.9,
            arenaRadius: 180, hubRadius: 23, bladeHalfAngleDegrees: 8, bladeLength: 142, obstacles: funnel),

        // Level 43 · 15% survived
        .piston(seconds: 22, descentTime: 0.65, returnTime: 2.4,
            ballSize: 10, ballSpeed: 260, restitution: 1,
            sideLength: 360, headWidth: 45, headThickness: 35, cornerAngle: 30, cornerReach: 24, obstacles: ramps),

        // Level 44 · 13% survived
        .vortex(seconds: 15, sizePercent: 90, speedPercent: 195,
            ballSize: 6, gravity: -18, restitution: 0.9,
            arenaRadius: 180),

        // Level 45 · 12% survived
        .pendulum(seconds: 37, swingDuration: 1.65, swingAngleDegrees: 27,
            ballSize: 4, ballSpeed: 65, restitution: 1,
            arenaRadius: 166, hubRadius: 18, bladeHalfAngleDegrees: 17, bladeLength: 128, obstacles: pegs),

        // Level 46 · 11% survived
        .vortex(seconds: 25, sizePercent: 105, speedPercent: 55,
            ballSize: 8, ballSpeed: 260, restitution: 0.82,
            arenaRadius: 166, obstacles: rails),

        // Level 47 · 9% survived
        .piston(seconds: 30, descentTime: 1.5, returnTime: 2.9,
            ballSize: 4, ballSpeed: 90, restitution: 0.95,
            sideLength: 360, headWidth: 27, headThickness: 32, cornerAngle: 55, cornerReach: 46, obstacles: sides),

        // Level 48 · 8% survived
        .vortex(seconds: 13, sizePercent: 140, speedPercent: 105,
            ballSize: 8, gravity: -18, restitution: 0.8,
            arenaRadius: 180),

        // Level 49 · 7% survived
        .pendulum(seconds: 30, swingDuration: 0.85, swingAngleDegrees: 43,
            ballSize: 10, ballSpeed: 295, restitution: 0.65,
            arenaRadius: 166, hubRadius: 30, bladeHalfAngleDegrees: 8, bladeLength: 142, obstacles: funnel),

        // Level 50 · 6% survived
        .piston(seconds: 18, descentTime: 0.5, returnTime: 1.5,
            ballSize: 10, gravity: -8, restitution: 0.96,
            sideLength: 360, headWidth: 56, headThickness: 22, cornerAngle: 50, cornerReach: 25),

        // Laser challenges follow the original 50 levels to preserve saved progress.
        .laser(seconds: 12, rotation: 65, burst: 0.35, interval: 2.2, ballSpeed: 155),
        .laser(seconds: 15, rotation: 95, burst: 0.45, interval: 1.9, ballSpeed: 185),
        .laser(seconds: 18, rotation: 120, burst: 0.5, interval: 1.7, ballSpeed: 210),
    ]

    // MARK: - Bumper layouts (offsets from arena center in points)

    private static let pegs: [ArenaObstacle] = [
        ArenaObstacle(shape: .circle(radius: 12), offset: CGPoint(x: -66, y: 63)),
        ArenaObstacle(shape: .circle(radius: 12), offset: CGPoint(x: 66, y: 63)),
        ArenaObstacle(shape: .circle(radius: 9), offset: CGPoint(x: 0, y: 115))
    ]

    private static let funnel: [ArenaObstacle] = [
        ArenaObstacle(shape: .rectangle(width: 56, height: 10), offset: CGPoint(x: -61, y: 78), rotationDegrees: -32),
        ArenaObstacle(shape: .rectangle(width: 56, height: 10), offset: CGPoint(x: 61, y: 78), rotationDegrees: 32)
    ]

    private static let diamond: [ArenaObstacle] = [
        ArenaObstacle(shape: .rectangle(width: 34, height: 34), offset: CGPoint(x: 0, y: 76), rotationDegrees: 45)
    ]

    private static let diamondAndPegs: [ArenaObstacle] = diamond + [
        ArenaObstacle(shape: .circle(radius: 12), offset: CGPoint(x: -62, y: 25)),
        ArenaObstacle(shape: .circle(radius: 12), offset: CGPoint(x: 62, y: 25))
    ]

    private static let rails: [ArenaObstacle] = [
        ArenaObstacle(shape: .rectangle(width: 10, height: 67), offset: CGPoint(x: -128, y: 0), rotationDegrees: 18),
        ArenaObstacle(shape: .rectangle(width: 10, height: 67), offset: CGPoint(x: 128, y: 0), rotationDegrees: 18)
    ]

    private static let pinwheel: [ArenaObstacle] = [
        ArenaObstacle(shape: .circle(radius: 12), offset: CGPoint(x: -127, y: 0)),
        ArenaObstacle(shape: .circle(radius: 12), offset: CGPoint(x: 127, y: 0)),
        ArenaObstacle(shape: .circle(radius: 12), offset: CGPoint(x: 0, y: 127)),
        ArenaObstacle(shape: .circle(radius: 10), offset: CGPoint(x: 0, y: -110))
    ]

    private static let gate: [ArenaObstacle] = [
        ArenaObstacle(shape: .circle(radius: 11), offset: CGPoint(x: -117, y: 58)),
        ArenaObstacle(shape: .circle(radius: 14), offset: CGPoint(x: 109, y: -64)),
        ArenaObstacle(shape: .circle(radius: 14), offset: CGPoint(x: -100, y: -77)),
        ArenaObstacle(shape: .circle(radius: 10), offset: CGPoint(x: 82, y: 88))
    ]

    private static let sides: [ArenaObstacle] = [
        ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: -137, y: 35)),
        ArenaObstacle(shape: .circle(radius: 13), offset: CGPoint(x: 137, y: -35))
    ]

    private static let ramps: [ArenaObstacle] = [
        ArenaObstacle(shape: .rectangle(width: 37, height: 10), offset: CGPoint(x: -139, y: -55), rotationDegrees: -38),
        ArenaObstacle(shape: .rectangle(width: 37, height: 10), offset: CGPoint(x: 139, y: -55), rotationDegrees: 38)
    ]

    private static let staggered: [ArenaObstacle] = [
        ArenaObstacle(shape: .circle(radius: 10), offset: CGPoint(x: -138, y: 80)),
        ArenaObstacle(shape: .circle(radius: 10), offset: CGPoint(x: -138, y: -63)),
        ArenaObstacle(shape: .circle(radius: 14), offset: CGPoint(x: 138, y: 10))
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

    static func laser(seconds: TimeInterval, rotation: Double, burst: Double, interval: Double,
                      ballSpeed: CGFloat) -> SurvivalLevel {
        var arena = physics(size: 7, speed: ballSpeed, gravity: 0, restitution: 1)
        arena.laser = LaserSettings(degreesPerSecond: rotation, burst: burst, interval: interval)
        return SurvivalLevel(seconds: seconds, arenaType: .laser, arena: arena, obstacles: [])
    }

    // Size and rotation speed are percentages of the standard Vortex.
    static func vortex(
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
        return SurvivalLevel(seconds: seconds, arenaType: .vortex, arena: arena, obstacles: obstacles)
    }

    static func pendulum(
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
    static func piston(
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
