import SpriteKit
#if canImport(UIKit)
import UIKit
#endif
import AVFoundation
import QuartzCore
import os

typealias C = GameConfiguration

#if !SURVIVAL_BENCHMARK
private final class BallTrail {
    private static let mask: SKTexture = {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { renderer in
            let colors = [UIColor.white.cgColor, UIColor.clear.cgColor] as CFArray
            let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil)!
            let center = CGPoint(x: 12, y: 12)
            renderer.cgContext.drawRadialGradient(fade, startCenter: center, startRadius: 3,
                endCenter: center, endRadius: 12, options: .drawsBeforeStartLocation)
        }
        return SKTexture(image: image)
    }()

    private weak var ball: SKSpriteNode?
    private let color: UIColor
    private var history: [(point: CGPoint, time: TimeInterval)] = []
    private var dots: [SKSpriteNode] = []
    private var visibleCount = 0

    init(ball: SKSpriteNode, color: UIColor) {
        self.ball = ball
        self.color = color
        history.reserveCapacity(24)
    }

    func reset() {
        history.removeAll(keepingCapacity: true)
        for dot in dots { dot.isHidden = true }
        visibleCount = 0
    }

    func update(radius: CGFloat, time: TimeInterval, intensity: CGFloat) {
        guard let ball else { return }
        let lifetime = 0.17 * Double(intensity)
        let origin = ball.position
        // Keep one sample beyond the cutoff for interpolation at low frame rates.
        while history.count >= 24 || (history.count > 1 && history[1].time < time - lifetime) {
            history.removeFirst()
        }

        // Walk backward along the recorded path, spacing dots by distance, not frames.
        let reach = radius * 7 * intensity
        let spacing = radius * (0.5 + 0.5 * (1 - intensity))
        var distance = radius * 0.7
        var traveled: CGFloat = 0
        var newer = (point: origin, time: time)
        var used = 0
        path: for older in history.reversed() {
            let dx = older.point.x - newer.point.x, dy = older.point.y - newer.point.y
            let length = hypot(dx, dy)
            while distance <= traveled + length {
                let t = (distance - traveled) / length
                let age = time - (newer.time + (older.time - newer.time) * t)
                let fade = 1 - max(distance / reach, CGFloat(age / lifetime))
                guard fade > 0 else { break path }
                if used == dots.count {
                    let dot = SKSpriteNode(texture: Self.mask)
                    dot.color = color
                    dot.colorBlendFactor = 1
                    dot.zPosition = -0.5
                    ball.addChild(dot)
                    dots.append(dot)
                }
                let dot = dots[used]
                dot.isHidden = false
                dot.position = CGPoint(x: newer.point.x + dx * t - origin.x, y: newer.point.y + dy * t - origin.y)
                let diameter = radius * (1.1 + 1.2 * fade)
                dot.size = CGSize(width: diameter, height: diameter)
                dot.alpha = 0.37 * intensity * fade
                used += 1
                distance += spacing
            }
            traveled += length
            newer = older
        }
        if used < visibleCount {
            for i in used..<visibleCount { dots[i].isHidden = true }
        }
        visibleCount = used
        history.append((origin, time))
    }
}
#endif

final class ArenaScene: SKScene, SKPhysicsContactDelegate {
    private weak var model: GameModel?
    private var config: GameConfiguration
    private var laser: RotatingLaser?
    private var crusher: SpinningCrusher?
    private struct LandingStreak {
        let anchorX: CGFloat
        var count = 1
        var airborne = false
    }
    private weak var floorBody: SKPhysicsBody?
    private var floorContacts: Set<Int> = []
    private var landings: [Int: LandingStreak] = [:]
    private let bounceTolerance: CGFloat = 12
    private var lowBounces: [Int: (since: TimeInterval, anchorX: CGFloat)] = [:]
    private var beforePhysics: [Int: CGPoint] = [:]
    private var border: NoteBorder?
    private let arenaLayer = SKNode()
    private let arenaType: GameModel.Arena
    private let obstacles: [ArenaObstacle]
    private let shelters: InfectionShelters
    private var obstaclePlacementMasks: [CGPath] = []
    private let blade = SKShapeNode()
    private let hubFace = SKNode()
    private let pistonHead = SKShapeNode()
    private let pistonRod = SKSpriteNode(color: C.outline, size: .zero)
    private var pistonThickness: CGFloat { config.piston.thickness }
    private let pistonTopHold: TimeInterval = 0.35
    private var pistonCanCrush = false
    private var pistonRiders: Set<Int> = []
    private var square: CGRect {
        let radius = config.arenaRadius
        return CGRect(x: C.center.x - radius, y: C.center.y - radius, width: 2 * radius, height: 2 * radius)
    }
    private var pistonHalfWidth: CGFloat { config.pistonHalfWidth }
    private var pistonCeiling: CGFloat { square.maxY - config.ceilingDrop }
    private var raisedFace: CGFloat { pistonCeiling - pistonThickness }
    private var pistonTravel: CGFloat { raisedFace - square.minY }
    private let particleLayer = SKNode()
    private let launchGuide = SKShapeNode()
    #if SURVIVAL_BENCHMARK
    private var simulationTime: TimeInterval = 0
    #else
    private var launchTouch: UITouch?
    #endif
    private let launchDeadZone: CGFloat = 6
    private var balls: [Int: SKSpriteNode] = [:]
    private var warBoard: ColorWarsBoard?
    private let brickTapAudio = GameSoundPlayer(resource: "BrickTap", volume: 0.12)
    private let brickAudio = GameSoundPlayer(resource: "BrickBreak", volume: 0.30)
    private let targetAudio = GameSoundPlayer(resource: "TargetBreak", volume: 0.52)
    private weak var aimedWarBall: SKPhysicsBody?
    private static let warTextures = Dictionary(uniqueKeysWithValues: WarTeam.allCases.map {
        ($0, makeBallTexture(color: $0.color))
    })
    private var waves: [Shockwave] = []
    private var chainSeed: Int?
    private var chainContact: Int?
    private static let chainTexture = makeBallTexture(color: .systemOrange)
    private var chainTones: [GameSoundPlayer] = []
    private let chainBass = GameSoundPlayer(resource: "note", volume: 0.65)
    private var infection = InfectionRun()
    private var lastInfectionTime = -Double.infinity
    private var infectionPitch = 0
    private let infectionSounds = ["InfectionLow", "Infection", "InfectionHigh"].map {
        GameSoundPlayer(resource: $0, volume: 0.36)
    }
    private var zombieSounds: [GameSoundPlayer] = []
    private var nextZombieTime: TimeInterval = 0
    private static let contagiousColor = UIColor(red: 0.26, green: 1, blue: 0.34, alpha: 1)
    private static let whiteTexture = makeBallTexture(color: .white)
    private static let contagiousTexture = makeBallTexture(color: contagiousColor)
    private static let neutralTexture = makeBallTexture(color: InfectionSettings.neutralColor, muted: true)
    #if !SURVIVAL_BENCHMARK
    private var trails: [Int: BallTrail] = [:]
    #endif
    private var nextID = 0
    private var clock: Double = 0
    private let impactHoldDuration: TimeInterval = 0.25
    private var elapsed: Double = 0
    // Record time is independent of the clamped animation timestep.
    private var accumulatedActiveTime: TimeInterval = 0
    private var activeRunStart: TimeInterval?
    private var lastHapticPreparation: TimeInterval = -.infinity
    private var resourcesReady = false
    private let squishAction = SKAction.sequence([
        .group([.scaleX(to: 0.15, duration: 0.08), .fadeOut(withDuration: 0.08)]),
        .removeFromParent()
    ])
    #if DEBUG
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Vibeball", category: "FrameTiming")
    private var lastStallLog: TimeInterval = -.infinity
    private var frameStart: TimeInterval = 0
    #endif
    private var lastTime: Double?
    private var firstCrush: Double?
    private var lastPublish: Double = 0
    private var lastFeedback: Double = -10
    private var preparedBall: SKSpriteNode?
    private var levelTexture: (level: Int, texture: SKTexture)?
    private var firstBallTexture: SKTexture {
        guard let model, model.mode == .survival else { return Self.ballTextures[0] }
        let level = model.survivalLevel
        if let levelTexture, levelTexture.level == level { return levelTexture.texture }
        let texture = Self.makeBallTexture(color: C.survivalBallColor(level: level))
        levelTexture = (level, texture)
        return texture
    }
    private static let ballTextures = C.survivorPalette.map { makeBallTexture(color: $0) }
    private let preparation = DispatchGroup()
    private var audioReady = false
    private var soundEnabled: Bool { audioReady && model?.sound == true }
    private var firstFrameComplete = false
    private let crushAudio = GameSoundPlayer(resource: "pop", volume: 0.22, maximumPops: 24)
    private let hammerAudio = GameSoundPlayer(resource: "soft-hammer-thud", volume: 0.30)
    private let humAudio = GameSoundPlayer(resource: "electric-hum", volume: 0.3)
    private let whooshAudio = GameSoundPlayer(resource: "whoosh", volume: 0.22)
    private var lastWhooshImpact: Int?
    private var bladeAngle: CGFloat = 0
    private var closingSide: CGFloat = 0
    private var pinchWallNormal = CGVector.zero
    private var pinchBladeNormal = CGVector.zero
    private var previousPinchBladeNormal = CGVector.zero
    private var pinchGapIsNarrow = false
    private var pending: Set<Int> = []
    #if !SURVIVAL_BENCHMARK
    private lazy var feedback = UIImpactFeedbackGenerator(style: .soft)
    #endif
    private var configured = false
    private var active = true
    init(model: GameModel) {
        self.model = model
        self.config = model.arenaConfiguration
        self.arenaType = model.arenaType
        if model.arenaType == .laser { laser = RotatingLaser(radius: model.arenaConfiguration.arenaRadius) }
        self.obstacles = model.arenaObstacles
        shelters = InfectionShelters(count: model.mode == .infection ? model.infectionSettings.safehouses : 0)
        super.init(size: C.sceneSize)
        scaleMode = .aspectFit
        backgroundColor = C.background
    }
    required init?(coder: NSCoder) { fatalError("Use init(model:)") }
    override func didMove(to view: SKView) {
        guard !configured else { return }; configured = true
        // Load in parallel with scene attachment, even when playback is muted.
        let audio = DispatchGroup()
        preparation.enter()
        let textures: [SKTexture] = switch model?.mode {
        case .colorWars: Array(Self.warTextures.values)
        case .shockwave: [Self.whiteTexture, Self.chainTexture]
        case .infection: [Self.whiteTexture, Self.contagiousTexture, Self.neutralTexture]
        case .survival: [firstBallTexture]
        default: Self.ballTextures
        }
        SKTexture.preload(textures) { [preparation] in preparation.leave() }
        if model?.mode == .shockwave {
            for index in 0..<24 {
                let tone = GameSoundPlayer(resource: "note", volume: 0.22)
                tone.prepareNote(index: index, decay: 26, in: audio)
                chainTones.append(tone)
            }
            chainBass.prepareNote(index: -16, decay: 9, drop: 150, in: audio)
        } else if model?.mode == .colorWars {
            brickTapAudio.prepare(in: audio)
            brickAudio.prepare(in: audio)
            targetAudio.prepare(in: audio)
        } else if let laser {
            laser.prepare(config.laser, in: audio)
            crushAudio.prepare(in: audio)
            if let model, model.mode == .notes {
                border = NoteBorder(arena: arenaType, box: square, count: model.noteCount, group: audio)
            }
        } else if let model, model.mode == .notes {
            crusher = SpinningCrusher(center: C.center, scale: CGFloat(model.noteSettings.sizePercent / 100), baseGlow: 5)
            updateCrusherSpeed(model.noteSettings.speedPercent)
            crushAudio.prepare(in: audio)
            border = NoteBorder(arena: arenaType, box: square, count: model.noteCount, group: audio)
        } else if arenaType == .vortex {
            crusher = SpinningCrusher(center: C.center, scale: CGFloat(config.spinnerSize / 100))
            updateCrusherSpeed(config.spinnerSpeed)
            humAudio.prepareAmbient(in: audio)
            crushAudio.prepare(in: audio)
        } else {
            for sound in [crushAudio, hammerAudio, whooshAudio] { sound.prepare(in: audio) }
        }
        if model?.mode == .infection {
            for sound in infectionSounds { sound.prepare(in: audio) }
            zombieSounds = (1...5).map { GameSoundPlayer(resource: "Zombie\($0)", volume: 0.35) }
            for sound in zombieSounds { sound.prepare(in: audio) }
        }
        // Audio is optional. A stalled or failed player must never block the arena.
        audio.notify(queue: .main) { [weak self] in
            guard let self else { return }
            if !chainTones.isEmpty {
                audioReady = chainTones.contains { $0.isPrepared } || chainBass.isPrepared
                return
            }
            if warBoard != nil {
                audioReady = brickTapAudio.isPrepared || brickAudio.isPrepared || targetAudio.isPrepared
                return
            }
            if laser != nil {
                audioReady = true
                return
            }
            let effectsReady = border?.ready ?? (arenaType == .vortex ? humAudio.isPrepared : (hammerAudio.isPrepared && whooshAudio.isPrepared))
            audioReady = crushAudio.isPrepared && effectsReady
            if audioReady { updateHum() }
        }
        installArena()
    }
    private func installArena() {
        physicsWorld.gravity = CGVector(dx: 0, dy: config.effectiveGravity)
        physicsWorld.contactDelegate = self
        addChild(arenaLayer)
        if let model, model.mode == .colorWars {
            let board = ColorWarsBoard(bounds: square, settings: model.warSettings)
            warBoard = board
            arenaLayer.addChild(board.layer)
        } else if let border {
            arenaLayer.addChild(border.node)
            if let crusher { arenaLayer.addChild(crusher.node) }
        } else if arenaType == .piston {
            setupPistonArena()
        } else {
            setupArena()
        }
        if let laser { arenaLayer.addChild(laser.node) }
        setupObstacles()
        particleLayer.zPosition = 5
        addChild(particleLayer)
        launchGuide.zPosition = 6
        launchGuide.lineWidth = 2
        launchGuide.isHidden = true
        addChild(launchGuide)
        prepareBalls()
    }
    override func didFinishUpdate() {
        #if !SURVIVAL_BENCHMARK
        if model?.phase == .running, !trails.isEmpty {
            let intensity = max(0.25, 1 / (1 + CGFloat(balls.count - 1) / 31))
            for trail in trails.values {
                trail.update(radius: config.ballRadius, time: elapsed, intensity: intensity)
            }
        }
        #endif
        // SpriteKit has now stepped the configured physics world at least once.
        guard !firstFrameComplete else { return }
        firstFrameComplete = true
        preparation.notify(queue: .main) { [weak self] in self?.finishPreparing() }
    }
    private func finishPreparing() {
        guard view != nil, let model, model.arenaType == arenaType,
              model.arenaConfiguration == config, model.arenaObstacles == obstacles else { return }
        prepareHaptics()
        resourcesReady = true
        model.resourcesReady = true
    }
    private func prepareHaptics() {
        guard model?.haptics == true else { return }
        #if !SURVIVAL_BENCHMARK
        feedback.prepare()
        #endif
        lastHapticPreparation = CACurrentMediaTime()
    }
    private func runTime(at now: TimeInterval = CACurrentMediaTime()) -> TimeInterval {
        #if SURVIVAL_BENCHMARK
        return simulationTime
        #else
        return accumulatedActiveTime + (activeRunStart.map { max(0, now - $0) } ?? 0)
        #endif
    }
    private func polar(_ angle: CGFloat, _ length: CGFloat) -> CGPoint {
        CGPoint(x: config.pivot.x + sin(angle)*length, y: config.pivot.y + cos(angle)*length)
    }
    private func path(_ points: [CGPoint]) -> CGPath {
        let p = CGMutablePath(); p.addLines(between: points); p.closeSubpath(); return p
    }
    private func setupPistonArena() {
        let bounds = square
        let outline = config.pistonOutline(in: bounds)
        let frame = SKShapeNode(path: outline)
        frame.fillColor = UIColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1)
        frame.strokeColor = C.outline
        frame.lineWidth = 2
        frame.glowWidth = 2
        frame.zPosition = -3
        let wall = SKPhysicsBody(edgeLoopFrom: outline)
        wall.categoryBitMask = PhysicsCategory.wall
        wall.restitution = 1
        wall.friction = 0
        wall.contactTestBitMask = PhysicsCategory.ball
        floorBody = wall
        frame.physicsBody = wall
        arenaLayer.addChild(frame)

