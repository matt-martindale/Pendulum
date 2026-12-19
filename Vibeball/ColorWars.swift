import SpriteKit
import SwiftUI

enum WarTeam: String, CaseIterable, Identifiable {
    case cyan = "Cyan"
    case pink = "Pink"

    var id: Self { self }
    static func team(forBall id: Int) -> Self { id.isMultiple(of: 2) ? .cyan : .pink }
    var color: UIColor { self == .cyan ? .systemCyan : .systemPink }
    var tint: Color { Color(color) }
    var startSide: CGFloat { self == .cyan ? -1 : 1 }
}

struct ColorWarsSettings: Codable, Equatable {
    static let layerRange = 1...5
    static let ballRange = 1...8
    static let speedRange = 30.0...210.0
    var layers = 2
    var ballsPerTeam = 3
    static let defaultSpeed = 100.0
    var speed: Double

    init(layers: Int = 2, ballsPerTeam: Int = 3, speed: Double = Self.defaultSpeed) {
        self.layers = layers
        self.ballsPerTeam = ballsPerTeam
        self.speed = speed
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        layers = try values.decode(Int.self, forKey: .layers)
        ballsPerTeam = try values.decode(Int.self, forKey: .ballsPerTeam)
        let savedSpeed = try values.decodeIfPresent(Double.self, forKey: .speed) ?? Self.defaultSpeed
        speed = Self.speedRange.contains(savedSpeed) ? savedSpeed : Self.defaultSpeed
    }

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "colorWarsSettings"),
              let saved = try? JSONDecoder().decode(Self.self, from: data),
              layerRange.contains(saved.layers), ballRange.contains(saved.ballsPerTeam) else { return Self() }
        return saved
    }
}

struct WarScore: Equatable {
    static let targetCount = 10
    private var destroyed: [WarTeam: Int] = [:]
    private(set) var winner: WarTeam?
    var playerWon: Bool { winner == .pink }

    subscript(_ team: WarTeam) -> Int { destroyed[team, default: 0] }

    mutating func score(for team: WarTeam) {
        guard winner == nil else { return }
        destroyed[team, default: 0] += 1
        if self[team] == Self.targetCount { winner = team }
    }
}

enum WarBrick: Equatable {
    case center(WarTeam?)
    case target(WarTeam)
    case broken

    enum Impact: Equatable { case blocked, painted, shattered }

    mutating func hit(by team: WarTeam, score: inout WarScore) -> Impact {
        guard score.winner == nil else { return .blocked }
        switch self {
        case .broken: return .blocked
        case .target(let owner):
            guard owner == team else { return .blocked }
            score.score(for: team)
        case .center(let owner):
            if owner != team {
                self = .center(team)
                return .painted
            }
        }
        self = .broken
        return .shattered
    }
}

final class ColorWarsBoard {
    let layer = SKNode()
    private let width: CGFloat = 20
    private let bounds: CGRect
    private let settings: ColorWarsSettings
    private var bricks: [SKShapeNode: WarBrick] = [:]
    private var pending: [(node: SKShapeNode, team: WarTeam)] = []
    private(set) var score = WarScore()

    init(bounds: CGRect, settings: ColorWarsSettings) {
        self.bounds = bounds
        self.settings = settings
        reset()
    }

    func allowsPinkLaunch(at point: CGPoint, radius: CGFloat) -> Bool {
        let inset = radius + 1
        return bounds.insetBy(dx: inset, dy: inset).contains(point)
            && point.x > bounds.midX + CGFloat(settings.layers) * width / 2 + inset
            && point.x < bounds.maxX - width - inset
    }

    func reset() {
        pending.removeAll()
        layer.removeAllChildren()
        bricks.removeAll()
        score = WarScore()
        let frame = SKShapeNode(rect: bounds)
        frame.fillColor = UIColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1)
        frame.strokeColor = C.outline
        frame.lineWidth = 2
        frame.glowWidth = 2
        frame.zPosition = -3
        let edge = SKPhysicsBody(edgeLoopFrom: bounds)
        edge.categoryBitMask = PhysicsCategory.wall
        edge.restitution = 1
        edge.friction = 0
        frame.physicsBody = edge
        layer.addChild(frame)

