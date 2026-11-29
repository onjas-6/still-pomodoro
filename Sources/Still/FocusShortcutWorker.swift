// Created 2026-11-28 · Codex
import Darwin
import Foundation

struct FocusShortcutCommand: Codable {
    let name: String?
    let deadline: Date?
    /// Armed before a start action and cleared by an explicit end action.
    let endOnDisconnect: String?
}

enum FocusShortcutWorker {
    /// stdin closes even when the app crashes mid-shortcut. Finish the current
    /// action before turning Focus off so a delayed start cannot undo cleanup.
    static func run(shortcutsURL: URL = URL(fileURLWithPath: "/usr/bin/shortcuts"),
                    temporaryDirectory: URL = FileManager.default.temporaryDirectory) {
        signal(SIGPIPE, SIG_IGN)
        var endOnDisconnect: String?
        var sessionLock: FileHandle?
        defer { try? sessionLock?.close() }

        func perform(_ name: String, deadline: Date?) {
            do {
                try runShortcut(name, deadline: deadline, executable: shortcutsURL, temporaryDirectory: temporaryDirectory)
                report("")
            } catch {
                report("Could not run shortcut “\(name)”: \(error.localizedDescription)")
            }
        }

        while let line = readLine() {
            guard let command = try? JSONDecoder().decode(FocusShortcutCommand.self, from: Data(line.utf8)) else {
                report("Could not read Focus shortcut command.")
                continue
            }
            // A relaunched app may start a session while the old helper is still
            // running its end shortcut. Order the two sessions across processes.
            if sessionLock == nil { sessionLock = acquireSessionLock(in: temporaryDirectory) }
            endOnDisconnect = command.endOnDisconnect
            if let name = command.name { perform(name, deadline: command.deadline) }
            if endOnDisconnect == nil {
                try? sessionLock?.close()
                sessionLock = nil
            }
        }
        if let endOnDisconnect { perform(endOnDisconnect, deadline: nil) }
    }

    private static func acquireSessionLock(in directory: URL) -> FileHandle? {
        let url = directory.appendingPathComponent("com.onjas6.still.focus.lock")
        let fd = open(url.path, O_RDWR | O_CREAT | O_EXLOCK | O_NOFOLLOW | O_CLOEXEC, 0o600)
        return fd < 0 ? nil : FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private static func runShortcut(_ name: String, deadline: Date?, executable: URL, temporaryDirectory: URL) throws {
        let inputURL = try deadline.map { date in
            let url = temporaryDirectory.appendingPathComponent("Still-focus-deadline-\(UUID().uuidString).txt")
            try Data(ISO8601DateFormatter().string(from: date).utf8).write(to: url, options: .atomic)
            return url
        }
        defer { if let inputURL { try? FileManager.default.removeItem(at: inputURL) } }

        let process = Process()
        process.executableURL = executable
        process.arguments = ["run", name] + (inputURL.map { ["--input-path", $0.path] } ?? [])
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw ShortcutExit(status: process.terminationStatus)
        }
    }

    private struct ShortcutExit: LocalizedError {
        let status: Int32
        var errorDescription: String? { "Exit status \(status)." }
    }

    private static func report(_ message: String) {
        guard var line = try? JSONEncoder().encode(message) else { return }
        line.append(0x0A)
        // Losing the results pipe must allow the worker to finish the end shortcut.
        try? FileHandle.standardOutput.write(contentsOf: line)
    }
}