        let headSize = CGSize(width: pistonHalfWidth * 2, height: pistonThickness)
        let headBounds = CGRect(x: -pistonHalfWidth, y: 0, width: headSize.width, height: headSize.height)
        pistonHead.path = CGPath(rect: headBounds, transform: nil)
        pistonHead.fillColor = C.background
        pistonHead.strokeColor = C.outline
        pistonHead.lineWidth = 2
        pistonHead.zPosition = 2
        pistonHead.physicsBody = SKPhysicsBody(rectangleOf: headSize, center: CGPoint(x: 0, y: pistonThickness / 2))
        pistonHead.physicsBody?.isDynamic = false
        pistonHead.physicsBody?.categoryBitMask = PhysicsCategory.blade
        pistonHead.physicsBody?.collisionBitMask = PhysicsCategory.ball
        pistonHead.physicsBody?.restitution = 1
        pistonHead.physicsBody?.friction = 0
        pistonRod.anchorPoint = CGPoint(x: 0.5, y: 0)
        pistonRod.zPosition = 0
        pistonRod.alpha = 0.55
        arenaLayer.addChild(pistonRod)
        arenaLayer.addChild(pistonHead)
        positionPiston(face: raisedFace)
    }
    private func positionPiston(face: CGFloat) {
        pistonHead.position = CGPoint(x: C.center.x, y: face)
        let rodBase = face + pistonThickness
        pistonRod.position = CGPoint(x: C.center.x, y: rodBase)
        pistonRod.size = CGSize(width: 15, height: max(0, pistonCeiling - rodBase))
    }
    private func setupSpinnerFloor() {
        let radius = config.arenaRadius
        let halfAngle = acos(C.spinnerFloorRatio)
        let halfWidth = radius * sin(halfAngle)
        let cap = CGMutablePath()
        cap.addArc(center: C.center, radius: radius, startAngle: -.pi / 2 - halfAngle,
                   endAngle: -.pi / 2 + halfAngle, clockwise: false)
        // The visible surface and the collision chain share the same shallow parabola.
        let surface = CGMutablePath()
        for i in 0...32 {
            let x = C.center.x + halfWidth * (1 - CGFloat(i) / 16)
            let point = CGPoint(x: x, y: config.spinnerFloorY(at: x))
            if i == 0 { surface.move(to: point) } else { surface.addLine(to: point) }
            cap.addLine(to: point)
        }
        cap.closeSubpath()
        let platform = SKShapeNode(path: cap)
        platform.fillColor = C.outline.withAlphaComponent(0.16)
        platform.strokeColor = C.outline
        platform.lineWidth = 2
        platform.zPosition = -2
        let edge = SKPhysicsBody(edgeChainFrom: surface)
        edge.categoryBitMask = PhysicsCategory.wall
        edge.restitution = 1
        edge.friction = 0
        edge.contactTestBitMask = PhysicsCategory.ball
        floorBody = edge
        platform.physicsBody = edge
        arenaLayer.addChild(platform)
    }

    private func setupArena() {
        let bounds = square.offsetBy(dx: -C.center.x, dy: -C.center.y)
        let outline = arenaType == .hexagon ? C.hexagonPath(in: bounds) : CGPath(ellipseIn: bounds, transform: nil)
        let ring = SKShapeNode(path: outline)
        ring.position = C.center; ring.strokeColor = C.outline; ring.lineWidth = 2; ring.glowWidth = 2
        ring.fillColor = UIColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1)
        ring.zPosition = -3
        ring.physicsBody = SKPhysicsBody(edgeLoopFrom: outline)
        ring.physicsBody?.categoryBitMask = PhysicsCategory.wall; ring.physicsBody?.restitution = 1; ring.physicsBody?.friction = 0
        arenaLayer.addChild(ring)
        if laser != nil || model?.mode == .infection || model?.mode == .shockwave { return }
        if arenaType == .vortex, let crusher {
            setupSpinnerFloor()
            arenaLayer.addChild(crusher.node)
            return
        }
        // The inner face of each stationary paddle lies on the ray that the blade edge reaches at its endpoint.
        for side: CGFloat in [-1, 1] {
            let a = side * (config.swingAngle + config.bladeHalfAngle)
            let dx = sin(a), dy = cos(a)
            let ox = config.pivot.x-C.center.x, oy = config.pivot.y-C.center.y
            let dot = ox*dx+oy*dy
            let length = -dot + sqrt(dot*dot + config.arenaRadius*config.arenaRadius-ox*ox-oy*oy)
            let end = polar(a,length)
            let startAngle = atan2(end.y-C.center.y,end.x-C.center.x)
            let bottomAngle: CGFloat = side < 0 && startAngle > 0 ? 3 * .pi / 2 : -.pi/2
            var points = [config.pivot,end]
            for j in 1...32 {
                let t = CGFloat(j)/32
                let theta = startAngle + (bottomAngle-startAngle)*t
                points.append(CGPoint(x:C.center.x+cos(theta)*config.arenaRadius,y:C.center.y+sin(theta)*config.arenaRadius))
            }
            let paddle = SKShapeNode(path: path(points)); paddle.fillColor = C.background; paddle.strokeColor = C.outline; paddle.lineWidth = 1.5; paddle.zPosition = -1
            // Edge bodies avoid convex-polygon limitations of the curved decorative region.
            let edge = CGMutablePath(); edge.move(to: config.pivot); edge.addLine(to: end)
            paddle.physicsBody = SKPhysicsBody(edgeChainFrom: edge); paddle.physicsBody?.categoryBitMask = PhysicsCategory.paddle; paddle.physicsBody?.restitution = 1; paddle.physicsBody?.friction = 0
            arenaLayer.addChild(paddle)
        }
        let local = [CGPoint.zero, CGPoint(x:-sin(config.bladeHalfAngle)*config.bladeLength,y:cos(config.bladeHalfAngle)*config.bladeLength), CGPoint(x:sin(config.bladeHalfAngle)*config.bladeLength,y:cos(config.bladeHalfAngle)*config.bladeLength)]
        blade.path = path(local); blade.position = config.pivot; blade.strokeColor = C.outline; blade.fillColor = C.background; blade.lineWidth = 1.5; blade.zPosition = 2
        blade.physicsBody = SKPhysicsBody(polygonFrom: path(local)); blade.physicsBody?.isDynamic = false; blade.physicsBody?.categoryBitMask = PhysicsCategory.blade; blade.physicsBody?.restitution = 1; blade.physicsBody?.friction = 0
        arenaLayer.addChild(blade)
        let hub = SKShapeNode(circleOfRadius: config.hubRadius); hub.position = config.pivot; hub.fillColor = C.background; hub.strokeColor = C.outline; hub.lineWidth = 1.5; hub.zPosition = 3
        hub.physicsBody = SKPhysicsBody(circleOfRadius: config.hubRadius); hub.physicsBody?.isDynamic = false; hub.physicsBody?.categoryBitMask = PhysicsCategory.wall; hub.physicsBody?.restitution = 1
        arenaLayer.addChild(hub)
        setupHubFace(radius: config.hubRadius)
    }

    private func setupHubFace(radius: CGFloat) {
        // The blade owns the rotating details. The circular collider stays fixed.
        if hubFace.parent == nil { blade.addChild(hubFace) }
        hubFace.removeAllChildren()
        hubFace.zPosition = 1.2
        hubFace.setScale(radius / 25)

        let track = SKShapeNode(circleOfRadius: 17)
        track.strokeColor = C.outline.withAlphaComponent(0.32)
        track.lineWidth = 1.5
        hubFace.addChild(track)

        let axle = SKShapeNode(circleOfRadius: 7)
        axle.strokeColor = C.outline.withAlphaComponent(0.75)
        axle.fillColor = C.outline.withAlphaComponent(0.16)
        axle.lineWidth = 1.5
        hubFace.addChild(axle)

        for turn in 1...3 {
            let angle = CGFloat(turn) * .pi / 2
            let bolt = SKShapeNode(circleOfRadius: 2.4)
            bolt.position = CGPoint(x: 17 * sin(angle), y: 17 * cos(angle))
            bolt.fillColor = C.outline
            bolt.strokeColor = C.background
            bolt.zPosition = 0.1
            hubFace.addChild(bolt)
        }

        let marker = SKShapeNode(rectOf: CGSize(width: 5, height: 12), cornerRadius: 2.5)
        marker.position.y = 16
        marker.fillColor = .systemPink
        marker.strokeColor = .clear
        marker.zPosition = 0.1
        hubFace.addChild(marker)
    }

    private func setupObstacles() {
        for obstacle in obstacles {
            let outline: CGPath
            let body: SKPhysicsBody
            switch obstacle.shape {
            case let .circle(radius):
                guard radius > 0 else { continue }
                let bounds = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
                outline = CGPath(ellipseIn: bounds, transform: nil)
                body = SKPhysicsBody(circleOfRadius: radius)
            case let .rectangle(width, height):
                guard width > 0, height > 0 else { continue }
                outline = CGPath(rect: CGRect(x: -width / 2, y: -height / 2, width: width, height: height), transform: nil)
                body = SKPhysicsBody(rectangleOf: CGSize(width: width, height: height))
            case let .polygon(vertices):
                guard vertices.count >= 3 else { continue }
                outline = path(vertices)
                body = SKPhysicsBody(polygonFrom: outline)
            }

            let node = SKShapeNode(path: outline)
            node.position = CGPoint(x: C.center.x + obstacle.offset.x, y: C.center.y + obstacle.offset.y)
            node.zRotation = obstacle.rotationDegrees * .pi / 180
            if !shelters.centers.isEmpty {
                node.name = "safehouseWall"
                node.fillColor = .systemTeal
                node.strokeColor = .systemCyan
                node.lineWidth = 0.75
                node.glowWidth = 1.5
            } else {
                node.fillColor = C.background
                node.strokeColor = C.outline
                node.lineWidth = 1.5
            }
            body.isDynamic = false
            body.categoryBitMask = PhysicsCategory.wall
            body.restitution = 1
            body.friction = 0
            node.physicsBody = body
            addChild(node)

            var transform = CGAffineTransform(translationX: node.position.x, y: node.position.y)
                .rotated(by: node.zRotation)
            if let placedPath = outline.copy(using: &transform) {
                obstaclePlacementMasks.append(placedPath)
                obstaclePlacementMasks.append(placedPath.copy(strokingWithWidth: config.ballRadius * 2,
                                                               lineCap: .round, lineJoin: .round, miterLimit: 1))
            }
        }
    }
    private static func makeBallTexture(color: UIColor, muted: Bool = false) -> SKTexture {
        #if SURVIVAL_BENCHMARK
        return SKTexture(image: NSImage(size: CGSize(width: 32, height: 32)))
        #else
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32,height: 32)).image { ctx in
            let c = ctx.cgContext; let mid = CGPoint(x:16,y:16)
            if !muted { c.setShadow(offset: .zero, blur: 6, color: color.cgColor) }
            c.setFillColor(color.cgColor)
            c.fillEllipse(in: CGRect(x: 8, y: 8, width: 16, height: 16))
            guard !muted else { return }
            c.setShadow(offset: .zero, blur: 0, color: nil)
            c.setFillColor(UIColor.white.withAlphaComponent(0.65).cgColor); c.fillEllipse(in:CGRect(x:mid.x-5,y:mid.y-5,width:5,height:5))
        }
        return SKTexture(image:image)
        #endif
    }
    private func prepareBalls() {
        if let model, model.mode == .colorWars {
            // Alternate IDs so each pair starts at the same height on opposite sides.
            let count = model.warSettings.ballsPerTeam
            for row in 0..<count {
                let y = square.minY + square.height * CGFloat(row + 1) / CGFloat(count + 1)
                for team in WarTeam.allCases {
                    // Reserve the final odd ID for the player's pink launch.
                    if team == .pink && row == count - 1 { continue }
                    let x = C.center.x + config.arenaRadius * 0.57 * team.startSide
                    spawn(at: CGPoint(x: x, y: y))
                    balls[nextID - 1]?.physicsBody?.isDynamic = false
                }
            }
            return
        }
        guard let model, model.mode == .infection || model.mode == .shockwave else {
            preparedBall = makeBall(texture: firstBallTexture)
            return
        }
        if model.mode == .infection { infection = InfectionRun(settings: model.infectionSettings) }
        let targetCount = model.mode == .shockwave ? model.chainSettings.count : infection.seed
        let offsets = shelters.centers.isEmpty ? [] : shelters.startingOffsets(for: infection.settings)
        let reach = arenaType == .hexagon ? config.hexagonApothem - config.ballRadius - 1
                                            : config.arenaRadius - 2 * config.ballRadius
        for id in 0..<targetCount {
            let ball = makeBall(texture: Self.whiteTexture)
            ball.name = "ball\(id)"
            if offsets.isEmpty {
                // Preserve the original spiral in rounds without safehouses.
                let angle = CGFloat(id) * .pi * (3 - sqrt(CGFloat(5)))
                let radius = reach * sqrt(CGFloat(id + 6) / CGFloat(targetCount + 5))
                ball.position = CGPoint(x: C.center.x + radius * cos(angle), y: C.center.y + radius * sin(angle))
            } else {
                ball.position = CGPoint(x: C.center.x + offsets[id].x, y: C.center.y + offsets[id].y)
            }
            ball.physicsBody?.isDynamic = false
            ball.physicsBody?.contactTestBitMask = model.mode == .infection ? PhysicsCategory.ball : 0
            addChild(ball)
            balls[id] = ball
        }
        nextID = targetCount
    }

    private func launchInfection() {
        infection.start()
        lastInfectionTime = -Double.infinity
        nextZombieTime = .random(in: 3...8)
        startMovingTargets(except: infection.seed)
        model?.infectedCount = 1
        model?.contagiousCount = 1
    }

    private func startMovingTargets(except seed: Int) {
        for (id, ball) in balls where id != seed {
            let angle = CGFloat.random(in: 0..<(2 * .pi))
            ball.physicsBody?.isDynamic = true
            ball.physicsBody?.velocity = constantSpeedVelocity(CGVector(dx: cos(angle), dy: sin(angle)))
        }
    }

    private func spreadInfection(_ contact: SKPhysicsContact) {
        guard contact.bodyA.categoryBitMask == PhysicsCategory.ball,
              contact.bodyB.categoryBitMask == PhysicsCategory.ball,
              let first = contact.bodyA.node?.name, let second = contact.bodyB.node?.name,
              let a = Int(first.dropFirst(4)), let b = Int(second.dropFirst(4)),
              let target = infection.contact(a, b, at: elapsed), let ball = balls[target] else { return }
        if soundEnabled {
            // Climb the minor triad during a chain, then vary the top two notes.
            if elapsed - lastInfectionTime > 0.65 {
                infectionPitch = 0
            } else if infectionPitch < infectionSounds.count - 1 {
                infectionPitch += 1
            } else {
                infectionPitch = 1
            }
            lastInfectionTime = elapsed
            infectionSounds[infectionPitch].play(restart: true)
        }
        ball.texture = Self.contagiousTexture
        #if !SURVIVAL_BENCHMARK
        if !UIAccessibility.isReduceMotionEnabled {
            trails[target] = BallTrail(ball: ball, color: Self.contagiousColor)
        }
        #endif
    }

    private func updateInfection(_ model: GameModel) {
        for id in infection.expire(at: elapsed) {
            balls[id]?.texture = Self.neutralTexture
            #if !SURVIVAL_BENCHMARK
            trails.removeValue(forKey: id)?.reset()
            #endif
        }
        if model.infectedCount != infection.count {
            model.infectedCount = infection.count
        }
        if !infection.finished, elapsed >= nextZombieTime {
            nextZombieTime = elapsed + .random(in: 3...8)
            if soundEnabled { zombieSounds.randomElement()?.play() }
        }
        if model.contagiousCount != infection.contagious { model.contagiousCount = infection.contagious }
        if infection.finished {
            if infection.earnsOutbreak { model.unlock(.outbreak) }
            finishTimedRun(at: elapsed)
        }
    }

    private func spawn(at p: CGPoint, velocity: CGVector = .zero) {
        guard balls.count < config.maximumBalls else { return }
        let id = nextID; nextID += 1
        let textures = Self.ballTextures
        let paletteCount = model?.mode == .lastBallStanding ? textures.count : C.palette.count
        let ball: SKSpriteNode
        if model?.mode == .colorWars {
            ball = makeBall(texture: Self.warTextures[WarTeam.team(forBall: id)]!)
            ball.physicsBody?.contactTestBitMask = 0
        } else if model?.mode == .infection || model?.mode == .shockwave {
            ball = makeBall(texture: model?.mode == .shockwave ? Self.chainTexture : Self.contagiousTexture)
            ball.physicsBody?.contactTestBitMask = PhysicsCategory.ball
        } else if id == 0 {
            // A level or mode change can reuse a scene with identical physics.
            let texture = firstBallTexture
            ball = preparedBall ?? makeBall(texture: texture)
            ball.texture = texture
            preparedBall = nil
        } else {
            ball = makeBall(texture: textures[id % paletteCount])
        }
        ball.position = p
        ball.name = "ball\(id)"
        ball.physicsBody?.velocity = config.gravityEnabled ? velocity : constantSpeedVelocity(velocity)
        addChild(ball)
        balls[id] = ball
        #if !SURVIVAL_BENCHMARK
        if !UIAccessibility.isReduceMotionEnabled {
            let color: UIColor = switch model?.mode {
            case .colorWars: WarTeam.team(forBall: id).color
            case .shockwave: .systemOrange
            case .infection: Self.contagiousColor
            case .survival: C.survivalBallColor(level: model?.survivalLevel ?? 1)
            default: C.survivorPalette[id % paletteCount]
            }
            trails[id] = BallTrail(ball: ball, color: color)
        }
        #endif
    }
    func updateCrusherSpeed(_ percent: Double) {
        crusher?.speed = 1.25 * CGFloat(percent / 100)
    }

    private func splitRadialBall(at point: CGPoint, limit: Int) {
        let inner = max(112, (crusher?.outerRadius ?? RotatingLaser.hubRadius) + config.ballRadius + 5)
        let outer = max(148, inner + 2 * config.ballRadius + 4)
        // Two rings outside the arms leave room to eject even during simultaneous crushes.
        // Eject perpendicular to the beam so a split cannot immediately feed it again.
        let axis = laser.map { $0.angle + .pi / 2 } ?? atan2(point.y - C.center.y, point.x - C.center.x)
        for direction in [axis, axis + .pi] where balls.count < limit {
            for slot in 0..<80 {
                var angle = direction + CGFloat(slot % 40) * .pi / 20
                let distance = slot < 40 ? inner : outer
                if arenaType == .vortex && C.center.y + distance * sin(angle) < config.spinnerFloorY(at: C.center.x + distance * cos(angle)) + config.ballRadius + 1 {
                    // Mirror blocked launch positions to keep both replacements inside the arena.
                    angle = -angle
                }
                if let laser, cos(angle - laser.angle) > 0.85 { continue }
                let origin = CGPoint(x: C.center.x + distance * cos(angle),
                                     y: C.center.y + distance * sin(angle))
                // Dense fills can occupy both rings. Let SpriteKit separate the last candidate.
                if slot < 79 && balls.values.contains(where: {
                    let dx = $0.position.x - origin.x, dy = $0.position.y - origin.y
                    return dx * dx + dy * dy < 4 * config.ballRadius * config.ballRadius
                }) { continue }
                let launch = angle + CGFloat.random(in: -0.7...0.7)
                spawn(at: origin, velocity: CGVector(dx: 150 * cos(launch), dy: 150 * sin(launch)))
                break
            }
        }
    }

    private func spawnFromPendulumCenter() {
        let inset = config.ballRadius + 1
        let startY = max(C.center.y, config.pivot.y + config.bladeLength + inset)
        for side: CGFloat in [-1, 1] {
            let startX = C.center.x + side * inset
            var point = CGPoint(x: startX, y: startY)
            // Try nearby positions above the blade when several balls split at once.
            for slot in 0..<12 {
                let candidate = CGPoint(x: startX + side * CGFloat(slot % 3) * 2 * inset,
                                        y: startY + CGFloat(slot / 3) * 2 * inset)
                if balls.values.allSatisfy({ hypot($0.position.x - candidate.x, $0.position.y - candidate.y) >= 2 * config.ballRadius }) {
                    point = candidate
                    break
                }
            }
            let direction = side * CGFloat.random(in: 0.08...(.pi * 0.4))
            spawn(at: point, velocity: CGVector(dx: 150 * sin(direction), dy: 150 * cos(direction)))
        }
    }

    private func spawnFromPistonCorners() {
        let inwardDirections: [CGVector] = [
            CGVector(dx: 1, dy: 1),
            CGVector(dx: -1, dy: 1),
            CGVector(dx: 1, dy: -1),
            CGVector(dx: -1, dy: -1)
        ]
        // Intersect the diagonal spawn line with the bumper, allowing room for the ball.
        let normal = cornerNormal
        let inset = config.ballRadius + 5
        let distance = (config.corners.reach * normal.dx + inset) / (normal.dx + normal.dy)
        let cornerOffset = max(pistonHalfWidth + config.ballRadius + 1, config.arenaRadius - max(inset, distance))
        for direction in inwardDirections.shuffled().prefix(2) {
            let point = CGPoint(x: C.center.x - direction.dx * cornerOffset,
                                y: C.center.y - direction.dy * cornerOffset)
            let angle = CGFloat.random(in: (CGFloat.pi / 12)...(5 * CGFloat.pi / 12))
            let velocity = CGVector(dx: direction.dx * cos(angle) * 135,
                                    dy: direction.dy * sin(angle) * 135)
            spawn(at: clearPistonCorner(point), velocity: velocity)
        }
    }
    private func makeBall(texture: SKTexture) -> SKSpriteNode {
        let size = config.ballRadius * 4
        let ball = SKSpriteNode(texture: texture, size: CGSize(width: size, height: size))
        ball.zPosition = 1
        ball.physicsBody = makeBallBody()
        return ball
    }
    private func makeBallBody() -> SKPhysicsBody {
        let b = SKPhysicsBody(circleOfRadius:config.ballRadius); b.categoryBitMask=PhysicsCategory.ball; b.collisionBitMask=PhysicsCategory.ball|PhysicsCategory.wall|PhysicsCategory.blade|PhysicsCategory.paddle; b.contactTestBitMask=PhysicsCategory.blade; b.restitution=config.restitution; b.friction=0.01; b.linearDamping=0; b.angularDamping=0; b.allowsRotation=false; b.usesPreciseCollisionDetection=true
        return b
    }
    private func constantSpeedVelocity(_ velocity: CGVector) -> CGVector {
        let speed = hypot(velocity.dx, velocity.dy)
        if speed > 0.001 {
            let scale = config.zeroGravityLaunchSpeed / speed
            return CGVector(dx: velocity.dx * scale, dy: velocity.dy * scale)
        }
        // A ball stopped by simultaneous contacts needs a new direction.
        return CGVector(dx: cos(clock) * config.zeroGravityLaunchSpeed,
                        dy: sin(clock) * config.zeroGravityLaunchSpeed)
    }
    private var cornerNormal: CGVector {
        CGVector(dx: sin(config.corners.radians), dy: cos(config.corners.radians))
    }
    // Vertical clearance from the sloping walls, with a perpendicular inset for the ball.
    private func slopeClearance(_ point: CGPoint, inset: CGFloat) -> (gap: CGFloat, normal: CGVector) {
        let x = abs(point.x - C.center.x)
        let side: CGFloat = point.x < C.center.x ? 1 : -1
        let upper = point.y > C.center.y
        let wallDistance = config.arenaRadius - abs(point.y - C.center.y)
        var gap = CGFloat.infinity
        var normal = CGVector.zero
        if config.corners.reach > 0 {
            let n = cornerNormal
            let run = config.arenaRadius - config.corners.reach - x
            gap = wallDistance + (run * n.dx - inset) / n.dy
            normal = CGVector(dx: side * n.dx, dy: upper ? -n.dy : n.dy)
        }
        if upper && config.ceilingDrop > 0 {
            // The roof rises toward each corner from the flat piston mount.
            let run = x - pistonHalfWidth
            let angle = C.ceilingAngle
            let centerGap = pistonCeiling - point.y
            if run <= 0 {
                return (centerGap - inset, CGVector(dx: 0, dy: -1))
            }
            let roofGap = centerGap + run * tan(angle) - inset / cos(angle)
            if roofGap < gap {
                return (roofGap, CGVector(dx: -side * sin(angle), dy: -cos(angle)))
            }
        }
        return (gap, normal)
    }
    // Move vertically to preserve horizontal clearance from the piston head.
    private func clearPistonCorner(_ point: CGPoint) -> CGPoint {
        let gap = slopeClearance(point, inset: config.ballRadius + 0.5).gap
        guard gap < 0 else { return point }
        return CGPoint(x: point.x, y: point.y + (point.y < C.center.y ? -gap : gap))
    }
    private func valid(_ p: CGPoint) -> Bool {
        if let warBoard {
            return warBoard.allowsPinkLaunch(at: p, radius: config.ballRadius)
                && balls.values.allSatisfy { hypot(p.x - $0.position.x, p.y - $0.position.y) > 2 * config.ballRadius }
        }
        if model?.mode == .infection || model?.mode == .shockwave {
            let dx = p.x - C.center.x, dy = p.y - C.center.y
            guard shelters.outside(CGPoint(x: dx, y: dy), clearance: config.ballRadius) else { return false }
            if arenaType == .hexagon {
                guard C.hexagonNormals.allSatisfy({ dx * $0.dx + dy * $0.dy < config.hexagonApothem - config.ballRadius }) else { return false }
            } else if hypot(dx, dy) >= config.arenaRadius - config.ballRadius { return false }
            return balls.values.allSatisfy { hypot(p.x - $0.position.x, p.y - $0.position.y) > 2 * config.ballRadius }
        }
        guard !obstaclePlacementMasks.contains(where: { $0.contains(p) }) else { return false }
        if laser != nil {
            let distance = hypot(p.x - C.center.x, p.y - C.center.y)
            return distance > RotatingLaser.hubRadius + config.ballRadius &&
                distance < config.arenaRadius - config.ballRadius - 1
        }
        if let crusher {
            let inset = config.ballRadius + 1
            if arenaType == .vortex && p.y < config.spinnerFloorY(at: p.x) + inset { return false }
            let bounds = square.insetBy(dx: inset, dy: inset)
            guard crusher.allows(p, ballRadius: config.ballRadius),
                  path(arenaType.noteVertices(in: bounds)).contains(p) else { return false }
            return balls.values.allSatisfy { hypot(p.x - $0.position.x, p.y - $0.position.y) > 2 * config.ballRadius }
        }
        if arenaType == .piston {
            let radius = config.ballRadius
            guard square.insetBy(dx: radius, dy: radius).contains(p), slopeClearance(p, inset: radius).gap >= 0 else { return false }
            let head = CGRect(x: C.center.x - pistonHalfWidth, y: pistonHead.position.y,
                              width: pistonHalfWidth * 2, height: pistonThickness)
            return !head.insetBy(dx: -radius, dy: -radius).contains(p)
        }
        let dx=p.x-C.center.x, dy=p.y-C.center.y
        guard hypot(dx,dy)<config.arenaRadius-config.ballRadius*2 else { return false }
        let x=p.x-config.pivot.x,y=p.y-config.pivot.y
        let r=hypot(x,y), a=atan2(x,y)
        guard r>config.hubRadius+config.ballRadius, abs(a)<config.swingAngle+config.bladeHalfAngle-asin(min(1,config.ballRadius/r)) else { return false }
        if r<config.bladeLength+config.ballRadius && abs(a-bladeAngle)<config.bladeHalfAngle+0.12 { return false }
        return true
    }
    #if SURVIVAL_BENCHMARK
    func prepareTrial() {
        if let model, model.mode == .notes, laser != nil {
            border = NoteBorder(arena: arenaType, box: square, count: model.noteCount, group: DispatchGroup())
        }
        if arenaType == .vortex {
            crusher = SpinningCrusher(center: C.center, scale: CGFloat(config.spinnerSize / 100))
            updateCrusherSpeed(config.spinnerSpeed)
        }
        installArena()
        firstFrameComplete = true
        resourcesReady = true
    }

    func launchTrial(at point: CGPoint, velocity: CGVector) -> Bool {
        guard valid(point) else { return false }
        spawn(at: point, velocity: velocity)
        beginRun()
        return true
    }

    func stepTrial(_ renderer: SKRenderer, frame: Int, launchFrame: Int) {
        simulationTime = Double(max(0, frame - launchFrame)) / 60
        renderer.update(atTime: 1 + Double(frame) / 60)
    }
    #else
    private var canPlaceBall: Bool {
        active && resourcesReady && model?.mode != .lastBallStanding && model?.phase == .ready
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard canPlaceBall, launchTouch == nil, let touch = touches.first else { return }
        if model?.showPlacementHint == true { model?.showPlacementHint = false }
        launchTouch = touch
        launchGuide.position = touch.location(in: self)
        updateLaunchGuide(for: touch)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = launchTouch, touches.contains(touch) else { return }
        updateLaunchGuide(for: touch)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = launchTouch, touches.contains(touch) else { return }
        let origin = launchGuide.position
        let pull = launchPull(for: touch)
        clearLaunchGuide()
        let distance = hypot(pull.dx, pull.dy)
        let isDrag = distance >= launchDeadZone
        let point = isDrag ? origin : touch.location(in: self)
        guard canPlaceBall, valid(point) else { return }
        if warBoard != nil {
            startColorWars(at: point, aim: isDrag ? pull : .zero)
            return
        }
        let gain = isDrag ? min(3, 210 / distance) : 0
        // A diagonal tap from the center would bounce between two parallel faces forever.
        let tapVelocity = crusher == nil ? config.initialVelocity : CGVector(dx: 3, dy: 7)
        let velocity = isDrag ? CGVector(dx: pull.dx * gain, dy: pull.dy * gain) : tapVelocity
        spawn(at: point, velocity: velocity)
        beginRun()
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = launchTouch, touches.contains(touch) { clearLaunchGuide() }
    }
    private func launchPull(for touch: UITouch) -> CGVector {
        let point = touch.location(in: self)
        return CGVector(dx: launchGuide.position.x - point.x, dy: launchGuide.position.y - point.y)
    }
    private var launchGuideColor: UIColor {
        guard valid(launchGuide.position) else { return .systemRed }
        if warBoard != nil { return WarTeam.pink.color }
        if model?.mode == .shockwave { return .systemOrange }
        return model?.mode == .infection ? Self.contagiousColor : .white
    }

    private func updateLaunchGuide(for touch: UITouch) {
        let pull = launchPull(for: touch)
        let radius = config.ballRadius
        let guide = CGMutablePath()
        guide.addEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        let distance = hypot(pull.dx, pull.dy)
        if distance >= launchDeadZone {
            let scale = min(1, 65 / distance)
            let unit = CGVector(dx: pull.dx / distance, dy: pull.dy / distance)
            let tip = CGPoint(x: pull.dx * scale + unit.dx * radius, y: pull.dy * scale + unit.dy * radius)
            guide.move(to: CGPoint(x: unit.dx * radius, y: unit.dy * radius))
            guide.addLine(to: tip)
            guide.addLine(to: CGPoint(x: tip.x - unit.dx * 7 - unit.dy * 4, y: tip.y - unit.dy * 7 + unit.dx * 4))
            guide.move(to: tip)
            guide.addLine(to: CGPoint(x: tip.x - unit.dx * 7 + unit.dy * 4, y: tip.y - unit.dy * 7 - unit.dx * 4))
        }
        launchGuide.path = guide
        launchGuide.strokeColor = launchGuideColor
        launchGuide.isHidden = false
    }
    #endif
    private func clearLaunchGuide() {
        #if !SURVIVAL_BENCHMARK
        launchTouch = nil
        #endif
        launchGuide.isHidden = true
    }
    func startColorWars(at point: CGPoint, aim: CGVector = .zero) {
        guard active, resourcesReady, warBoard != nil, model?.phase == .ready, valid(point) else { return }
        func direction(for team: WarTeam) -> CGVector {
            let angle = CGFloat.random(in: 0.28...0.88) * (Bool.random() ? 1 : -1)
            return CGVector(dx: -team.startSide * cos(angle), dy: sin(angle))
        }
        for (id, ball) in balls {
            ball.physicsBody?.isDynamic = true
            ball.physicsBody?.velocity = constantSpeedVelocity(direction(for: WarTeam.team(forBall: id)))
        }
        let launchID = nextID
        spawn(at: point, velocity: aim == .zero ? direction(for: .pink) : aim)
        if aim != .zero {
            aimedWarBall = balls[launchID]?.physicsBody
            aimedWarBall?.contactTestBitMask = PhysicsCategory.wall | PhysicsCategory.ball
        }
        beginRun()
    }

    private func updateColorWars(_ board: ColorWarsBoard) {
        var brokeCenter = false
        var brokeTarget = false
        var paintedWhite = false
        board.resolveHits(onFirstPaint: { paintedWhite = true }) { point, team, brick in
            if case .target = brick { brokeTarget = true } else { brokeCenter = true }
            emitParticles(at: point, color: team.color, direction: .pi / 2, count: 8)
        }
        if soundEnabled {
            if paintedWhite { brickTapAudio.play(restart: true) }
            if brokeCenter { brickAudio.play(restart: true) }
            if brokeTarget { targetAudio.play(restart: true) }
        }
        if model?.warScore != board.score { model?.warScore = board.score }
        if board.score.winner != nil {
            if board.score.playerWon { model?.unlock(.colorChampion) }
            finishTimedRun(at: runTime())
            return
        }
        // Preserve the player’s aim until impact, then prevent endless axis-aligned rallies.
        for ball in balls.values {
            guard let body = ball.physicsBody, body !== aimedWarBall else { continue }
            var velocity = body.velocity
            let speed = config.zeroGravityLaunchSpeed
            if abs(velocity.dx) < speed * 0.18 {
                velocity.dx = (velocity.dx < 0 ? -1 : 1) * speed * CGFloat.random(in: 0.32...0.58)
            }
            if abs(velocity.dy) < speed * 0.12 {
                velocity.dy = (velocity.dy < 0 ? -1 : 1) * speed * CGFloat.random(in: 0.22...0.46)
            }
            body.velocity = constantSpeedVelocity(velocity)
        }
    }

    func startLastBallStanding() {
        guard active, resourcesReady, let model, model.phase == .ready,
              model.mode == .lastBallStanding, model.survivorPick != nil else { return }
        let colors = SurvivorColor.allCases
        let slots = colors.indices.shuffled()
        let spacing = arenaType == .piston ? square.width / 7 : config.ballRadius * 2 + 4
        var startY = config.pivot.y + config.bladeLength + config.ballRadius + 14
        if arenaType == .piston {
            // The piston may be crossing the starting row when a color is picked.
            let clearance = config.ballRadius + 2
            let below = pistonHead.position.y - clearance
            let above = pistonHead.position.y + pistonThickness + clearance
            startY = C.center.y
            if below < startY && startY < above {
                startY = startY - below < above - startY ? below : above
            }
        }
        for slot in slots {
            if crusher != nil || laser != nil {
                let angle = CGFloat(slot) * 2 * .pi / CGFloat(colors.count)
                let distance = ((crusher?.outerRadius ?? RotatingLaser.hubRadius) + config.arenaRadius) / 2
                let origin = CGPoint(x: C.center.x + distance * cos(angle), y: C.center.y + distance * sin(angle))
                let spread = CGFloat.pi * 5 / 12  // Up to 75° either side of straight outward.
                let launch = angle + CGFloat.random(in: -spread...spread)
                spawn(at: origin, velocity: CGVector(dx: 150 * cos(launch), dy: 150 * sin(launch)))
                continue
            }
            let offset = CGFloat(slot) - CGFloat(colors.count - 1) / 2
            let point = CGPoint(x: C.center.x + offset * spacing, y: startY)
            let angle = CGFloat.random(in: (-CGFloat.pi / 3)...(CGFloat.pi / 3))
            let launchSpeed: CGFloat = 65
            let velocity = CGVector(dx: sin(angle) * launchSpeed, dy: cos(angle) * launchSpeed)
            spawn(at: point, velocity: velocity)
        }
        beginRun()
    }
    private func beginRun() {
        if model?.mode == .shockwave {
            chainSeed = nextID - 1
            startMovingTargets(except: nextID - 1)
        }
        if model?.mode == .infection { launchInfection() }
        elapsed = 0
        accumulatedActiveTime = 0
        activeRunStart = CACurrentMediaTime()
        firstCrush = nil
        lastPublish = 0
        lastFeedback = -10
        model?.balls = balls.count
        model?.phase = .running
        updateHum()
    }
    // Settings suspends playback. Keep the scene, ball identities and run clock intact.
    func updatePhysics(_ next: GameConfiguration) {
        let old = config
        if old.gravityEnabled != next.gravityEnabled || old.ballRadius != next.ballRadius || old.arenaRadius != next.arenaRadius {
            resetBounceTracking()
        }
        let resize = old.ballRadius != next.ballRadius
        let pistonResized = old.corners != next.corners || old.piston.widthPercent != next.piston.widthPercent || old.piston.thickness != next.piston.thickness
        let reshape = old.arenaRadius != next.arenaRadius || (arenaType == .piston ? pistonResized : (
            old.swingAngle != next.swingAngle || old.bladeHalfAngle != next.bladeHalfAngle ||
            old.bladeLength != next.bladeLength || old.hubRadius != next.hubRadius))
        if old.swingDuration != next.swingDuration || old.piston.descent != next.piston.descent ||
            old.piston.returnTime != next.piston.returnTime {
            retimeMotion(from: old, to: next)
        }
        let pistonProgress = (raisedFace - pistonHead.position.y) / pistonTravel
        config = next
        if old.laser.burst != next.laser.burst || old.laser.interval != next.laser.interval {
            laser?.reset(keepAngle: true)
            laser?.prepare(next.laser)
        }
        let spinnerResized = arenaType == .vortex && old.spinnerSize != next.spinnerSize
        if spinnerResized, let previous = crusher {
            let replacement = SpinningCrusher(center: C.center, scale: CGFloat(next.spinnerSize / 100))
            replacement.rotate(to: previous.angle)
            previous.node.removeFromParent()
            arenaLayer.addChild(replacement.node)
            crusher = replacement
        }
        if arenaType == .vortex { updateCrusherSpeed(next.spinnerSpeed) }
        physicsWorld.gravity = CGVector(dx: 0, dy: next.effectiveGravity)
        if reshape {
            arenaLayer.removeAllChildren()
            if arenaType == .piston {
                setupPistonArena()
                positionPiston(face: raisedFace - pistonProgress * pistonTravel)
            } else {
                setupArena()
                bladeAngle = hammerAngle(at: clock)
                blade.zRotation = -bladeAngle
            }
        }
        #if !SURVIVAL_BENCHMARK
        if reshape || resize || spinnerResized {
            for trail in trails.values { trail.reset() }
        }
        #endif
        for ball in balls.values {
            let velocity = ball.physicsBody?.velocity ?? .zero
            if resize {
                ball.size = CGSize(width: next.ballRadius * 4, height: next.ballRadius * 4)
                ball.physicsBody = makeBallBody()
            }
            if reshape || resize || spinnerResized {
                ball.position = adjustedPosition(ball.position)
            }
            ball.physicsBody?.restitution = next.restitution
            ball.physicsBody?.velocity = next.gravityEnabled ? velocity : constantSpeedVelocity(velocity)
            ball.physicsBody?.isResting = false
        }
    }

    // Stretch only the travel portions of the cycle, preserving the fixed holds.
    private func retimeMotion(from old: C, to new: C) {
        let segments: [(before: Double, after: Double)]
        let impact = (impactHoldDuration, impactHoldDuration)
        if arenaType == .piston {
            segments = [(pistonTopHold, pistonTopHold), (old.piston.descent, new.piston.descent),
                        impact, (old.piston.returnTime, new.piston.returnTime)]
        } else {
            if clock < old.swingDuration / 2 {
                clock *= new.swingDuration / old.swingDuration
                return
            }
            clock -= old.swingDuration / 2
            segments = [impact, (old.swingDuration, new.swingDuration)]
        }
        let cycle = segments.reduce(0) { $0 + $1.before }
        let cycles = floor(clock / cycle)
        var remaining = clock - cycles * cycle
        clock = arenaType == .round ? new.swingDuration / 2 : 0
        for segment in segments {
            let portion = min(remaining, segment.before)
            clock += (cycles + portion / segment.before) * segment.after
            remaining -= portion
        }
    }

    private func adjustedPosition(_ point: CGPoint) -> CGPoint {
        if laser != nil {
            let dx = point.x - C.center.x, dy = point.y - C.center.y
            let angle = atan2(dy, dx)
            let distance = min(config.arenaRadius - config.ballRadius - 1,
                               max(RotatingLaser.hubRadius + config.ballRadius + 1, hypot(dx, dy)))
            return CGPoint(x: C.center.x + distance * cos(angle), y: C.center.y + distance * sin(angle))
        }
        if let crusher {
            let angle = atan2(point.y - C.center.y, point.x - C.center.x)
            let distance = hypot(point.x - C.center.x, point.y - C.center.y)
            let safe = crusher.allows(point, ballRadius: config.ballRadius) ? distance : crusher.outerRadius + config.ballRadius + 2
            let r = min(safe, config.arenaRadius - config.ballRadius - 1)
            let x = C.center.x + r * cos(angle)
            let y = C.center.y + r * sin(angle)
            return CGPoint(x: x, y: arenaType == .vortex ? max(y, config.spinnerFloorY(at: x) + config.ballRadius + 1) : y)
        }
        guard !valid(point) else { return point }
        let inset = config.ballRadius + 0.5
        if arenaType == .piston {
            let bounds = square.insetBy(dx: inset, dy: inset)
            var p = CGPoint(x: min(bounds.maxX, max(bounds.minX, point.x)),
                            y: min(bounds.maxY, max(bounds.minY, point.y)))
            p = clearPistonCorner(p)
            if !valid(p) {
                let below = pistonHead.position.y - inset
                let above = pistonHead.position.y + pistonThickness + inset
                let side = C.center.x + (p.x < C.center.x ? -1 : 1) * (pistonHalfWidth + inset)
                let candidates = [clearPistonCorner(CGPoint(x: side, y: p.y)), CGPoint(x: p.x, y: below), CGPoint(x: p.x, y: above)]
                p = candidates.filter(valid).min {
                    hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y)
                } ?? p
            }
            return p
        }

        // Move displaced balls toward clear space above the blade on their own side.
        let side: CGFloat = point.x < C.center.x ? -1 : 1
        let target = polar(side * config.swingAngle / 2, config.bladeLength + 3 * inset)
        let steps = max(1, Int(ceil(hypot(target.x - point.x, target.y - point.y) / inset)))
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let candidate = CGPoint(x: point.x + t * (target.x - point.x), y: point.y + t * (target.y - point.y))
            if valid(candidate) { return candidate }
        }
        return target
    }

    func setActive(_ value: Bool) {
        active = value
        if !value { clearLaunchGuide() }
        updatePlayback()
    }
    func pauseRun() {
        guard active, model?.phase == .running else { return }
        model?.phase = .paused
        updatePlayback()
    }
    func resumeRun() {
        guard model?.phase == .paused else { return }
        model?.phase = .running
        updatePlayback()
    }
    func continueWatching() {
        guard let model, model.phase == .paused, model.showingSurvivorLoss else { return }
        model.showingSurvivorLoss = false
        if balls.count <= 1 {
            finishLastBallStanding()
        } else {
            resumeRun()
        }
    }
    private func finishLastBallStanding() {
        elapsed = runTime()
        accumulatedActiveTime = elapsed
        activeRunStart = nil
        model?.elapsed = elapsed
        model?.survivingColor = balls.keys.first.flatMap(SurvivorColor.init(rawValue:))
        if let model, let winner = model.survivingColor, winner == model.survivorPick {
            model.unlock(.againstAllOdds)
        }
        model?.phase = .finished
        updatePlayback()
    }
    private func finishTimedRun(at time: TimeInterval) {
        elapsed = time
        accumulatedActiveTime = time
        activeRunStart = nil
        model?.elapsed = time
        #if !SURVIVAL_BENCHMARK
        model?.recordSurvivalWinIfEarned()
        #endif
        model?.phase = .finished
        updatePlayback()
    }
    private func updateHum() {
        guard arenaType == .vortex else { return }
        guard active, model?.phase == .running else { stopHum(); return }
        pulseVortex(rising: true)
    }

    // The scene drives both fades so the glow continues without an audio player.
    private func pulseVortex(rising: Bool) {
        let duration = TimeInterval.random(in: 3...6)
        let gain = Float.random(in: rising ? 0.70...1.0 : 0.0...0.08)
        let hold = TimeInterval.random(in: rising ? 0.2...1.2 : 1...4)
        crusher?.fadeGlow(to: CGFloat(gain), duration: duration)
        if soundEnabled { humAudio.fadeAmbient(to: gain, duration: duration) }
        run(.sequence([
            .wait(forDuration: duration + hold),
            .run { [weak self] in self?.pulseVortex(rising: !rising) }
        ]), withKey: "vortexPulse")
    }

    private func stopHum() {
        guard arenaType == .vortex else { return }
        removeAction(forKey: "vortexPulse")
        humAudio.stop()
        crusher?.clearGlow()
    }

    private func updatePlayback() {
        updateHum()
        let shouldRun = active && model?.phase == .running
        if !shouldRun { laser?.silence() }
        if shouldRun != (activeRunStart != nil) {
            let now = CACurrentMediaTime()
            if shouldRun { activeRunStart = now; prepareHaptics() }
            else {
                accumulatedActiveTime = runTime(at: now)
                activeRunStart = nil
                elapsed = accumulatedActiveTime
                model?.elapsed = elapsed
            }
        }
        isPaused = !active || model?.phase == .paused || model?.phase == .finished
        lastTime = nil
    }
    func reset() {
        #if !SURVIVAL_BENCHMARK
        trails.removeAll(keepingCapacity: true)
        #endif
        clearLaunchGuide()
        for b in children where b.name?.hasPrefix("ball") == true { b.removeFromParent() }; balls.removeAll(); pending.removeAll(); nextID=0; elapsed=0; clock=0; lastTime=nil; firstCrush=nil; lastPublish=0; lastFeedback = -10; bladeAngle=0; blade.zRotation=0
        resetBounceTracking()
        laser?.reset()
        border?.reset()
        crusher?.rotate()
        stopHum()
        model?.litNotes = 0
        closingSide = 0
        pistonCanCrush = false
        pistonRiders.removeAll()
        if arenaType == .piston { positionPiston(face: raisedFace) }
        lastWhooshImpact = nil
        particleLayer.removeAllChildren()
        waves.removeAll()
        chainSeed = nil
        chainContact = nil
        if model?.mode == .shockwave { model?.chainTargetsCleared = 0 }
        model?.infectedCount = 0
        model?.contagiousCount = 0
        if let warBoard {
            aimedWarBall = nil
            warBoard.reset()
            model?.warScore = WarScore()
        }
        prepareBalls()
        model?.survivingColor = nil
        model?.showingSurvivorLoss = false
        accumulatedActiveTime=0; activeRunStart=nil; prepareHaptics()
        model?.elapsed=0; model?.balls=0; model?.result=nil; model?.phase = .ready; isPaused = !active
    }
    private func hammerAngle(at time: TimeInterval) -> CGFloat {
        let travel = config.swingDuration
        let firstTravel = travel / 2
        let stroke = travel + impactHoldDuration
        let limit = config.swingAngle

        // Start at the center, then alternate full strokes from side to side.
        if time < firstTravel + impactHoldDuration {
            let progress = CGFloat(min(time / firstTravel, 1))
            return limit * progress * progress
        }
        let cycle = (time - firstTravel - impactHoldDuration).truncatingRemainder(dividingBy: 2 * stroke)
        let start = cycle < stroke ? limit : -limit
        let progress = CGFloat(min(cycle.truncatingRemainder(dividingBy: stroke) / travel, 1))
        // Accelerate through the stroke and stop at the paddle for the hold.
        return start * (1 - 2 * progress * progress)
    }
    private func playWhooshBeforeImpact() {
        let firstImpact = config.swingDuration / 2
        let stroke = config.swingDuration + impactHoldDuration
        let impact = max(0, Int(ceil((clock - firstImpact) / stroke)))
        let remaining = firstImpact + Double(impact) * stroke - clock
        playWhoosh(impact: impact, remaining: remaining)
    }
    private func playWhoosh(impact: Int, remaining: TimeInterval) {
        guard model?.phase == .running, soundEnabled else { return }
        let whooshPeak: TimeInterval = 0.52
        guard remaining > 0, remaining <= whooshPeak, lastWhooshImpact != impact else { return }
        lastWhooshImpact = impact
        whooshAudio.play(startTime: whooshPeak - remaining, restart: true)
    }
    private func advancePiston(step: TimeInterval) {
        let fall = config.piston.descent
        let rise = config.piston.returnTime
        let impactTime = pistonTopHold + fall
        let liftTime = impactTime + impactHoldDuration
        let cycle = liftTime + rise
        let phase = clock.truncatingRemainder(dividingBy: cycle)
        let oldFace = pistonHead.position.y
        let bounds = square
        let descent = CGFloat(min(1, max(0, (phase - pistonTopHold) / fall)))
        let ascent = CGFloat(max(0, (phase - liftTime) / rise))
        let face = raisedFace - pistonTravel * (descent * descent - ascent)
        pistonCanCrush = phase >= pistonTopHold && phase <= liftTime
        positionPiston(face: face)
        playWhoosh(impact: Int(clock / cycle), remaining: impactTime - phase)

        if phase >= impactTime, phase - step < impactTime {
            for side: CGFloat in [-1, 1] {
                let point = CGPoint(x: C.center.x + side * pistonHalfWidth, y: bounds.minY + 2)
                emitParticles(at: point, color: .white, direction: .pi / 2 - side * 0.55, count: 8)
            }
            if model?.phase == .running, soundEnabled { hammerAudio.play() }
        }
        sweepPiston(from: oldFace, to: face)
    }
    // Apply the deflection only after the ball clears the head, so it cannot bounce off the top again.
    private func pistonExitVelocity(_ velocity: CGVector) -> CGVector {
        let angle = CGFloat.pi / 15
        guard abs(velocity.dy) < abs(velocity.dx) * tan(angle) else { return velocity }
        let speed = hypot(velocity.dx, velocity.dy)
        let side: CGFloat = velocity.dx < 0 ? -1 : 1
        return CGVector(dx: side * speed * cos(angle), dy: -speed * sin(angle))
    }

    private func sweepPiston(from oldFace: CGFloat, to face: CGFloat) {
        pistonRiders.removeAll(keepingCapacity: true)
        let radius = config.ballRadius
        let floor = square.minY
        let top = face + pistonThickness
        let headroom = pistonCeiling - top
        let riseSpeed = pistonTravel / config.piston.returnTime
        for (id, ball) in balls {
            let offset = ball.position.x - C.center.x
            guard let body = ball.physicsBody else { continue }
            let y = ball.position.y
            if face < oldFace, abs(offset) <= pistonHalfWidth, y <= oldFace, y + radius >= face {
                if face - floor <= 2 * radius {
                    pending.insert(id)
                    ball.physicsBody = nil
                } else {
                    ball.position.y = face - radius
                    body.velocity.dy = min(body.velocity.dy, -140)
                }
            } else if face > oldFace, abs(offset) < pistonHalfWidth + radius,
                      y >= oldFace + pistonThickness - radius, y <= top + 2 * radius {
                pistonRiders.insert(id)
                // Deflect riders toward the nearest edge before the ceiling closes in.
                let side: CGFloat = offset == 0 ? (id.isMultiple(of: 2) ? -1 : 1) : (offset < 0 ? -1 : 1)
                let clearance = pistonHalfWidth + radius + 1
                let travel = clearance - abs(offset)
                let push = min(260, max(90, riseSpeed * travel / max(headroom - 2 * radius, radius)))
                var velocity = body.velocity
                velocity.dx = side * max(abs(velocity.dx), push)
                if headroom <= 2 * radius {
                    // A crowded or slow-moving ball may still need a clear exit.
                    ball.position = clearPistonCorner(CGPoint(x: C.center.x + side * clearance, y: min(y, square.maxY - radius)))
                    velocity.dy = min(velocity.dy, 0)
                } else if y < top + radius {
                    ball.position.y = top + radius
                    velocity.dy = max(velocity.dy, 0)
                }
                body.velocity = config.gravityEnabled ? velocity : constantSpeedVelocity(velocity)
            }
        }
    }
    private func emitParticles(at point: CGPoint, color: UIColor, direction: CGFloat, count: Int) {
        #if SURVIVAL_BENCHMARK
        return
        #else
        let available = min(count, 72 - particleLayer.children.count)
        guard available > 0 else { return }
        for _ in 0..<available {
            let size = CGFloat.random(in: 2...4)
            let particle = SKSpriteNode(color: color, size: CGSize(width: size * 1.5, height: size))
            particle.position = point
            let angle = direction + CGFloat.random(in: -1.2...1.2)
            let distance = CGFloat.random(in: 10...36)
            particle.zRotation = angle
            particleLayer.addChild(particle)
            let duration = TimeInterval.random(in: 0.15...0.28)
            let travel = SKAction.moveBy(x: cos(angle) * distance, y: sin(angle) * distance, duration: duration)
            travel.timingMode = .easeOut
            particle.run(.sequence([
                .group([travel, .fadeOut(withDuration: duration)]),
                .removeFromParent()
            ]))
        }
        #endif
    }
    override func update(_ currentTime:TimeInterval) {
        guard active, resourcesReady else { lastTime=nil; return }
        let frameGap = max(currentTime-(lastTime ?? currentTime),0)
        let dt = min(frameGap, 0.05); lastTime=currentTime
        #if DEBUG
        frameStart = CACurrentMediaTime()
        if resourcesReady, frameGap > 0.05, frameStart-lastStallLog > 0.5 {
            logger.warning("Frame gap: \(frameGap * 1000, format: .fixed(precision: 1)) ms; balls: \(self.balls.count); first crush occurred: \(self.firstCrush != nil)")
            lastStallLog = frameStart
        }
        #endif
        let running = model?.phase == .running
        let old = bladeAngle
        guard running || model?.phase == .ready else { return }
        if let laser {
            laser.advance(dt, settings: config.laser, running: running, sound: soundEnabled)
            if laser.checksHits { beforePhysics = balls.mapValues { $0.position } }
        } else if let crusher {
            // Limit tip travel to about two points per collision check.
            let steps = max(1, Int(ceil(CGFloat(dt) * crusher.speed * crusher.outerRadius / 2)))
            for _ in 0..<steps {
                crusher.advance(CGFloat(dt) / CGFloat(steps))
                for (id, ball) in balls {
                    guard let body = ball.physicsBody else { continue }
                    var position = ball.position
                    var velocity = body.velocity
                    if crusher.resolve(position: &position, velocity: &velocity, ballRadius: config.ballRadius) {
                        pending.insert(id)
                        ball.physicsBody = nil
                    } else if position != ball.position || velocity != body.velocity {
                        ball.position = position
                        body.velocity = config.gravityEnabled ? velocity : constantSpeedVelocity(velocity)
                    }
                }
            }
            beforePhysics = balls.mapValues { $0.position }
        } else if arenaType == .piston {
            clock += dt
            advancePiston(step: dt)
        } else if arenaType == .round {
            clock += dt
            bladeAngle = hammerAngle(at: clock)
            playWhooshBeforeImpact()
            closingSide = bladeAngle>old ? 1 : bladeAngle<old ? -1 : 0
            if closingSide == 0, abs(bladeAngle) == config.swingAngle {
                closingSide = bladeAngle > 0 ? 1 : -1
            }
            blade.zRotation = -bladeAngle
        }
        #if !SURVIVAL_BENCHMARK
        if launchTouch != nil {
            launchGuide.strokeColor = launchGuideColor
        }
        #endif
        if arenaType == .round, resourcesReady, abs(old) < config.swingAngle, abs(bladeAngle) == config.swingAngle {
            let side: CGFloat = bladeAngle > 0 ? 1 : -1
            let face = bladeAngle + side * config.bladeHalfAngle
            emitParticles(at: polar(face, config.bladeLength * 0.9),
                          color: .white, direction: side > 0 ? 3 * .pi / 4 : .pi / 4, count: 12)
            if model?.phase == .running, soundEnabled { hammerAudio.play() }
        }
        guard running else { return }
        elapsed = runTime()
        if let model, model.mode == .survival, elapsed >= model.survivalTarget {
            finishTimedRun(at: model.survivalTarget)
            return
        }
        // Preparation expires quickly; refresh only before the first impact, not per frame.
        if firstCrush == nil, CACurrentMediaTime()-lastHapticPreparation >= 0.8 { prepareHaptics() }
        // Geometric pinch detection before physics resolves the closing gap.
        pinchGapIsNarrow = closingSide != 0 && config.swingAngle - closingSide * bladeAngle < 0.35
        if pinchGapIsNarrow {
            let wallAngle = closingSide * (config.swingAngle + config.bladeHalfAngle)
            let edgeAngle = bladeAngle + closingSide * config.bladeHalfAngle
            let previousEdgeAngle = old + closingSide * config.bladeHalfAngle
            pinchWallNormal = CGVector(dx: -closingSide * cos(wallAngle), dy: closingSide * sin(wallAngle))
            pinchBladeNormal = CGVector(dx: closingSide * cos(edgeAngle), dy: -closingSide * sin(edgeAngle))
            previousPinchBladeNormal = CGVector(dx: closingSide * cos(previousEdgeAngle),
                                               dy: -closingSide * sin(previousEdgeAngle))
            for (id, ball) in balls where pinched(ball.position) {
                pending.insert(id)
                // Remove the body before the closing blade can launch it through a wall.
                ball.physicsBody = nil
            }
        }
        if elapsed-lastPublish>=1.0/30 { model?.elapsed=elapsed; lastPublish=elapsed }
    }
    private func pinched(_ p: CGPoint) -> Bool {
        if arenaType == .piston {
            let radius = config.ballRadius
            let floor = square.minY
            let face = pistonHead.position.y
            let horizontalGap = max(0, abs(p.x - C.center.x) - pistonHalfWidth)
            let verticalGap = max(0, face - p.y)
            return pistonCanCrush && face - floor <= 2 * radius
                && p.y <= floor + radius * 1.25
                && horizontalGap * horizontalGap + verticalGap * verticalGap <= radius * radius
        }
        guard pinchGapIsNarrow else { return false }
        let x = p.x - config.pivot.x
        let y = p.y - config.pivot.y
        let distanceSquared = x * x + y * y
        let inner = config.hubRadius - config.ballRadius
        let outer = config.bladeLength + config.ballRadius
        guard y > 0, distanceSquared > inner * inner, distanceSquared < outer * outer else { return false }
        let wallDistance = x * pinchWallNormal.dx + y * pinchWallNormal.dy
        let bladeDistance = x * pinchBladeNormal.dx + y * pinchBladeNormal.dy
        let tolerance = config.ballRadius * 1.25
        guard abs(wallDistance) <= tolerance, bladeDistance <= tolerance else { return false }
        // A fast stroke may have already crossed the ball's center this frame.
        let previousBladeDistance = x * previousPinchBladeNormal.dx + y * previousPinchBladeNormal.dy
        return max(bladeDistance, previousBladeDistance) >= -tolerance
    }
    func didBegin(_ contact: SKPhysicsContact) {
        guard model?.phase == .running else { return }
        if let warBoard {
            if contact.bodyA === aimedWarBall || contact.bodyB === aimedWarBall {
                aimedWarBall = nil
            }
            warBoard.queueHit(contact)
            return
        }
        if model?.mode == .shockwave {
            if let seed = chainSeed, chainContact == nil,
               contact.bodyA.categoryBitMask == PhysicsCategory.ball,
               contact.bodyB.categoryBitMask == PhysicsCategory.ball,
               let projectile = balls[seed] {
                let a = contact.bodyA.node, b = contact.bodyB.node
                if a === projectile || b === projectile {
                    chainContact = (a === projectile ? b : a)?.name.flatMap { Int($0.dropFirst(4)) }
                }
            }
            return
        }
        if model?.mode == .infection {
            spreadInfection(contact)
            return
        }
        if let border, let model {
            if contact.bodyA.node === border.node || contact.bodyB.node === border.node {
                border.hit(contact.contactPoint, model: model, soundEnabled: soundEnabled)
            }
            return
        }
        let node = contact.bodyA.categoryBitMask == PhysicsCategory.ball ? contact.bodyA.node : contact.bodyB.categoryBitMask == PhysicsCategory.ball ? contact.bodyB.node : nil
        guard let node, let name = node.name, let id = Int(name.dropFirst(4)) else { return }
        if pinched(node.position) { pending.insert(id); return }
        guard config.gravityEnabled, let floorBody,
              contact.bodyA === floorBody || contact.bodyB === floorBody else { return }
        // Fast impacts can report contact points several points above the flat floor.
        let flatFloor = contact.contactPoint.y < C.center.y && abs(contact.contactNormal.dy) > 0.99
        if arenaType == .vortex || flatFloor {
            floorContacts.insert(id)
        }
    }
    private func contain(_ ball: SKSpriteNode, body: SKPhysicsBody, paddleX: CGFloat, paddleY: CGFloat) {
        if arenaType == .hexagon {
            // Recover a ball forced through a flat side by simultaneous collisions.
            for normal in C.hexagonNormals {
                let point = ball.position
                let distance = (point.x - C.center.x) * normal.dx + (point.y - C.center.y) * normal.dy
                guard distance > config.hexagonApothem else { continue }
                let shift = distance - config.hexagonApothem + config.ballRadius + 0.5
                ball.position = CGPoint(x: point.x - normal.dx * shift, y: point.y - normal.dy * shift)
                let velocity = body.velocity
                let outward = velocity.dx * normal.dx + velocity.dy * normal.dy
                if outward > 0 {
                    body.velocity = CGVector(dx: velocity.dx - 2 * outward * normal.dx,
                                             dy: velocity.dy - 2 * outward * normal.dy)
                }
            }
            return
        }
        if arenaType == .piston {
            let bounds = square
            let point = ball.position
            // SpriteKit handles ordinary bounces. Recover balls forced through a slope by crowding.
            let slope = slopeClearance(point, inset: 0)
            if slope.gap < 0 {
                let normal = slope.normal
                ball.position = adjustedPosition(point)
                var velocity = body.velocity
                let speed = velocity.dx * normal.dx + velocity.dy * normal.dy
                if speed < 0 {
                    velocity.dx -= 2 * speed * normal.dx
                    velocity.dy -= 2 * speed * normal.dy
                    body.velocity = velocity
                }
                return
            }
            guard !bounds.contains(point) else { return }
            let interior = bounds.insetBy(dx: config.ballRadius, dy: config.ballRadius)
            ball.position = CGPoint(x: min(interior.maxX, max(interior.minX, point.x)),
                                    y: min(interior.maxY, max(interior.minY, point.y)))
            var velocity = body.velocity
            if point.x <= bounds.minX { velocity.dx = abs(velocity.dx) }
            if point.x >= bounds.maxX { velocity.dx = -abs(velocity.dx) }
            if point.y <= bounds.minY { velocity.dy = abs(velocity.dy) }
            if point.y >= bounds.maxY { velocity.dy = -abs(velocity.dy) }
            body.velocity = velocity
            return
        }
        var position = ball.position
        var velocity = body.velocity
        let inset = config.ballRadius + 0.5
        let centerClearance = (C.center.y - config.pivot.y) * paddleY
        var escaped = false

        // Recover balls pushed through the platform by a crowded fill.
        if arenaType == .vortex && position.y < config.spinnerFloorY(at: position.x) {
            position.y = config.spinnerFloorY(at: position.x) + inset
            velocity.dy = abs(velocity.dy)
            escaped = true
        }

        for side: CGFloat in [-1, 1] where arenaType == .round {
            let nx = -side * paddleX
            let clearance = (position.x - config.pivot.x) * nx + (position.y - config.pivot.y) * paddleY
            guard clearance < 0 else { continue }
            // Move toward the center, which is inside both paddle faces.
            let fraction = (inset - clearance) / (centerClearance - clearance)
            position.x += (C.center.x - position.x) * fraction
            position.y += (C.center.y - position.y) * fraction
            let inwardSpeed = velocity.dx * nx + velocity.dy * paddleY
            if inwardSpeed < 0 {
                velocity.dx -= 2 * inwardSpeed * nx
                velocity.dy -= 2 * inwardSpeed * paddleY
            }
            escaped = true
        }

        let dx = position.x - C.center.x
        let dy = position.y - C.center.y
        let limit = escaped ? config.arenaRadius - inset : config.arenaRadius
        let distanceSquared = dx * dx + dy * dy
        if distanceSquared > limit * limit {
            let distance = sqrt(distanceSquared)
            let nx = dx / distance
            let ny = dy / distance
            position = CGPoint(x: C.center.x + nx * (config.arenaRadius - inset),
                               y: C.center.y + ny * (config.arenaRadius - inset))
            let outwardSpeed = velocity.dx * nx + velocity.dy * ny
            if outwardSpeed > 0 {
                velocity.dx -= 2 * outwardSpeed * nx
                velocity.dy -= 2 * outwardSpeed * ny
            }
            escaped = true
        }
        if escaped {
            ball.position = position
            body.velocity = velocity
        }
    }
    private func resetBounceTracking() {
        lowBounces.removeAll()
        floorContacts.removeAll()
        landings.removeAll()
    }

    private func checkStationaryBounces(_ id: Int, at p: CGPoint, body: SKPhysicsBody) {
        // A moving ball can return to its original landing spot after a wall bounce.
        // Discard both histories during travel, even between floor contacts.
        guard abs(body.velocity.dx) <= 24 else {
            lowBounces[id] = nil
            landings[id] = nil
            return
        }
        if let streak = landings[id], abs(p.x - streak.anchorX) > bounceTolerance {
            landings[id] = nil
        }
        let reach = crusher?.outerRadius ?? config.arenaRadius / 2
        checkLowBounce(id, at: p, body: body, reach: reach)
        checkRepeatedLanding(id, at: p, body: body)
    }

    // Wait for SpriteKit to resolve the collision before redirecting the rebound.
    private func checkRepeatedLanding(_ id: Int, at p: CGPoint, body: SKPhysicsBody) {
        guard floorContacts.contains(id) else {
            if landings[id]?.airborne == false {
                let floor = arenaType == .piston ? square.minY : config.spinnerFloorY(at: p.x)
                if p.y > floor + config.ballRadius + 3 { landings[id]?.airborne = true }
            }
            return
        }
        let velocity = body.velocity
        guard velocity.dy > 0 else { return }
        guard var streak = landings[id] else {
            landings[id] = LandingStreak(anchorX: p.x)
            return
        }
        guard streak.airborne else { return }
        streak.count += 1
        streak.airborne = false
        if streak.count < 3 {
            landings[id] = streak
            return
        }
        landings[id] = nil
        lowBounces[id] = nil
        let speed = hypot(velocity.dx, velocity.dy)
        let angle = CGFloat.random(in: 15...30) * .pi / 180
        let inward: CGFloat = p.x < C.center.x ? 1 : -1
        body.velocity = CGVector(dx: inward * speed * sin(angle), dy: speed * cos(angle))
    }

    // Restore energy separately for balls that no longer bounce high enough.
    private func checkLowBounce(_ id: Int, at p: CGPoint, body: SKPhysicsBody, reach: CGFloat) {
        guard config.gravityEnabled, p.y < C.center.y - reach else {
            lowBounces[id] = nil
            return
        }
        guard let low = lowBounces[id], abs(p.x - low.anchorX) <= bounceTolerance else {
            lowBounces[id] = (elapsed, p.x)
            return
        }
        guard elapsed - low.since >= 1.5 else { return }
        let radius = config.ballRadius
        if arenaType == .piston {
            // Include sloped corners, but don't launch into a low piston head.
            guard p.y <= square.minY + radius + 3 || slopeClearance(p, inset: radius).gap <= 3 else { return }
            if abs(p.x - C.center.x) <= pistonHalfWidth + radius,
               pistonHead.position.y <= p.y + 2 * radius { return }
        } else {
            guard p.y <= config.spinnerFloorY(at: p.x) + radius + 3 else { return }
        }
        // Aim for the arena center using SpriteKit's gravity scale of 150 scene points per meter.
        let height = C.center.y - p.y
        let acceleration = abs(config.effectiveGravity) * 150
        let riseTime = sqrt(2 * height / max(1, acceleration))
        landings[id] = nil
        body.isResting = false
        body.velocity = CGVector(dx: (C.center.x - p.x) / riseTime, dy: 2 * height / riseTime)
        lowBounces[id] = nil
    }

    override func didSimulatePhysics() {
        defer { floorContacts.removeAll(keepingCapacity: true) }
        guard model?.phase == .running else { pending.removeAll(); return }
        if let warBoard {
            updateColorWars(warBoard)
            return
        }
        if let model, model.mode == .infection {
            updateInfection(model)
            if infection.finished { return }
        }
        if let model, model.mode == .notes, model.litNotes == model.noteCount {
            if model.litNotes == 64, balls.count == 1, firstCrush == nil, pending.isEmpty {
                model.unlock(.perfectHarmony)
            }
            pending.removeAll()
            finishTimedRun(at: runTime())
            return
        }
        let mode = model?.mode
        let paddleAngle = config.swingAngle + config.bladeHalfAngle
        let paddleX = cos(paddleAngle)
        let paddleY = sin(paddleAngle)
        // Use continuous collision checks when a ball can cross its radius in a frame.
        // Keep the original collision threshold even when ProMotion requests 120 Hz.
        // The display may deliver fewer frames than requested.
        let preciseSpeed = config.ballRadius * 60
        let preciseSpeedSquared = preciseSpeed * preciseSpeed
        let targetSpeedSquared = config.zeroGravityLaunchSpeed * config.zeroGravityLaunchSpeed
        for (id, ball) in balls where !pending.contains(id) {
            guard let body = ball.physicsBody else { continue }
            if let laser, laser.checksHits, let start = beforePhysics[id],
               laser.hits(from: start, to: ball.position, radius: config.ballRadius) {
                pending.insert(id)
                continue
            }
            if let crusher, let start = beforePhysics[id] {
                var position = ball.position
                var velocity = body.velocity
                if crusher.sweep(from: start, position: &position, velocity: &velocity, ballRadius: config.ballRadius) {
                    pending.insert(id)
                    continue
                }
                if position != ball.position { ball.position = position }
                if velocity != body.velocity { body.velocity = velocity }
            } else if pinched(ball.position) {
                pending.insert(id)
                continue
            }
            if border == nil { contain(ball, body: body, paddleX: paddleX, paddleY: paddleY) }
            if config.gravityEnabled && (arenaType == .piston || arenaType == .vortex) {
                checkStationaryBounces(id, at: ball.position, body: body)
            }
            if arenaType == .piston, pistonRiders.contains(id) {
                let offset = ball.position.x - C.center.x
                if abs(offset) >= pistonHalfWidth + config.ballRadius, offset * body.velocity.dx > 0 {
                    body.velocity = pistonExitVelocity(body.velocity)
                }
            }
            // Collisions can transfer speed between bodies even without gravity.
            let velocity = body.velocity
            let speedSquared = velocity.dx * velocity.dx + velocity.dy * velocity.dy
            let nextSpeedSquared = config.gravityEnabled ? speedSquared : targetSpeedSquared
            let requiresPrecision = nextSpeedSquared >= preciseSpeedSquared
            if body.usesPreciseCollisionDetection != requiresPrecision {
                body.usesPreciseCollisionDetection = requiresPrecision
            }
            if !config.gravityEnabled {
                if abs(speedSquared - targetSpeedSquared) > targetSpeedSquared * 0.000001 {
                    body.velocity = constantSpeedVelocity(velocity)
                }
            }
        }
        if let model, mode == .shockwave {
            updateChain(model)
            return
        }
        let ids=pending.sorted(); pending.removeAll()
        guard !ids.isEmpty else { return }
        elapsed = runTime()
        if let model, mode == .survival, elapsed >= model.survivalTarget {
            finishTimedRun(at: model.survivalTarget)
            return
        }
        #if DEBUG
        let crushStart = CACurrentMediaTime()
        let isFirstCrush = firstCrush == nil
        #endif
        var crushCount = 0
        var pickedBallWasCrushed = false
        let isLastBallStanding = mode == .lastBallStanding
        let pickedID = model?.survivorPick?.rawValue
        let palette: [UIColor]
        if let model, mode == .survival {
            palette = [C.survivalBallColor(level: model.survivalLevel)]
        } else {
            palette = isLastBallStanding ? C.survivorPalette : C.palette
        }
        for id in ids {
            guard balls.count<config.maximumBalls, let n=balls.removeValue(forKey:id) else { continue }
            #if !SURVIVAL_BENCHMARK
            trails[id] = nil
            #endif
            lowBounces[id] = nil
            landings[id] = nil
            crushCount += 1
            if isLastBallStanding, id == pickedID { pickedBallWasCrushed = true }
            emitParticles(at: n.position, color: palette[id % palette.count],
                          direction: .pi / 2, count: 7)
            n.physicsBody=nil; n.zPosition=4
            if laser != nil {
                n.removeFromParent()
            } else {
                n.run(squishAction)
            }
            if firstCrush == nil {
                firstCrush = elapsed
                model?.unlock(.firstCrush)
            }
            if (isLastBallStanding ? id == pickedID : id == 0), Achievement.qualifiesForInstantSquish(elapsed) {
                model?.unlock(.instantSquish)
            }
            if mode == .notes || (mode == .arenaFill && (arenaType == .vortex || laser != nil)) {
                let limit = mode == .notes ? GameModel.noteBallLimit : config.maximumBalls
                splitRadialBall(at: n.position, limit: limit)
            } else if mode == .arenaFill {
                if arenaType == .piston {
                    spawnFromPistonCorners()
                } else {
                    spawnFromPendulumCenter()
                }
            }
            #if !SURVIVAL_BENCHMARK
            if elapsed-lastFeedback>0.15 { if model?.haptics==true { feedback.impactOccurred(intensity:0.45); feedback.prepare() }; lastFeedback=elapsed }
            #endif
        }
        if crushCount > 0, soundEnabled { crushAudio.play(count: crushCount) }
        model?.balls = balls.count
        if mode == .arenaFill, balls.count >= GameConfiguration.ballLimit { model?.unlock(.overload) }
        if mode == .survival, balls.isEmpty {
            finishTimedRun(at: elapsed)
        } else if pickedBallWasCrushed {
            model?.showingSurvivorLoss = true
            pauseRun()
        } else if isLastBallStanding, balls.count <= 1 {
            finishLastBallStanding()
        } else if balls.count>=config.maximumBalls {
            elapsed = runTime(); accumulatedActiveTime = elapsed; activeRunStart = nil
            model?.finish(time:elapsed,count:balls.count,first:firstCrush); isPaused=true
            stopHum()
            laser?.silence()
        }
        #if DEBUG
        let crushCost = (CACurrentMediaTime()-crushStart)*1000
        if isFirstCrush || crushCost > 16.67 {
            logger.debug("Crush processing: \(crushCost, format: .fixed(precision: 1)) ms; first: \(isFirstCrush); balls: \(self.balls.count)")
        }
        #endif
    }
}

