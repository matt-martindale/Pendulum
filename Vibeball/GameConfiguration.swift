import SwiftUI
import SpriteKit

struct LaserSettings: Codable, Equatable {
    var degreesPerSecond = 160.0
    var burst = 1.0
    var interval = 2.0
}

struct GameConfiguration: Codable, Equatable {
    struct Piston: Codable, Equatable {
        static let descentRange = 0.25...2.0
        static let returnTimeRange = 0.8...3.0
        var descent: Double
        var returnTime: Double
        var widthPercent: CGFloat = 36
        var thickness: CGFloat = 22

        // Preserve the original timing for older saved games.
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
    }

    static let ceilingAngle: CGFloat = 10 * .pi / 180
    var pistonHalfWidth: CGFloat { arenaRadius * piston.widthPercent / 100 }
    var ceilingDrop: CGFloat { max(0, arenaRadius - corners.reach - pistonHalfWidth) * tan(Self.ceilingAngle) }

    // SpriteKit measures upward from the floor. SwiftUI measures downward from the ceiling.
    func pistonOutline(in rect: CGRect, yDown: Bool = false) -> CGPath {
        let scale = rect.width / (2 * arenaRadius)
        let x = corners.reach * scale, y = corners.height * scale
        let drop = ceilingDrop * scale
        let half = pistonHalfWidth * scale
        var points = [CGPoint(x: rect.minX + x, y: rect.minY), CGPoint(x: rect.maxX - x, y: rect.minY)]
        if x > 0 {
            points.append(CGPoint(x: rect.maxX, y: rect.minY + y))
            points.append(CGPoint(x: rect.maxX, y: rect.maxY - y))
        }
        points.append(CGPoint(x: rect.maxX - x, y: rect.maxY))
        if drop > 0 {
            points.append(CGPoint(x: rect.midX + half, y: rect.maxY - drop))
            points.append(CGPoint(x: rect.midX - half, y: rect.maxY - drop))
        }
        points.append(CGPoint(x: rect.minX + x, y: rect.maxY))
        if x > 0 {
            points.append(CGPoint(x: rect.minX, y: rect.maxY - y))
            points.append(CGPoint(x: rect.minX, y: rect.minY + y))
        }
        let path = CGMutablePath()
        let transform = yDown ? CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * rect.midY) : .identity
        path.addLines(between: points, transform: transform)
        path.closeSubpath()
        return path
    }

    var corners = Corners()
    var piston = Piston(swingDuration: 1.5)
    static let spinnerFloorRatio: CGFloat = 0.8
    static let spinnerFloorDepth: CGFloat = 0.07

    func spinnerFloorY(at x: CGFloat) -> CGFloat {
        let halfWidth = arenaRadius * sqrt(1 - Self.spinnerFloorRatio * Self.spinnerFloorRatio)
        let t = min(1, abs(x - Self.center.x) / halfWidth)
        return Self.center.y - arenaRadius * (Self.spinnerFloorRatio + Self.spinnerFloorDepth * (1 - t * t))
    }

    var laser = LaserSettings()
    var spinnerSize = 100.0
    var spinnerSpeed = 100.0
    var arenaRadius: CGFloat = 184
    var ballRadius: CGFloat = 7
    var hubRadius: CGFloat = 25
    var swingDuration: Double = 1.2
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
    static let ballLimit = 650
    var maximumBalls: Int = 400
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

    // Older configurations used the swing timing for both arenas.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        laser = try c.decodeIfPresent(LaserSettings.self, forKey: .laser) ?? LaserSettings()
        spinnerSize = try c.decodeIfPresent(Double.self, forKey: .spinnerSize) ?? 100
        spinnerSpeed = try c.decodeIfPresent(Double.self, forKey: .spinnerSpeed) ?? 100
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
        if laser != LaserSettings() {
            base += "|laser|\(laser.degreesPerSecond)|\(laser.burst)|\(laser.interval)"
        }
        if spinnerSize != 100 || spinnerSpeed != 100 {
            base += "|spinner|\(spinnerSize)|\(spinnerSpeed)"
        }
        if piston != Piston(swingDuration: swingDuration) {
            base += "|piston|\(piston.descent)|\(piston.returnTime)|\(piston.widthPercent)|\(piston.thickness)"
        }
        if corners != Corners() {
            base += "|corners|\(corners.reach)|\(corners.reach == 0 ? 0 : corners.angle)"
        }
        return gravityEnabled ? base : base + "|zeroGravity|" + String(Double(zeroGravityLaunchSpeed))
    }

    static let hexagonNormals: [CGVector] = (0..<6).map { side in
        let angle = CGFloat(side) * .pi / 3
        return CGVector(dx: sin(angle), dy: cos(angle))
    }
    var hexagonApothem: CGFloat { arenaRadius * cos(.pi / 6) }

    static func hexagonPath(in box: CGRect) -> CGPath {
        let radius = min(box.width, box.height) / 2
        let outline = CGMutablePath()
        for index in 0..<6 {
            let angle = CGFloat(index) * .pi / 3
            let point = CGPoint(x: box.midX + radius * cos(angle), y: box.midY + radius * sin(angle))
            if index == 0 { outline.move(to: point) } else { outline.addLine(to: point) }
        }
        outline.closeSubpath()
        return outline
    }

    static let sceneSize = CGSize(width: 400, height: 440)
    static let center = CGPoint(x: 200, y: 220)
    static let palette: [UIColor] = [.systemPink, .systemPurple, .systemCyan, .systemGreen, .systemOrange]
    static let survivorPalette = palette + [.systemYellow]

    static func survivalBallColor(level: Int) -> UIColor {
        // Golden-angle spacing keeps adjacent levels distinct, independent of catalog size.
        let hue = (0.97 + CGFloat(level - 1) * 0.38196601125).truncatingRemainder(dividingBy: 1)
        let saturation: CGFloat = level.isMultiple(of: 2) ? 0.62 : 0.82
        return UIColor(hue: hue, saturation: saturation, brightness: 1, alpha: 1)
    }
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