        let height = bounds.height / CGFloat(WarScore.targetCount)
        let size = CGSize(width: width, height: height)
        for row in 0..<WarScore.targetCount {
            let y = bounds.minY + (CGFloat(row) + 0.5) * height
            for team in WarTeam.allCases {
                let x = bounds.midX - team.startSide * (bounds.width - width) / 2
                add(.target(team), at: CGPoint(x: x, y: y), size: size)
            }
            for column in 0..<settings.layers {
                let x = bounds.midX + (CGFloat(column) - CGFloat(settings.layers - 1) / 2) * width
                add(.center(nil), at: CGPoint(x: x, y: y), size: size)
            }
        }
    }

    private func add(_ brick: WarBrick, at point: CGPoint, size: CGSize) {
        // Render a narrow seam, but keep the collision faces flush.
        let node = SKShapeNode(rectOf: CGSize(width: size.width - 2, height: size.height - 2), cornerRadius: 3)
        node.position = point
        node.lineWidth = 1
        if case .target(let team) = brick {
            node.name = "target"
            node.fillColor = team.color
            node.strokeColor = team.color
            node.glowWidth = 2
            let mark = SKShapeNode(circleOfRadius: 3)
            mark.strokeColor = C.background
            mark.lineWidth = 1.5
            node.addChild(mark)
        } else {
            node.name = "centerBrick"
            node.fillColor = .white
            node.strokeColor = .clear
        }
        let body = SKPhysicsBody(rectangleOf: size)
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.wall
        body.contactTestBitMask = PhysicsCategory.ball
        body.friction = 0
        body.restitution = 1
        node.physicsBody = body
        bricks[node] = brick
        layer.addChild(node)
    }

    func queueHit(_ contact: SKPhysicsContact) {
        let a = contact.bodyA, b = contact.bodyB
        let (ball, wall) = a.categoryBitMask == PhysicsCategory.ball ? (a, b) : (b, a)
        guard ball.categoryBitMask == PhysicsCategory.ball,
              let node = wall.node as? SKShapeNode, bricks[node] != nil,
              let name = ball.node?.name, let id = Int(name.dropFirst(4)) else { return }
        pending.append((node, WarTeam.team(forBall: id)))
    }

    // Process in contact order, outside SpriteKit's locked physics step.
    func resolveHits(onFirstPaint: () -> Void, onBreak: (CGPoint, WarTeam, WarBrick) -> Void) {
        for (node, team) in pending {
            guard let original = bricks[node] else { continue }
            var brick = original
            switch brick.hit(by: team, score: &score) {
            case .blocked: break
            case .painted:
                bricks[node] = brick
                node.fillColor = team.color
                if case .center(nil) = original { onFirstPaint() }
            case .shattered:
                bricks[node] = nil
                node.removeFromParent()
                onBreak(node.position, team, original)
            }
        }
        pending.removeAll(keepingCapacity: true)
    }
}

#if !SURVIVAL_BENCHMARK
struct ColorWarsScoreboard: View {
    let score: WarScore

    var body: some View {
        HStack(spacing: 22) {
            ForEach(WarTeam.allCases) { team in
                VStack(spacing: 6) {
                    HStack {
                        Text(team == .pink ? "Pink · You" : "Cyan")
                        Spacer(minLength: 4)
                        Text("\(score[team])/\(WarScore.targetCount)").monospacedDigit()
                    }
                    .font(.subheadline.bold())
                    .foregroundStyle(team.tint)
                    HStack(spacing: 3) {
                        ForEach(0..<WarScore.targetCount, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(team.tint.opacity(index < score[team] ? 1 : 0.2))
                                .frame(height: 8)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: 360)
        .padding(.horizontal, 20)
    }
}

struct ColorWarsSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: GameModel
    @State private var draft: ColorWarsSettings
    @State private var confirmRestart = false
    let apply: (ColorWarsSettings) -> Void

    init(model: GameModel, apply: @escaping (ColorWarsSettings) -> Void) {
        self.model = model
        self.apply = apply
        _draft = State(initialValue: model.warSettings)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    control("Ball speed", $draft.speed, ColorWarsSettings.speedRange, step: 10, unit: "pt/s")
                    Stepper("Balls per side: \(draft.ballsPerTeam)", value: $draft.ballsPerTeam,
                            in: ColorWarsSettings.ballRange)
                    Stepper("Center wall layers: \(draft.layers)", value: $draft.layers,
                            in: ColorWarsSettings.layerRange)
                } header: {
                    Text("Color Wars")
                } footer: {
                    Text("Both teams use the same speed and ball count. Launch the last pink ball to start.")
                }
                Button("Restore Color Wars defaults") { draft = ColorWarsSettings() }
            }
            .navigationTitle("Customize")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if draft == model.warSettings { dismiss() }
                        else if model.hasRunInProgress { confirmRestart = true }
                        else { apply(draft) }
                    }
                }
            }
            .alert("Restart Color Wars?", isPresented: $confirmRestart) {
                Button("Restart", role: .destructive) { apply(draft) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Applying these settings resets both scores and rebuilds the wall.")
            }
        }
    }
}
#endif