// MARK: - Laser

private extension LaserSettings {
    // The firing transient in laser.wav starts at 1.041 seconds.
    static let fireOffset = 1.041
    var chargeDuration: TimeInterval { min(interval, Self.fireOffset) }
}

private final class RotatingLaser {
    static let hubRadius: CGFloat = 16
    static let halfWidth: CGFloat = 3
    let node = SKNode()
    private let rotor = SKNode()
    private let beam = SKNode()
    private let sight = SKShapeNode()
    private let lens = SKShapeNode(circleOfRadius: 3.5)
    private let audio = GameSoundPlayer(resource: "laser", volume: 0.24)
    private var phase: TimeInterval = 0
    private var playing = false
    private var previousAngle: CGFloat = 0
    private var sweep: ClosedRange<CGFloat>?
    private(set) var angle: CGFloat = 0
    var checksHits: Bool { sweep != nil }

    init(radius: CGFloat) {
        node.position = C.center
        node.zPosition = 2
        let body = SKPhysicsBody(circleOfRadius: Self.hubRadius)
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.wall
        body.restitution = 1
        body.friction = 0
        node.physicsBody = body
        node.addChild(rotor)
        let violet = UIColor(red: 0.44, green: 0.23, blue: 1, alpha: 1)
        let ice = UIColor(red: 0.46, green: 0.84, blue: 1, alpha: 1)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: Self.hubRadius, y: 0))
        path.addLine(to: CGPoint(x: radius - 1, y: 0))
        sight.path = path.copy(dashingWithPhase: 0, lengths: [4, 6])
        sight.strokeColor = ice
        rotor.addChild(sight)
        beam.name = "laserBeam"
        rotor.addChild(beam)
        for (color, width, glow) in [(violet, Self.halfWidth * 2, CGFloat(7)), (ice, 3.5, 2), (.white, 1.6, 0)] {
            let line = SKShapeNode(path: path)
            line.strokeColor = color
            line.lineWidth = width
            line.glowWidth = glow
            line.blendMode = .add
            beam.addChild(line)
        }
        let flare = SKShapeNode(circleOfRadius: 4)
        flare.position.x = radius - 3
        flare.strokeColor = violet
        flare.fillColor = ice
        flare.glowWidth = 5
        beam.addChild(flare)

        let hub = SKShapeNode(circleOfRadius: Self.hubRadius)
        hub.fillColor = C.background
        hub.strokeColor = violet
        hub.lineWidth = 2
        hub.glowWidth = 2
        rotor.addChild(hub)
        let core = SKShapeNode(circleOfRadius: 8)
        core.fillColor = violet.withAlphaComponent(0.45)
        core.strokeColor = ice
        rotor.addChild(core)
        let barrel = SKShapeNode(rectOf: CGSize(width: 15, height: 8), cornerRadius: 2)
        barrel.position.x = 10
        barrel.fillColor = violet
        barrel.strokeColor = ice
        rotor.addChild(barrel)
        lens.fillColor = .white
        lens.strokeColor = ice
        lens.glowWidth = 3
        rotor.addChild(lens)
        reset()
    }

    func prepare(_ settings: LaserSettings, in group: DispatchGroup? = nil) {
        audio.prepareLaser(settings, in: group)
    }

    func silence() {
        if playing { audio.stop() }
        playing = false
    }

    func reset(keepAngle: Bool = false) {
        silence()
        if !keepAngle { angle = 0 }
        rotor.zRotation = angle
        phase = 0
        sweep = nil
        beam.isHidden = true
        sight.isHidden = true
        lens.setScale(1)
    }

    func advance(_ dt: TimeInterval, settings: LaserSettings, running: Bool, sound: Bool) {
        previousAngle = angle
        angle += CGFloat(dt * settings.degreesPerSecond * .pi / 180)
        rotor.zRotation = angle
        sweep = nil
        guard running, dt > 0 else { return }

        // Only test the portion of this physics step during which the beam was on.
        let period = settings.interval + settings.burst
        let end = phase + dt
        if end >= settings.interval {
            let startFraction = min(1, max(0, (settings.interval - phase) / dt))
            let endFraction = min(1, (period - phase) / dt)
            sweep = CGFloat(startFraction)...CGFloat(endFraction)
        }
        phase = end.truncatingRemainder(dividingBy: period)
        let live = phase >= settings.interval
        let lead = settings.chargeDuration
        let offset = phase - (settings.interval - lead)
        let warning = !live && offset >= 0
        // A single clip keeps the firing transient continuous with the charge.
        // Re-enter at the current offset after a pause, including mid-charge.
        if sound && offset >= 0 {
            if !playing || end >= period {
                audio.play(startTime: offset, restart: true)
                playing = true
            }
        } else {
            silence()
        }
        beam.isHidden = !live
        sight.isHidden = !warning
        let intensity = CGFloat(offset / lead)
        if warning { sight.alpha = 0.2 + intensity * 0.55 }
        lens.setScale(live ? 2 : (warning ? 1 + intensity : 1))
    }

    func hits(from start: CGPoint, to end: CGPoint, radius: CGFloat) -> Bool {
        guard let sweep else { return false }
        // In the beam's rotating frame the ray points along positive X.
        // Small substeps bound error at the rim and catch fast balls crossing the ray.
        let delta = angle - previousAngle
        let travel = hypot(end.x - start.x, end.y - start.y) + abs(delta) * C.sceneSize.width / 2
        let steps = max(1, Int(ceil(travel / (radius + Self.halfWidth))))
        for i in 0...steps {
            let t = sweep.lowerBound + (sweep.upperBound - sweep.lowerBound) * CGFloat(i) / CGFloat(steps)
            let a = previousAngle + delta * t
            let dx = start.x + t * (end.x - start.x) - C.center.x
            let dy = start.y + t * (end.y - start.y) - C.center.y
            let x = dx * cos(a) + dy * sin(a)
            let y = dy * cos(a) - dx * sin(a)
            let gap = max(0, Self.hubRadius - x)
            if gap * gap + y * y <= (radius + Self.halfWidth) * (radius + Self.halfWidth) { return true }
        }
        return false
    }
}

