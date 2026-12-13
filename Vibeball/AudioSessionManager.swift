import Foundation
import AVFoundation

final class AudioSessionManager {
    static let shared = AudioSessionManager()
    private init() {}

    func configureCategory() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        } catch {
            // Optionally log or handle error
        }
    }

    func activate() {
        Task.detached {
            do {
                try await AVAudioSession.sharedInstance().setActive(true, options: [])
            } catch {
                // Optionally log or handle error
            }
        }
    }

    func deactivate() {
        Task.detached {
            do {
                try await AVAudioSession.sharedInstance().setActive(false, options: [])
            } catch {
                // Optionally log or handle error
            }
        }
    }
}
