import Combine
import Foundation

extension Notification.Name {
    static let pauseStateDidChange = Notification.Name("PasteClone.pauseStateDidChange")
}

@MainActor
final class PauseController: ObservableObject {
    static let shared = PauseController()

    @Published private(set) var isPaused = false
    @Published private(set) var until: Date?

    private var resumeTask: Task<Void, Never>?

    private init() {}

    func pause(for duration: TimeInterval?) {
        resumeTask?.cancel()
        isPaused = true
        until = duration.map { Date().addingTimeInterval($0) }
        NotificationCenter.default.post(name: .pauseStateDidChange, object: nil)

        guard let duration else { return }
        resumeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.resume()
        }
    }

    func resume() {
        resumeTask?.cancel()
        resumeTask = nil
        guard isPaused else { return }
        isPaused = false
        until = nil
        NotificationCenter.default.post(name: .pauseStateDidChange, object: nil)
    }

    func toggleIndefinitePause() {
        if isPaused {
            resume()
        } else {
            pause(for: nil)
        }
    }

    var statusText: String {
        guard isPaused else { return "捕获中" }
        guard let until else { return "已暂停捕获" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return "已暂停，\(formatter.string(from: until)) 恢复"
    }
}