// MARK: - Shockwave

private struct Shockwave {
    let node: SKShapeNode
    let start: TimeInterval

    init(at point: CGPoint, time: TimeInterval, color: UIColor, radius: CGFloat) {
        start = time
        node = SKShapeNode(circleOfRadius: radius)
        node.position = point
        node.strokeColor = color
        node.fillColor = color.withAlphaComponent(0.14)
        node.glowWidth = 1.5
        node.lineWidth = 2
        node.setScale(0.1)
    }

    // The visible disc and the collision area expand and recede together.
    func update(at time: TimeInterval, duration: TimeInterval) -> Bool {
        let age = (time - start) / duration
        guard age < 1 else { node.removeFromParent(); return false }
        let fade = min(1, (1 - age) / 0.3)
        node.setScale(CGFloat(min(0.1 + age * 1.5, fade)))
        node.alpha = CGFloat(fade)
        return true
    }
}

private extension ArenaScene {
    func removeChainBall(_ id: Int) {
        balls.removeValue(forKey: id)?.removeFromParent()
        #if !SURVIVAL_BENCHMARK
        trails.removeValue(forKey: id)?.reset()
        #endif
    }

    func updateChain(_ model: GameModel) {
        let settings = model.chainSettings
        if let seed = chainSeed {
            // Expire a missed shot even when the last target never crosses its path.
            guard chainContact != nil || elapsed >= 5 else { return }
            removeChainBall(seed)
            chainSeed = nil
        }

        waves.removeAll { !$0.update(at: elapsed, duration: settings.duration) }
        var hits = [Int]()
        for (id, ball) in balls {
            if id == chainContact || waves.contains(where: { wave in
                let dx = ball.position.x - wave.node.position.x
                let dy = ball.position.y - wave.node.position.y
                let reach = config.ballRadius + CGFloat(settings.radius) * wave.node.xScale
                return dx * dx + dy * dy <= reach * reach
            }) {
                hits.append(id)
            }
        }
        chainContact = nil

        if !hits.isEmpty {
            for id in hits.sorted() {
                guard let point = balls[id]?.position else { continue }
                removeChainBall(id)
                let color: UIColor
                switch settings.count - balls.count {
                case 1...9: color = .systemBlue
                case 10...24: color = .systemPurple
                case 25...49: color = .systemPink
                default: color = .systemOrange
                }
                let wave = Shockwave(at: point, time: elapsed, color: color, radius: CGFloat(settings.radius))
                particleLayer.addChild(wave.node)
                waves.append(wave)
            }
            model.chainTargetsCleared = settings.count - balls.count
            if model.earnsShockwave { model.unlock(.shockwave) }
            model.balls = balls.count
            // Play one rising tone per physics step, even when several discs overlap.
            if soundEnabled, !chainTones.isEmpty {
                let progress = Double(model.chainTargetsCleared - 1) / Double(settings.count - 1)
                let index = Int((sqrt(progress) * Double(chainTones.count - 1)).rounded())
                chainTones[index].play(restart: true)
                if model.chainTargetsLeft == 0 { chainBass.play() }
            }
        }
        guard waves.isEmpty else { return }
        model.balls = balls.count
        finishTimedRun(at: elapsed)
    }
}

