// Created 2026-11-25 · Codex
import Foundation
import StillCore

@MainActor
final class FocusShortcutRunner: ObservableObject {
    // Keep the original defaults key so existing shortcut selections carry over.
    static let startPreferenceKey = "focusShortcutOnOpen"
    static let endPreferenceKey = "focusShortcutOnEnd"

    @Published private(set) var errorMessage: String?
    private var worker: Process?
    private var input: FileHandle?
    private var onWorkerExit: (() -> Void)?

    func start(deadline: Date?) {
        send(FocusShortcutCommand(name: shortcutName(for: Self.startPreferenceKey), deadline: deadline,
                                  endOnDisconnect: shortcutName(for: Self.endPreferenceKey)))
    }

    func end() {
        send(FocusShortcutCommand(name: shortcutName(for: Self.endPreferenceKey), deadline: nil, endOnDisconnect: nil))
    }

    private func shortcutName(for key: String) -> String? {
        guard let name = UserDefaults.standard.string(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        return name
    }

    private func send(_ command: FocusShortcutCommand) {
        guard worker != nil || command.name != nil || command.endOnDisconnect != nil else { return }
        do {
            let writer: FileHandle
            if let input, worker?.isRunning == true { writer = input }
            else { writer = try startWorker() }
            var line = try JSONEncoder().encode(command)
            line.append(0x0A)
            try writer.write(contentsOf: line)
        } catch {
            errorMessage = "Could not send Focus shortcut: \(error.localizedDescription)"
        }
    }

    private func startWorker() throws -> FileHandle {
        let process = Process()
        let commands = Pipe()
        let results = Pipe()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--focus-shortcut-worker"]
        process.standardInput = commands
        process.standardOutput = results
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self, self.worker === finished else { return }
                self.input = nil
                self.worker = nil
                let completion = self.onWorkerExit
                self.onWorkerExit = nil
                completion?()
            }
        }
        let writer = commands.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        worker = process
        input = writer
        let reader = results.fileHandleForReading
        Task { [weak self] in
            do {
                for try await line in reader.bytes.lines {
                    let message = try JSONDecoder().decode(String.self, from: Data(line.utf8))
                    self?.errorMessage = message.isEmpty ? nil : message
                }
            } catch {
                self?.errorMessage = "Could not read Focus shortcut result: \(error.localizedDescription)"
            }
        }
        return writer
    }

    /// Closing stdin also lets the worker finish queued actions if AppKit's quit deadline expires.
    func finishOnQuit(_ completion: @escaping () -> Void) -> Bool {
        guard worker?.isRunning == true else { return false }
        onWorkerExit = completion
        try? input?.close()
        input = nil
        return true
    }
}

struct FocusShortcutLifecycle {
    private let runStart: (Date?) -> Void
    private let runEnd: () -> Void
    private var sessionOwnsFocus = false

    init(runStart: @escaping (Date?) -> Void, runEnd: @escaping () -> Void) {
        self.runStart = runStart
        self.runEnd = runEnd
    }

    mutating func timerChanged(from previous: TimerState, to current: TimerState) {
        guard current.mode == .focus, current.phase == .running || current.phase == .paused else {
            endSession()
            return
        }
        if current.phase == .running {
            if previous.mode != .focus || previous.phase != .running || previous.sessionID != current.sessionID {
                sessionOwnsFocus = true
                runStart(current.deadline)
            } else if sessionOwnsFocus && previous.deadline != current.deadline {
                runStart(current.deadline)
            }
        } else if sessionOwnsFocus && previous.phase == .running {
            runStart(nil)
        }
    }

    mutating func endSession() {
        guard sessionOwnsFocus else { return }
        sessionOwnsFocus = false
        runEnd()
    }
}
