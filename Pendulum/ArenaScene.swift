import SpriteKit
import UIKit
import AVFoundation
import QuartzCore
import os

typealias C = GameConfiguration

final class ArenaScene: SKScene, SKPhysicsContactDelegate {
    private weak var model: GameModel?
    private var config: GameConfiguration
    private let arenaLayer = SKNode()
    private let arenaType: GameModel.Arena
    private let obstacles: [ArenaObstacle]
    private var obstaclePlacementMasks: [CGPath] = []
    private let blade = SKShapeNode()
    private let pistonHead = SKShapeNode()
    private let pistonRod = SKSpriteNode(color: C.outline, size: .zero)
    private var pistonThickness: CGFloat { config.piston.thickness }
    private let pistonTopHold: TimeInterval = 0.35
    private var pistonCanCrush = false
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
    private var launchTouch: UITouch?
    private let launchDeadZone: CGFloat = 6
    private var balls: [Int: SKSpriteNode] = [:]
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
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Pendulum", category: "FrameTiming")
    private var lastStallLog: TimeInterval = -.infinity
    private var frameStart: TimeInterval = 0
    #endif
    private var lastTime: Double?
    private var firstCrush: Double?
    private var lastPublish: Double = 0
    private var lastFeedback: Double = -10
    private var preparedBall: SKSpriteNode?
    private static let ballTextures = C.survivorPalette.map { makeBallTexture(color: $0) }
    private let preparation = DispatchGroup()
    private var firstFrameComplete = false
    private let crushAudio = GameSoundPlayer(resource: "pop", volume: 0.22, maximumPops: 10)
    private let hammerAudio = GameSoundPlayer(resource: "soft-hammer-thud", volume: 0.30)
    private let whooshAudio = GameSoundPlayer(resource: "whoosh", volume: 0.22)
    private var lastWhooshImpact: Int?
    private var bladeAngle: CGFloat = 0
    private var closingSide: CGFloat = 0
    private var pinchWallNormal = CGVector.zero
    private var pinchBladeNormal = CGVector.zero
    private var previousPinchBladeNormal = CGVector.zero
    private var pinchGapIsNarrow = false
    private var pending: Set<Int> = []
    private lazy var feedback = UIImpactFeedbackGenerator(style: .soft)
    private var configured = false
    private var active = true
    init(model: GameModel) {
        self.model = model
        self.config = model.arenaConfiguration
        self.arenaType = model.arenaType
        self.obstacles = model.arenaObstacles
        super.init(size: C.sceneSize)
        scaleMode = .aspectFit
        backgroundColor = C.background
    }
    required init?(coder: NSCoder) { fatalError("Use init(model:)") }
    override func didMove(to view: SKView) {
        guard !configured else { return }; configured = true
        // Load in parallel with scene attachment, even when playback is muted.
        preparation.enter()
        SKTexture.preload(Self.ballTextures) { [preparation] in preparation.leave() }
        for sound in [crushAudio, hammerAudio, whooshAudio] {
            sound.prepare(in: preparation)
        }
        view.preferredFramesPerSecond = 60
        physicsWorld.gravity = CGVector(dx: 0, dy: config.effectiveGravity)
        physicsWorld.contactDelegate = self
        addChild(arenaLayer)
        if arenaType == .piston { setupPistonArena() } else { setupArena() }
        setupObstacles()
        particleLayer.zPosition = 5
        addChild(particleLayer)
        launchGuide.zPosition = 6
        launchGuide.lineWidth = 2
        launchGuide.isHidden = true
        addChild(launchGuide)
        preparedBall = makeBall(texture: Self.ballTextures[0])
    }
    override func didFinishUpdate() {
        // SpriteKit has now stepped the configured physics world at least once.
        guard !firstFrameComplete else { return }
        firstFrameComplete = true
        preparation.notify(queue: .main) { [weak self] in self?.finishPreparing() }
    }
    private func finishPreparing() {
        guard view != nil, let model, model.arenaType == arenaType,
              model.arenaConfiguration == config, model.arenaObstacles == obstacles else { return }
        guard crushAudio.isPrepared, hammerAudio.isPrepared, whooshAudio.isPrepared else {
            model.audioPreparationFailed = true
            return
        }
        prepareHaptics()
        resourcesReady = true
        model.resourcesReady = true
    }
    private func prepareHaptics() {
        guard model?.haptics == true else { return }
        feedback.prepare()
        lastHapticPreparation = CACurrentMediaTime()
    }
    private func runTime(at now: TimeInterval = CACurrentMediaTime()) -> TimeInterval {
        accumulatedActiveTime + (activeRunStart.map { max(0, now - $0) } ?? 0)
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
    private func setupArena() {
        let ring = SKShapeNode(circleOfRadius: config.arenaRadius)
        ring.position = C.center; ring.strokeColor = C.outline; ring.lineWidth = 2; ring.glowWidth = 2
        ring.fillColor = UIColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1)
        ring.zPosition = -3
        ring.physicsBody = SKPhysicsBody(edgeLoopFrom: CGPath(ellipseIn: CGRect(x: -config.arenaRadius,y: -config.arenaRadius,width: config.arenaRadius*2,height: config.arenaRadius*2), transform: nil))
        ring.physicsBody?.categoryBitMask = PhysicsCategory.wall; ring.physicsBody?.restitution = 1; ring.physicsBody?.friction = 0
        arenaLayer.addChild(ring)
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
        for r: CGFloat in [15, 9] { let line = SKShapeNode(circleOfRadius:r); line.strokeColor = .gray; line.lineWidth = 1.5; hub.addChild(line) }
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
            node.fillColor = C.background
            node.strokeColor = C.outline
            node.lineWidth = 1.5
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
    private static func makeBallTexture(color: UIColor) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32,height: 32)).image { ctx in
            let c = ctx.cgContext; let mid = CGPoint(x:16,y:16)
            c.setShadow(offset:.zero,blur:6,color:color.cgColor); c.setFillColor(color.cgColor); c.fillEllipse(in:CGRect(x:8,y:8,width:16,height:16)); c.setShadow(offset:.zero,blur:0,color:nil)
            c.setFillColor(UIColor.white.withAlphaComponent(0.65).cgColor); c.fillEllipse(in:CGRect(x:mid.x-5,y:mid.y-5,width:5,height:5))
        }
        return SKTexture(image:image)
    }
    private func spawn(at p: CGPoint, velocity: CGVector = .zero) {
        guard balls.count < config.maximumBalls else { return }
        let id = nextID; nextID += 1
        let textures = Self.ballTextures
        let paletteCount = model?.mode == .lastBallStanding ? textures.count : C.palette.count
        let ball = (id == 0 ? preparedBall : nil) ?? makeBall(texture: textures[id % paletteCount])
        if id == 0 { preparedBall = nil }
        ball.position = p
        ball.name = "ball\(id)"
        ball.physicsBody?.velocity = config.gravityEnabled ? velocity : constantSpeedVelocity(velocity)
        addChild(ball)
        balls[id] = ball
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
        guard !obstaclePlacementMasks.contains(where: { $0.contains(p) }) else { return false }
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
    private var canPlaceBall: Bool {
        active && resourcesReady && model?.phase == .ready && model?.mode != .lastBallStanding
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
        let gain = isDrag ? min(3, 210 / distance) : 0
        let velocity = isDrag ? CGVector(dx: pull.dx * gain, dy: pull.dy * gain) : config.initialVelocity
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
        launchGuide.strokeColor = valid(launchGuide.position) ? .white : .systemRed
        launchGuide.isHidden = false
    }
    private func clearLaunchGuide() {
        launchTouch = nil
        launchGuide.isHidden = true
    }
    func startLastBallStanding() {
        guard active, resourcesReady, let model, model.phase == .ready,
              model.mode == .lastBallStanding, model.survivorPick != nil else { return }
        let colors = SurvivorColor.allCases
        let slots = colors.indices.shuffled()
        let spacing = arenaType == .piston ? square.width / 7 : config.ballRadius * 2 + 4
        for slot in slots {
            let offset = CGFloat(slot) - CGFloat(colors.count - 1) / 2
            let startY = arenaType == .piston ? C.center.y : config.pivot.y + config.bladeLength + config.ballRadius + 14
            let point = CGPoint(x: C.center.x + offset * spacing, y: startY)
            let angle = CGFloat.random(in: (-CGFloat.pi / 3)...(CGFloat.pi / 3))
            let launchSpeed: CGFloat = 65
            let velocity = CGVector(dx: sin(angle) * launchSpeed, dy: cos(angle) * launchSpeed)
            spawn(at: point, velocity: velocity)
        }
        beginRun()
    }
    private func beginRun() {
        elapsed = 0
        accumulatedActiveTime = 0
        activeRunStart = CACurrentMediaTime()
        firstCrush = nil
        lastPublish = 0
        lastFeedback = -10
        model?.balls = balls.count
        model?.phase = .running
    }
    // Settings suspends playback. Keep the scene, ball identities and run clock intact.
    func updatePhysics(_ next: GameConfiguration) {
        let old = config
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
        for ball in balls.values {
            let velocity = ball.physicsBody?.velocity ?? .zero
            if resize {
                ball.size = CGSize(width: next.ballRadius * 4, height: next.ballRadius * 4)
                ball.physicsBody = makeBallBody()
            }
            if reshape || resize {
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
        model?.phase = .finished
        updatePlayback()
    }
    private func finishSurvival(at time: TimeInterval) {
        elapsed = time
        accumulatedActiveTime = time
        activeRunStart = nil
        model?.elapsed = time
        model?.phase = .finished
        updatePlayback()
    }
    private func updatePlayback() {
        let shouldRun = active && model?.phase == .running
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
        clearLaunchGuide()
        for b in children where b.name?.hasPrefix("ball") == true { b.removeFromParent() }; balls.removeAll(); pending.removeAll(); nextID=0; elapsed=0; clock=0; lastTime=nil; firstCrush=nil; lastPublish=0; lastFeedback = -10; bladeAngle=0; blade.zRotation=0
        closingSide = 0
        pistonCanCrush = false
        if arenaType == .piston { positionPiston(face: raisedFace) }
        lastWhooshImpact = nil
        particleLayer.removeAllChildren()
        preparedBall = makeBall(texture: Self.ballTextures[0])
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
        guard model?.phase == .running, model?.sound == true else { return }
        let whooshPeak: TimeInterval = 0.52
        guard remaining > 0, remaining <= whooshPeak, lastWhooshImpact != impact else { return }
        lastWhooshImpact = impact
        whooshAudio.play(startTime: whooshPeak - remaining, restart: true)
    }
    private func advancePiston() {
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

        if oldFace > bounds.minY, descent == 1, ascent == 0 {
            for side: CGFloat in [-1, 1] {
                let point = CGPoint(x: C.center.x + side * pistonHalfWidth, y: bounds.minY + 2)
                emitParticles(at: point, color: .white, direction: .pi / 2 - side * 0.55, count: 8)
            }
            if model?.sound == true { hammerAudio.play() }
        }
        sweepPiston(from: oldFace, to: face)
    }
    private func sweepPiston(from oldFace: CGFloat, to face: CGFloat) {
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
        if arenaType == .piston {
            if running {
                clock += dt
                advancePiston()
            }
        } else {
            clock += dt
            bladeAngle = hammerAngle(at: clock)
            playWhooshBeforeImpact()
            closingSide = bladeAngle>old ? 1 : bladeAngle<old ? -1 : 0
            if closingSide == 0, abs(bladeAngle) == config.swingAngle {
                closingSide = bladeAngle > 0 ? 1 : -1
            }
            blade.zRotation = -bladeAngle
        }
        if launchTouch != nil {
            launchGuide.strokeColor = valid(launchGuide.position) ? .white : .systemRed
        }
        if arenaType == .round, resourcesReady, abs(old) < config.swingAngle, abs(bladeAngle) == config.swingAngle {
            let side: CGFloat = bladeAngle > 0 ? 1 : -1
            let face = bladeAngle + side * config.bladeHalfAngle
            emitParticles(at: polar(face, config.bladeLength * 0.9),
                          color: .white, direction: side > 0 ? 3 * .pi / 4 : .pi / 4, count: 12)
            if model?.phase == .running, model?.sound == true { hammerAudio.play() }
        }
        guard running else { return }
        elapsed = runTime()
        if let model, model.mode == .survival, elapsed >= model.survivalTarget {
            finishSurvival(at: model.survivalTarget)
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
        let node = contact.bodyA.categoryBitMask == PhysicsCategory.ball ? contact.bodyA.node : contact.bodyB.categoryBitMask == PhysicsCategory.ball ? contact.bodyB.node : nil
        if let n=node, let name=n.name, let id=Int(name.dropFirst(4)), pinched(n.position) { pending.insert(id) }
    }
    private func contain(_ ball: SKSpriteNode, body: SKPhysicsBody, paddleX: CGFloat, paddleY: CGFloat) {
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

        for side: CGFloat in [-1, 1] {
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
    override func didSimulatePhysics() {
        guard model?.phase == .running else { pending.removeAll(); return }
        let mode = model?.mode
        let paddleAngle = config.swingAngle + config.bladeHalfAngle
        let paddleX = cos(paddleAngle)
        let paddleY = sin(paddleAngle)
        // Use continuous collision checks when a ball can cross its radius in a frame.
        let preciseSpeed = config.ballRadius * CGFloat(view?.preferredFramesPerSecond ?? 60)
        let preciseSpeedSquared = preciseSpeed * preciseSpeed
        let targetSpeedSquared = config.zeroGravityLaunchSpeed * config.zeroGravityLaunchSpeed
        for (id, ball) in balls where !pending.contains(id) {
            guard let body = ball.physicsBody else { continue }
            if pinched(ball.position) {
                pending.insert(id)
                continue
            }
            contain(ball, body: body, paddleX: paddleX, paddleY: paddleY)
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
        let ids=pending.sorted(); pending.removeAll()
        guard !ids.isEmpty else { return }
        elapsed = runTime()
        if let model, mode == .survival, elapsed >= model.survivalTarget {
            finishSurvival(at: model.survivalTarget)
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
        let palette = isLastBallStanding ? C.survivorPalette : C.palette
        for id in ids {
            guard balls.count<config.maximumBalls, let n=balls.removeValue(forKey:id) else { continue }
            crushCount += 1
            if isLastBallStanding, id == pickedID { pickedBallWasCrushed = true }
            emitParticles(at: n.position, color: palette[id % palette.count],
                          direction: .pi / 2, count: 7)
            n.physicsBody=nil; n.zPosition=4
            n.run(squishAction)
            if firstCrush==nil { firstCrush=elapsed }
            if mode == .arenaFill {
                if arenaType == .piston {
                    spawnFromPistonCorners()
                } else {
                    // Eject above the tip, toward the interior, with deterministic velocities.
                    let side=closingSide == 0 ? CGFloat(1) : closingSide
                    let a=side*(config.swingAngle+config.bladeHalfAngle-0.32)
                    let r=config.bladeLength+15
                    let origin=polar(a,r)
                    for j: CGFloat in [-1,1] {
                        let q = CGPoint(x: origin.x + j * (config.ballRadius + 1),
                                        y: max(origin.y + 3, config.pivot.y + config.bladeLength + config.ballRadius + 1))
                        spawn(at:q,velocity:CGVector(dx:-side*48+j*22,dy:115+j*9))
                    }
                }
            }
            if elapsed-lastFeedback>0.15 { if model?.haptics==true { feedback.impactOccurred(intensity:0.45); feedback.prepare() }; lastFeedback=elapsed }
        }
        if crushCount > 0, model?.sound == true { crushAudio.play(count: crushCount) }
        if !ids.isEmpty { model?.balls=balls.count }
        if mode == .survival, balls.isEmpty {
            finishSurvival(at: elapsed)
        } else if pickedBallWasCrushed {
            model?.showingSurvivorLoss = true
            pauseRun()
        } else if isLastBallStanding, balls.count <= 1 {
            finishLastBallStanding()
        } else if balls.count>=config.maximumBalls {
            elapsed = runTime(); accumulatedActiveTime = elapsed; activeRunStart = nil
            model?.finish(time:elapsed,count:balls.count,first:firstCrush); isPaused=true
        }
        #if DEBUG
        let crushCost = (CACurrentMediaTime()-crushStart)*1000
        if isFirstCrush || crushCost > 16.67 {
            logger.debug("Crush processing: \(crushCost, format: .fixed(precision: 1)) ms; first: \(isFirstCrush); balls: \(self.balls.count)")
        }
        #endif
    }
}

// AVAudioPlayer and all potentially blocking audio operations stay off the render thread.
private final class GameSoundPlayer {
    private let queue = DispatchQueue(label: "pendulum.sound", qos: .userInitiated)
    private let resource: String
    private let volume: Float
    private let maximumPops: Int
    private var players: [AVAudioPlayer] = []
    private var playingIndex: Int?
    private let gate = DispatchSemaphore(value: 1)

    init(resource: String, volume: Float, maximumPops: Int = 1) {
        self.resource = resource
        self.volume = volume
        self.maximumPops = maximumPops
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
        }
    }

    private func mixedPops(_ source: [Float], sampleRate: Int, count: Int) -> Data {
        let spacing = sampleRate * 7 / 1_000
        var mix = [Float](repeating: 0, count: spacing * (count - 1))
        for pop in 0..<count {
            let pitch = 1 + Float((pop * 3) % 7 - 3) * 0.045
            let gain = 1 - Float(pop % 3) * 0.12
            let start = pop * spacing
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
        append(UInt16(1)) // Mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(byteCount)
        for sample in mix { append(Int16(sample / peak * Float(Int16.max))) }
        return data
    }

    func play(count: Int = 1, startTime: TimeInterval = 0, restart: Bool = false) {
        // Never wait on the main thread or build a backlog of stale sounds.
        guard count > 0, gate.wait(timeout: .now()) == .success else { return }
        queue.async { [self] in
            defer { gate.signal() }
            guard !players.isEmpty else { return }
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
