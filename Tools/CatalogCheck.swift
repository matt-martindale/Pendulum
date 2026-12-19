import AppKit
import SpriteKit

typealias UIColor = NSColor

@main
enum CatalogCheck {
    static func main() {
        for mask in 0..<8 {
            let infection = mask & 1 != 0
            let wars = mask & 2 != 0
            let shockwave = mask & 4 != 0
            let catalog = GameCatalog(infection: infection, colorWars: wars, shockwave: shockwave)
            var expected: [GameModel.Mode] = [.arenaFill, .survival, .notes, .lastBallStanding]
            if infection { expected.append(.infection) }
            if wars { expected.append(.colorWars) }
            if shockwave { expected.append(.shockwave) }
            precondition(catalog.modes == expected)
            for mode in GameModel.Mode.allCases {
                precondition(catalog.restoredMode(mode.rawValue) == (expected.contains(mode) ? mode : .arenaFill))
            }
            precondition(catalog.restoredMode("Chain Reaction") == (shockwave ? .shockwave : .arenaFill))
            precondition(catalog.restoredMode(nil) == .arenaFill)
            precondition(catalog.achievements == Achievement.allCases.filter {
                switch $0 {
                case .outbreak: infection
                case .colorChampion: wars
                case .shockwave: shockwave
                default: true
                }
            })
        }
        print("All eight release combinations passed")
        print("Current modes:", GameCatalog.current.modes.map { $0.rawValue })
        print("Current trophies:", GameCatalog.current.achievements.map { $0.details.title })
    }
}