// AVAudioPlayer and all potentially blocking audio operations stay off the render thread.
private final class GameSoundPlayer {
    private let queue = DispatchQueue(label: "vibeball.sound", qos: .userInitiated)
    private let resource: String
    private let volume: Float
    private let maximumPops: Int
    private var players: [AVAudioPlayer] = []
    private static let burstLimit = 4
    private var extraSingles: [AVAudioPlayer] = []
    private var activeBursts: [(player: AVAudioPlayer, count: Int)] = []
    private var playingIndex: Int?
    private let gate: DispatchSemaphore

    init(resource: String, volume: Float, maximumPops: Int = 1) {
        self.resource = resource
        self.volume = volume
        self.maximumPops = maximumPops
        gate = DispatchSemaphore(value: maximumPops > 1 ? Self.burstLimit : 1)
    }

    // Only read after the preparation group completes. Playback never changes the array.
    var isPrepared: Bool { players.count == maximumPops }

    func prepare(in group: DispatchGroup) {
        queue.async(group: group) { [weak self] in
            guard let self, self.players.isEmpty, let url = Bundle.main.url(forResource: self.resource, withExtension: "wav"),
                  let singlePop = try? AVAudioPlayer(contentsOf: url) else { return }
            singlePop.volume = self.volume
            guard singlePop.prepareToPlay() else { return }
            self.players = [singlePop]
            guard self.maximumPops > 1,
                  let file = try? AVAudioFile(forReading: url),
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil,
                  let samples = buffer.floatChannelData?[0] else { return }
            let source = Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
            let rate = Int(file.processingFormat.sampleRate)
            for count in 2...self.maximumPops {
                let data = self.mixedPops(source, sampleRate: rate, count: count)
                guard let player = try? AVAudioPlayer(data: data) else { break }
                player.volume = self.volume
                guard player.prepareToPlay() else { return }
                self.players.append(player)
            }
            // Single crushes often arrive just one frame apart.
            for _ in 1..<Self.burstLimit {
                guard let player = try? AVAudioPlayer(contentsOf: url), player.prepareToPlay() else { break }
                player.volume = self.volume
                self.extraSingles.append(player)
            }
        }
    }

