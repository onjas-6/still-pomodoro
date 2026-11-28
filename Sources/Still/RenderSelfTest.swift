// Created 2026-09-15 · gpt-6-astra · Codex
import AppKit
import Darwin
import StillCore

/// Process-local measurements of the real hosting tree in an isolated graphical session.
@MainActor
enum RenderSelfTest {
    private struct InvalidSample: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private struct Sample {
        let uptime = ProcessInfo.processInfo.systemUptime
        let cpuSeconds: Double
        let footprintMiB: Double
        let interruptWakeups: UInt64
        let packageIdleWakeups: UInt64

        init() throws {
            var usage = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                }
            }
            guard result == 0, usage.ri_phys_footprint > 0 else {
                throw InvalidSample("proc_pid_rusage failed to read process counters")
            }
            // getrusage exposes CPU time in seconds and microseconds.
            var cpu = rusage()
            guard getrusage(RUSAGE_SELF, &cpu) == 0 else { throw InvalidSample("getrusage failed") }
            cpuSeconds = Double(cpu.ru_utime.tv_sec + cpu.ru_stime.tv_sec)
                + Double(cpu.ru_utime.tv_usec + cpu.ru_stime.tv_usec) / 1_000_000
            footprintMiB = Double(usage.ri_phys_footprint) / 1_048_576
            interruptWakeups = usage.ri_interrupt_wkups
            packageIdleWakeups = usage.ri_pkg_idle_wkups
        }
    }

    static func run(model: AppModel, setExpanded: (Bool) -> Void,
                    showSettings: () -> Void, closeSettings: () -> Void) async -> Int32 {
        precondition(model.isPreview && model.dataURL.path.contains("/Still-RenderSelfTest-"))
        setbuf(stdout, nil)
        model.preferences.soundEnabled = false
        model.preferences.notificationsEnabled = false
        model.preferences.edgeStyle = "diffuse"
        model.preferences.compactScale = 1.45
        model.savePreferences()

        print("scenario\tview\tsample_s\tcpu_percent\tcpu_limit_percent\tfootprint_start_mib\tfootprint_end_mib\tinterrupt_wakeups_per_s\tinterrupt_limit_per_s\tpackage_idle_wakeups_per_s\tresult")
        guard NSScreen.main != nil, let panel = NSApp.windows.first(where: { $0.identifier?.rawValue == "StillFloatingTimer" }) else {
            print("# FAIL: a visible Still timer on a graphical Mac is required")
            return 1
        }
        var failures = 0
        func settingsVisible() -> Bool {
            NSApp.windows.contains { $0.title == "Still — Preferences" && $0.isVisible && $0.contentView != nil }
        }
        func number(_ value: Double) -> String {
            String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
        }
        @discardableResult
        func measure(_ name: String, expanded: Bool, mode: TimerMode, phase: TimerPhase,
                     settings: Bool = false) async throws -> Double {
            // The production compact panel scales from 52 pt high; the expanded panel is 300 pt high.
            let compactHeight = (52 * model.preferences.compactScale).rounded()
            func snapshot() throws -> Sample {
                guard panel.isVisible, panel.contentView != nil, settingsVisible() == settings,
                      (panel.frame.height > compactHeight + 1) == expanded,
                      model.timer.mode == mode, model.timer.phase == phase else {
                    throw InvalidSample("Unexpected window or timer state during " + name)
                }
                return try Sample()
            }
            try await Task.sleep(for: .milliseconds(750))
            let start = try snapshot()
            try await Task.sleep(for: .seconds(3))
            let end = try snapshot()
            let seconds = end.uptime - start.uptime
            guard seconds > 0, end.cpuSeconds >= start.cpuSeconds,
                  end.interruptWakeups >= start.interruptWakeups, end.packageIdleWakeups >= start.packageIdleWakeups else {
                throw InvalidSample("Invalid counter interval during " + name)
            }
            let cpu = 100 * (end.cpuSeconds - start.cpuSeconds) / seconds
            let limit = settings ? 20.0 : (phase == .running ? 15.0 : 5.0)
            let interrupts = Double(end.interruptWakeups - start.interruptWakeups) / seconds
            let idleWakeups = Double(end.packageIdleWakeups - start.packageIdleWakeups) / seconds
            // A timer that updates once a second should never need display-rate wakeups.
            let interruptLimit = 30.0
            let result: String
            if cpu > limit { result = "fail_cpu" }
            else if interrupts > interruptLimit { result = "fail_wakeups" }
            else { result = "pass" }
            print([name, expanded ? "expanded" : "compact", number(seconds), number(cpu), number(limit),
                   number(start.footprintMiB), number(end.footprintMiB), number(interrupts), number(interruptLimit),
                   number(idleWakeups), result].joined(separator: "\t"))
            if result != "pass" { failures += 1 }
            return end.footprintMiB
        }
        func measureTimer(_ name: String, _ mode: TimerMode, _ phase: TimerPhase) async throws {
            for expanded in [false, true] {
                setExpanded(expanded)
                try await measure(name, expanded: expanded, mode: mode, phase: phase)
            }
        }

        do {
            try await measureTimer("focus-ready", .focus, .ready)
            model.startFocus(minutes: 1)
            try await measureTimer("focus-running", .focus, .running)
            model.primaryAction()
            try await measureTimer("focus-paused", .focus, .paused)
            model.primaryAction()
            guard let deadline = model.timer.deadline else { throw InvalidSample("Missing focus deadline") }
            model.advance(to: deadline)
            try await measureTimer("focus-completed", .focus, .completed)

            model.startOpenFocus()
            try await measureTimer("open-focus-running", .openFocus, .running)
            model.primaryAction()
            try await measureTimer("open-focus-paused", .openFocus, .paused)
            model.finishOpenFocus()
            try await measureTimer("open-focus-completed", .openFocus, .completed)

            setExpanded(false)
            showSettings()
            try await measure("settings-open", expanded: false, mode: .openFocus, phase: .completed, settings: true)
            closeSettings()
            let warmed = try await measure("settings-closed", expanded: false, mode: .openFocus, phase: .completed)
            for _ in 0..<3 {
                showSettings()
                try await Task.sleep(for: .milliseconds(750))
                guard settingsVisible() else { throw InvalidSample("Preferences failed to open") }
                closeSettings()
                try await Task.sleep(for: .milliseconds(750))
                guard !settingsVisible() else { throw InvalidSample("Preferences failed to close") }
            }
            let closed = try await measure("settings-closed-after-cycles", expanded: false, mode: .openFocus, phase: .completed)
            let growth = closed - warmed
            let growthLimit = 8.0
            if growth > growthLimit { failures += 1 }
            print("# settings_retained_mib=\(number(growth)) limit_mib=\(growthLimit) result=\(growth <= growthLimit ? "pass" : "fail_memory")")

            for theme in ["dark", "light"] {
                model.preferences.theme = theme
                model.savePreferences()
                try await measure(theme, expanded: false, mode: .openFocus, phase: .completed)
            }
            for edge in ["glass", "diffuse"] {
                model.preferences.edgeStyle = edge
                model.savePreferences()
                try await measure(edge, expanded: false, mode: .openFocus, phase: .completed)
            }
        } catch {
            print("# FAIL: \(error)")
            return 1
        }
        print("# resource_checks=\(failures == 0 ? "passed" : "failed") failures=\(failures)")
        return failures == 0 ? 0 : 1
    }
}
