import AppKit
import Combine
import Network

@MainActor
final class FocusInterruptionMonitor {
    private var sessionObservation: AnyCancellable?
    private var observers = Set<AnyCancellable>()

    init(model: AppModel, workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         observeDisconnect: @escaping (@escaping @MainActor () -> Void) -> AnyCancellable = observeNetworkLoss) {
        sessionObservation = model.$timer.map { timer in
            timer.mode.isFocus && (timer.phase == .running || timer.phase == .paused) ? timer.sessionID : nil
        }.removeDuplicates().sink { [weak self, weak model] sessionID in
            guard let self else { return }
            self.observers.removeAll()
            guard let sessionID else { return }

            let stop: @MainActor (FocusInterruption) -> Void = { [weak self, weak model] reason in
                guard self != nil, let model, model.timer.sessionID == sessionID else { return }
                model.stopFocusForInterruption(reason)
            }
            // Finish and persist within the will-sleep notification, before the Mac suspends.
            let sleep = workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { stop(.sleep) }
            }
            AnyCancellable { workspace.removeObserver(sleep) }.store(in: &self.observers)
            observeDisconnect { stop(.offline) }.store(in: &self.observers)
        }
    }

    private nonisolated static func observeNetworkLoss(_ stop: @escaping @MainActor () -> Void) -> AnyCancellable {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            if path.status == .unsatisfied { MainActor.assumeIsolated { stop() } }
        }
        monitor.start(queue: .main)
        return AnyCancellable { monitor.cancel() }
    }
}
