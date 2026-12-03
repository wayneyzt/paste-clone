import Foundation

actor ClipboardMonitor {
    private let pasteboard: PasteboardService
    private let capture: CaptureService
    private var task: Task<Void, Never>?

    init(pasteboard: PasteboardService, capture: CaptureService) {
        self.pasteboard = pasteboard
        self.capture = capture
    }

    func start() {
        guard task == nil else { return }

        task = Task { [weak self] in
            guard let self else { return }

            while !Task.isCancelled {
                if let snapshot = await self.pasteboard.readNewSnapshot() {
                    await self.capture.handle(snapshot)
                }

                do {
                    try await Task.sleep(for: .milliseconds(400))
                } catch {
                    break
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}