    func prepareAmbient(in group: DispatchGroup) {
        queue.async(group: group) { [weak self] in
            guard let self, let data = Self.ambientLoop,
                  let player = try? AVAudioPlayer(data: data) else { return }
            player.numberOfLoops = -1
            player.volume = 0
            if player.prepareToPlay() { self.players = [player] }
        }
    }

    // Cache the rendered loop across scenes. No modulation runs on the physics thread.
    private static let ambientLoop: Data? = {
        guard let url = Bundle.main.url(forResource: "electric-hum", withExtension: "wav"),
              let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil,
              let source = buffer.floatChannelData?[0] else { return nil }
        let rate = Int(file.processingFormat.sampleRate)
        let start = rate * 3 / 5
        let overlap = rate / 8
        guard Int(buffer.frameLength) >= start + rate + overlap else { return nil }
        // Blend the steady middle of the recording, skipping its attack and tail.
        var cycle = Array(UnsafeBufferPointer(start: source + start, count: rate))
        for i in 0..<overlap {
            let angle = Float(i) / Float(overlap) * .pi / 2
            cycle[i] = source[start + rate + i] * cos(angle) + cycle[i] * sin(angle)
        }
        cycle.append(cycle[0])
        let frames = 12 * rate
        let samples: [Float] = (0..<frames).map { i in
            let phase = 2 * Double.pi * Double(i) / Double(frames)
            // A smooth time offset shifts pitch by ±1.5%.
            let offset = Double(i) + Double(rate) * 0.014 * sin(2 * phase)
            let index = Int(offset) % rate
            let fraction = Float(offset - floor(offset))
            return cycle[index] + fraction * (cycle[index + 1] - cycle[index])
        }
        return waveData(samples, sampleRate: rate)
    }()