enum PhysicsCategory {
    static let ball: UInt32 = 1
    static let wall: UInt32 = 2
    static let blade: UInt32 = 4
    static let paddle: UInt32 = 8
}

// All coordinates are relative to the arena center, like ArenaObstacle.offset.
struct InfectionShelters {
    static let outerRadius: CGFloat = 30
    static let innerRadius: CGFloat = 26
    let centers: [CGPoint]

    init(count: Int) {
        centers = (0..<count).map { index in
            let angle = CGFloat.pi / 6 + 2 * .pi * CGFloat(index) / CGFloat(count)
            return CGPoint(x: 96 * cos(angle), y: 96 * sin(angle))
        }
    }

    var walls: [ArenaObstacle] {
        centers.flatMap { center -> [ArenaObstacle] in
            // Leave the side facing the arena wall open.
            let direction = atan2(center.y, center.x)
            func vertex(_ index: Int, _ radius: CGFloat) -> CGPoint {
                let angle = direction + (CGFloat(index) + 0.5) * .pi / 3
                return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
            }
            return (0..<5).map { i in
                let points = [vertex(i, Self.outerRadius), vertex(i + 1, Self.outerRadius),
                              vertex(i + 1, Self.innerRadius), vertex(i, Self.innerRadius)]
                return ArenaObstacle(shape: .polygon(vertices: points), offset: center)
            }
        }
    }

    func outside(_ point: CGPoint, clearance: CGFloat) -> Bool {
        centers.allSatisfy { hypot(point.x - $0.x, point.y - $0.y) > Self.outerRadius + clearance }
    }

    func startingOffsets(for settings: InfectionSettings) -> [CGPoint] {
        // Eight hexagonal rings fit both arenas. Reserve the origin for the launch.
        // At maximum density even six shelters leave 144 outside slots plus six inside.
        let pitch: CGFloat = 20.5
        var available: [CGPoint] = []
        for row in -8...8 {
            for column in -8...8 where abs(column + row) <= 8 && (column != 0 || row != 0) {
                let point = CGPoint(x: pitch * (CGFloat(column) + CGFloat(row) / 2),
                                    y: pitch * CGFloat(row) * sqrt(3) / 2)
                if outside(point, clearance: settings.radius + 0.5) { available.append(point) }
            }
        }
        // Spread occupied slots over the board even for sparse rounds.
        let sheltered = centers.prefix(settings.uninfected / 2)
        let remaining = settings.uninfected - sheltered.count
        var offsets = Array(sheltered)
        for index in 0..<remaining {
            offsets.append(available[(2 * index + 1) * available.count / (2 * remaining)])
        }
        return offsets
    }
}