    private func mixedPops(_ source: [Float], sampleRate: Int, count: Int) -> Data {
        var start = 0
        var mix: [Float] = []
        for pop in 0..<count {
            let pitch = 1 + Float((pop * 3) % 7 - 3) * 0.045
            let gain = 1 - Float(pop % 3) * 0.12
            // Stagger attacks without stretching a large crush into a long rattle.
            if pop > 0 { start += sampleRate * (4 + (pop * 3 % 5)) / 1_000 }
            let frames = Int(Float(source.count) / pitch)
            if start + frames > mix.count {
                mix.append(contentsOf: repeatElement(0, count: start + frames - mix.count))
            }
            for frame in 0..<frames {
                let offset = Float(frame) * pitch
                let index = Int(offset)
                let fraction = offset - Float(index)
                let next = source[min(index + 1, source.count - 1)]
                mix[start + frame] += gain * (source[index] + fraction * (next - source[index]))
            }
        }
        return Self.waveData(mix, sampleRate: sampleRate)
    }

    func prepareLaser(_ settings: LaserSettings, in group: DispatchGroup?) {
        queue.async(group: group) { [weak self] in
            guard let self,
                  let url = Bundle.main.url(forResource: resource, withExtension: "wav"),
                  let data = Self.laserData(from: url, settings: settings),
                  let player = try? AVAudioPlayer(data: data), player.prepareToPlay() else { return }
            player.volume = volume
            players = [player]
            playingIndex = nil
        }
    }

    static func laserData(from url: URL, settings: LaserSettings) -> Data? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat
        let rate = format.sampleRate
        let channels = Int(format.channelCount)
        // Keep the end of the charge for rapid fire and trim the decay to beam length.
        let start = LaserSettings.fireOffset - settings.chargeDuration
        file.framePosition = AVAudioFramePosition((start * rate).rounded())
        let frames = Int(((settings.chargeDuration + settings.burst) * rate).rounded())
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              (try? file.read(into: buffer)) != nil, buffer.frameLength == frames,
              let samples = buffer.floatChannelData else { return nil }
        let fadeIn = Float(rate * 0.008)
        let fadeOut = Float(rate * min(0.08, settings.burst * 0.3))
        var mix = [Float]()
        mix.reserveCapacity(frames * channels)
        for frame in 0..<frames {
            let gain = min(1, Float(frame) / fadeIn, Float(frames - 1 - frame) / fadeOut)
            for channel in 0..<channels { mix.append(samples[channel][frame] * gain) }
        }
        return waveData(mix, sampleRate: Int(rate), channels: channels)
    }

    func prepareNote(index: Int, decay: Double = 12, drop: Double = 0, in group: DispatchGroup) {
        queue.async(group: group) { [weak self] in
            guard let self else { return }
            let rate = 44100
            let frequency = 220 * pow(2.0, Double(index) / 12)
            var samples = [Float]()
            for frame in 0..<(rate / 2) {
                let t = Double(frame) / Double(rate)
                // Integrate a brief downward frequency sweep for the arena-clear impact.
                let cycles = drop == 0 ? 0 : drop * 0.025 * (1 - exp(-t / 0.025))
                let phase = 2 * Double.pi * (frequency * t + cycles)
                let envelope = min(1, t * 200) * exp(-decay * t)
                samples.append(Float(envelope * (sin(phase) + 0.2 * sin(2 * phase))))
            }
            let data = Self.waveData(samples, sampleRate: rate)
            guard let player = try? AVAudioPlayer(data: data), player.prepareToPlay() else { return }
            player.volume = self.volume
            self.players = [player]
        }
    }

    private static func waveData(_ mix: [Float], sampleRate: Int, channels: Int = 1) -> Data {
        let peak = mix.reduce(Float(1)) { max($0, abs($1)) }
        let byteCount = UInt32(mix.count * 2)
        var data = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
            var bytes = value.littleEndian
            withUnsafeBytes(of: &bytes) { data.append(contentsOf: $0) }
        }
        append(UInt32(36) + byteCount)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(channels))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * channels * 2))
        append(UInt16(channels * 2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(byteCount)
        for sample in mix { append(Int16(sample / peak * Float(Int16.max))) }
        return data
    }

    func fadeAmbient(to gain: Float, duration: TimeInterval) {
        queue.async { [self] in
            guard let player = players.first else { return }
            if !player.isPlaying {
                player.volume = 0
                guard player.play() else { return }
                playingIndex = 0
            }
            player.setVolume(volume * gain, fadeDuration: duration)
        }
    }

    func stop() {
        queue.async { [self] in
            guard let playingIndex else { return }
            players[playingIndex].stop()
            self.playingIndex = nil
        }
    }

    // Called only on the audio queue. Prefer the closest smaller mix over
    // interrupting a burst of the same size that is still ringing out.
    private func playBurst(count: Int) {
        activeBursts.removeAll { !$0.player.isPlaying }
        let requested = min(count, players.count)
        if activeBursts.count == Self.burstLimit {
            guard let smallest = activeBursts.indices.min(by: { activeBursts[$0].count < activeBursts[$1].count }),
                  activeBursts[smallest].count < requested else { return }
            activeBursts.remove(at: smallest).player.stop()
        }
        let index = (0..<requested).reversed().first { !players[$0].isPlaying }
        guard let player = index.map({ players[$0] }) ?? extraSingles.first(where: { !$0.isPlaying }) else { return }
        player.currentTime = 0
        if player.play() { activeBursts.append((player, (index ?? 0) + 1)) }
    }

    func play(count: Int = 1, startTime: TimeInterval = 0, restart: Bool = false) {
        // Never wait on the main thread or build a backlog of stale sounds.
        guard count > 0, gate.wait(timeout: .now()) == .success else { return }
        queue.async { [self] in
            defer { gate.signal() }
            guard !players.isEmpty else { return }
            if maximumPops > 1 {
                playBurst(count: count)
                return
            }
            let index = min(count, players.count) - 1
            if let playingIndex, players[playingIndex].isPlaying {
                guard restart || index > playingIndex else { return }
                players[playingIndex].stop()
            }
            let player = players[index]
            player.currentTime = startTime
            if player.play() { playingIndex = index }
        }
    }
}

extension GameModel.Arena {
    func noteVertices(in box: CGRect) -> [CGPoint] {
        let sides: Int
        switch self {
        case .square: sides = 4
        case .octagon: sides = 8
        case .circle, .vortex, .laser: sides = 128 // Keep chord error below 0.06 scene points.
        case .round, .piston, .hexagon: preconditionFailure("Expected a Soundwave arena")
        }
        let halfAngle = CGFloat.pi / CGFloat(sides)
        let radius = box.width / (2 * cos(halfAngle))
        return (0..<sides).map { i in
            let angle = CGFloat(2 * i - 1) * halfAngle
            return CGPoint(x: box.midX + radius * sin(angle), y: box.midY + radius * cos(angle))
        }
    }
}

// Each edge occupies one unit along the perimeter.
private final class NoteBorder {
    let node = SKNode()
    let vertices: [CGPoint]
    let count: Int
    private var strips: [SKShapeNode] = []
    private var labels: [SKLabelNode] = []
    private var tones: [GameSoundPlayer] = []
    private var lit = Set<Int>()
    var ready: Bool { tones.allSatisfy { $0.isPrepared } }

    init(arena: GameModel.Arena, box: CGRect, count: Int, group: DispatchGroup) {
        self.count = count
        vertices = arena.noteVertices(in: box)
        let outline = CGMutablePath()
        outline.addLines(between: vertices)
        outline.closeSubpath()
        let wall = SKPhysicsBody(edgeLoopFrom: outline)
        wall.categoryBitMask = PhysicsCategory.wall
        wall.contactTestBitMask = PhysicsCategory.ball
        wall.friction = 0
        wall.restitution = 1
        node.physicsBody = wall
        let span = CGFloat(vertices.count) / CGFloat(count)
        let gap = 2 / hypot(vertices[1].x - vertices[0].x, vertices[1].y - vertices[0].y)
        for i in 0..<count {
            let start = CGFloat(i) * span
            let end = start + span
            let path = CGMutablePath()
            path.move(to: point(start + gap))
            for corner in 1..<vertices.count where CGFloat(corner) > start + gap && CGFloat(corner) < end - gap {
                path.addLine(to: vertices[corner])
            }
            path.addLine(to: point(end - gap))
            let strip = SKShapeNode(path: path)
            strip.lineWidth = 7
            node.addChild(strip)
            strips.append(strip)

            let label = SKLabelNode(text: "♪")
            label.fontName = "HelveticaNeue-Bold"
            label.fontSize = count > 48 ? 13 : 17
            label.verticalAlignmentMode = .center
            let p = point(start + span / 2)
            label.position = CGPoint(x: box.midX + (p.x - box.midX) * 0.91,
                                     y: box.midY + (p.y - box.midY) * 0.91)
            node.addChild(label)
            labels.append(label)
            let tone = GameSoundPlayer(resource: "note", volume: 0.4)
            // Separate players let pads with the same pitch ring simultaneously.
            #if !SURVIVAL_BENCHMARK
            tone.prepareNote(index: i % 16, in: group)
            #endif
            tones.append(tone)
        }
        reset()
    }

    private func point(_ position: CGFloat) -> CGPoint {
        let side = Int(position)
        let a = vertices[side % vertices.count], b = vertices[(side + 1) % vertices.count]
        let t = position - CGFloat(side)
        return CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
    }

    func reset() {
        lit.removeAll()
        for i in strips.indices {
            strips[i].strokeColor = UIColor(white: 0.33, alpha: 1)
            strips[i].glowWidth = 0
            labels[i].fontColor = .lightGray
        }
    }

    func hit(_ p: CGPoint, model: GameModel, soundEnabled: Bool) {
        var nearest = CGFloat.infinity
        var position: CGFloat = 0
        for i in vertices.indices {
            let a = vertices[i], b = vertices[(i + 1) % vertices.count]
            let dx = b.x - a.x, dy = b.y - a.y
            let projection = ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy)
            let t = min(1, max(0, projection))
            let distance = hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
            if distance < nearest {
                nearest = distance
                position = CGFloat(i) + t
            }
        }
        let index = Int(position * CGFloat(count) / CGFloat(vertices.count)) % count
        guard lit.insert(index).inserted else { return }
        let color = UIColor(hue: CGFloat(index) / CGFloat(count), saturation: 0.72, brightness: 1, alpha: 1)
        strips[index].strokeColor = color
        strips[index].glowWidth = 4
        labels[index].fontColor = color
        model.litNotes = lit.count
        if soundEnabled { tones[index].play() }
    }
}

// Two mirrored S curves rotate around the same pin. The collision segments
// use the same centerline as the luminous strokes, including their round tips.
private final class SpinningCrusher {
    let node = SKNode()
    private let arms = [SKNode(), SKNode()]
    private var halos: [SKShapeNode] = []
    private let points: [CGPoint]
    private let radius: CGFloat
    private let hubRadius: CGFloat
    let outerRadius: CGFloat
    var speed: CGFloat = 1.25
    private(set) var angle: CGFloat = 0
    private let start = -CGFloat.pi / 3

    init(center: CGPoint, scale: CGFloat = 1, baseGlow: CGFloat = 1.5) {
        let arcRadius = 39 * scale
        radius = 3 * scale
        hubRadius = 11 * scale
        outerRadius = 2 * arcRadius + radius
        var curve = [CGPoint]()
        for i in -32...32 {
            let t = CGFloat(i) * .pi / 32
            let y = arcRadius * (1 - cos(t))
            curve.append(CGPoint(x: arcRadius * sin(t), y: i < 0 ? -y : y))
        }
        points = curve
        node.position = center
        let path = CGMutablePath()
        path.addLines(between: curve)
        for (i, arm) in arms.enumerated() {
            arm.xScale = i == 0 ? 1 : -1
            arm.zPosition = CGFloat(i) * 0.2
            node.addChild(arm)
            let rim = SKShapeNode(path: path)
            rim.lineCap = .round
            rim.lineWidth = radius * 2
            rim.strokeColor = UIColor(red: 0.91, green: 0.57, blue: 0.33, alpha: 1)
            rim.glowWidth = baseGlow * scale
            arm.addChild(rim)
            let core = SKShapeNode(path: path)
            core.lineWidth = 2.3 * scale
            core.lineCap = .round
            core.strokeColor = .white
            core.zPosition = 0.1
            arm.addChild(core)
        }
        let hub = SKShapeNode(circleOfRadius: hubRadius)
        hub.fillColor = UIColor(white: 0.12, alpha: 1)
        hub.strokeColor = .darkGray
        hub.zPosition = 0.5
        node.addChild(hub)
        rotate(to: start)
    }

    func fadeGlow(to gain: CGFloat, duration: TimeInterval) {
        // Only Vortex creates halos. Animate opacity so the paths stay fixed as the arms spin.
        if halos.isEmpty {
            let path = CGMutablePath()
            path.addLines(between: points)
            halos = arms.map { arm in
                let halo = SKShapeNode(path: path)
                halo.lineCap = .round
                halo.lineWidth = radius * 2
                halo.strokeColor = UIColor(red: 1, green: 0.55, blue: 0.18, alpha: 1)
                halo.glowWidth = radius * 5
                halo.blendMode = .add
                halo.zPosition = -0.3
                halo.alpha = 0
                arm.addChild(halo)
                return halo
            }
        }
        for halo in halos {
            halo.run(.fadeAlpha(to: gain, duration: duration), withKey: "hum")
        }
    }

    func clearGlow() {
        for halo in halos {
            halo.removeAction(forKey: "hum")
            halo.alpha = 0
        }
    }

    func rotate(to angle: CGFloat? = nil) {
        self.angle = angle ?? start
        arms[0].zRotation = self.angle
        arms[1].zRotation = -self.angle
    }

    private struct Contact {
        let gap: CGFloat
        let nx, ny: CGFloat
        let speed: CGFloat
    }

    private func contacts(_ p: CGPoint, ballRadius: CGFloat) -> [Contact] {
        let x = p.x - node.position.x, y = p.y - node.position.y
        let distance = hypot(x, y)
        guard distance < outerRadius + ballRadius else { return [] }
        // Correcting a penetration can push the ball into the other arm.
        // Keep that opposing contact even when it is still a full clearance away.
        let clearance = radius + ballRadius
        var result = [Contact]()
        if distance < hubRadius + ballRadius + clearance {
            result.append(Contact(gap: distance - hubRadius - ballRadius,
                                  nx: distance > 0 ? x / distance : 1,
                                  ny: distance > 0 ? y / distance : 0, speed: 0))
        }
        let c = cos(angle), s = sin(angle)
        for sign: CGFloat in [1, -1] {
            // Undo each arm's rotation and reflection before projecting onto the curve.
            let u = sign * x * c + y * s
            let v = -sign * x * s + y * c
            var best = CGFloat.infinity
            var dx: CGFloat = 0, dy: CGFloat = 0
            for i in 1..<points.count {
                let a = points[i - 1], b = points[i]
                let ex = b.x - a.x, ey = b.y - a.y
                let t = min(1, max(0, ((u - a.x) * ex + (v - a.y) * ey) / (ex * ex + ey * ey)))
                let rx = u - a.x - t * ex, ry = v - a.y - t * ey
                let squared = rx * rx + ry * ry
                if squared < best {
                    best = squared
                    dx = rx
                    dy = ry
                }
            }
            let d = sqrt(best)
            guard d < 2 * clearance else { continue }
            let nx = d > 0 ? sign * (dx * c - dy * s) / d : sign
            let ny = d > 0 ? (dx * s + dy * c) / d : 0
            result.append(Contact(gap: d - radius - ballRadius, nx: nx, ny: ny,
                                  speed: sign * speed * (x * ny - y * nx)))
        }
        return result
    }

    func allows(_ p: CGPoint, ballRadius: CGFloat) -> Bool {
        contacts(p, ballRadius: ballRadius).allSatisfy { $0.gap > 1 }
    }

    func advance(_ dt: CGFloat) {
        rotate(to: (angle + dt * speed).truncatingRemainder(dividingBy: 2 * .pi))
    }

    // SpriteKit advances balls after the arms move. Stop at the first impact,
    // even if a slow frame or another ball pushes the center across a stroke.
    func sweep(from start: CGPoint, position: inout CGPoint, velocity: inout CGVector, ballRadius: CGFloat) -> Bool {
        let dx = position.x - start.x, dy = position.y - start.y
        let steps = max(1, Int(ceil(hypot(dx, dy) / (ballRadius * 0.5))))
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let sample = CGPoint(x: start.x + dx * t, y: start.y + dy * t)
            var corrected = sample
            if resolve(position: &corrected, velocity: &velocity, ballRadius: ballRadius) {
                position = sample
                return true
            }
            if corrected != sample {
                position = corrected
                break
            }
        }
        return false
    }

    func resolve(position: inout CGPoint, velocity: inout CGVector, ballRadius: CGFloat) -> Bool {
        let hits = contacts(position, ballRadius: ballRadius)
        for hit in hits where hit.gap <= 0 {
            // Only opposing surfaces moving together can crush a ball.
            for other in hits where hit.nx * other.nx + hit.ny * other.ny < -0.4 {
                if hit.speed + other.speed > 0 && hit.gap + other.gap <= 0 { return true }
            }
            position.x -= hit.gap * hit.nx
            position.y -= hit.gap * hit.ny
            let approach = velocity.dx * hit.nx + velocity.dy * hit.ny - hit.speed
            if approach < 0 {
                velocity.dx -= 2 * approach * hit.nx
                velocity.dy -= 2 * approach * hit.ny
            }
        }
        return false
    }
}
