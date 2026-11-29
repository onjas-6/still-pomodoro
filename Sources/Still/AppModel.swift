// Created 2026-09-15 · gpt-6-astra · Codex
import AppKit
import Combine
import StillCore
import UserNotifications

struct LocalArchive: Codable {
    var version = 2
    var timer = TimerState()
    var sessions: [FocusSession] = []
    var preferences = Preferences()
}

private struct JournalSyncRequest: Sendable {
    let path: String
    let pathIntent: Int
    let sessionRevision: Int
    let sessions: [FocusSession]
    let adoptsPath: Bool
    let createsIfMissing: Bool
}

private enum JournalSyncResult: Sendable {
    case success([FocusSession])
    case failure(String)
}

enum FocusInterruption: String {
    case offline = "Stopped · Offline"
    case sleep = "Stopped · Mac slept"
}

@MainActor
final class AppModel: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var timer = TimerState() {
        didSet {
            if timer.phase != .ready || timer.mode != oldValue.mode { lastFocusInterruption = nil }
            if timer.phase != oldValue.phase { scheduleClock() }
        }
    }
    private(set) var lastFocusInterruption: FocusInterruption?
    @Published private(set) var sessions: [FocusSession] = []
    @Published var preferences = Preferences()
    @Published private(set) var now = Date()
    @Published private(set) var restReminderActive = false
    /// A live focus completion needs a visual path even when notifications or sound are off.
    /// This is deliberately transient: restored, already-expired timers do not re-present it.
    @Published private(set) var focusCompletionAlertActive = false
    let focusStarts = PassthroughSubject<UUID, Never>()
    @Published var storageError: String?
    @Published var notificationStatus = "Not requested"
    @Published private(set) var bedtimeNotificationStatus = "Checking daily notification…"
    @Published var journalError: String?
    @Published private(set) var journalIsBusy = false
    var onWindowPreferencesChanged: (() -> Void)?
    private let clock = DispatchSource.makeTimerSource(queue: .main)
    private var clockChanges: AnyCancellable?
    let playTone: (AlertTone) -> Void
    private var notificationGeneration = 0
    private var restNotificationGeneration = 0
    private var hasNotificationPermission = false
    private var systemChimeScheduled = false
    private var restSnoozedUntil: Date?
    private var canSave = true
    private var journalPathIntent = 0
    private var pendingJournalPath: String?
    private var journalSessionRevision = 0
    private var queuedJournalRequests: [String: JournalSyncRequest] = [:]
    private var activeJournalPaths: Set<String> = []
    private var journalPathWaiters: [Int: CheckedContinuation<Bool, Never>] = [:]
    let dataURL: URL
    let isPreview: Bool
    /// Only the production model may touch user-visible system services.
    /// Models backed by an explicit directory are intentionally isolated.
    private let allowsSystemIntegration: Bool
    let inspiration: InspirationStore
    let stayAwake: StayAwake

    init(dataDirectory: URL? = nil, preview: Bool = false, syncJournalOnLaunch: Bool = true,
         playTone: ((AlertTone) -> Void)? = nil) {
        isPreview = preview
        allowsSystemIntegration = !preview && dataDirectory == nil
        if let playTone {
            self.playTone = playTone
        } else if allowsSystemIntegration {
            self.playTone = AlertTonePlayer().play
        } else {
            self.playTone = { _ in }
        }
        dataURL = (dataDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Still", isDirectory: true)).appendingPathComponent("state.json")
        inspiration = InspirationStore(directory: dataURL.deletingLastPathComponent(), preview: preview)
        stayAwake = StayAwake(directory: dataURL.deletingLastPathComponent(), enabled: allowsSystemIntegration)
        super.init()
        if !preview { load() }
        let hadStoredJournalPath = !preferences.journalPath.isEmpty
        if preferences.journalPath.isEmpty {
            let directory = dataDirectory != nil ? dataURL.deletingLastPathComponent() : FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            preferences.journalPath = directory.appendingPathComponent("Still-sessions.md").path
        }
        // Temporary/preview models are used by headless checks and must not
        // participate in the process-wide notification service at all.
        if allowsSystemIntegration {
            UNUserNotificationCenter.current().delegate = self
        }
        // Reconcile a deadline that elapsed while Still was closed, without replaying an old chime.
        let restoringRunningTimer = timer.phase == .running
        if let session = timer.tick(at: now) { add(session) }
        if restoringRunningTimer && timer.phase == .completed { persist() }
        refreshRestReminder(to: now)
        clock.setEventHandler { [weak self] in
            guard let self else { return }
            let date = Date()
            self.refreshClock(to: date)
            self.scheduleClock(after: date)
        }
        scheduleClock()
        clock.resume()
        clockChanges = Publishers.Merge3(
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification),
            NotificationCenter.default.publisher(for: .NSSystemClockDidChange),
            NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
        ).receive(on: RunLoop.main).sink { [weak self] _ in self?.clockChanged() }
        if allowsSystemIntegration {
            // Older releases used one-off timer IDs. Remove only those legacy requests;
            // the new daily rest reminder has its own stable identifier.
            let center = UNUserNotificationCenter.current()
            center.getPendingNotificationRequests { requests in
                let legacy = requests.map(\.identifier).filter { $0.hasPrefix("still.timer.") }
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: legacy)
            }
        }
        if !preview {
            // The existence check and any Markdown I/O run on the journal worker. A
            // newly generated default path with no sessions is intentionally untouched.
            if syncJournalOnLaunch && (!sessions.isEmpty || hadStoredJournalPath) { synchronizeJournal() }
            if allowsSystemIntegration {
                Task { await refreshNotificationStatus() }
                if timer.phase == .running { syncNotification(requestPermission: false) }
                syncRestNotification()
            }
        }
    }

    private func displayedSeconds(at date: Date) -> Int {
        if timer.mode == .openFocus {
            return timer.phase == .completed ? 0 : Int(timer.elapsed(at: date))
        }
        return Int(ceil(timer.remaining(at: date)))
    }
    var clockLeading: String {
        let minutes = displayedSeconds(at: now) / 60
        if timer.mode == .openFocus && minutes >= 60 {
            return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        }
        return String(format: "%02d", minutes)
    }
    var seconds: String { String(format: "%02d", displayedSeconds(at: now) % 60) }
    var clockAccessibilityValue: String {
        let seconds = displayedSeconds(at: now)
        let direction = timer.mode == .openFocus ? "elapsed" : "remaining"
        let duration = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        return "\(duration) \(direction)"
    }
    var progress: Double { timer.duration > 0 ? 1 - timer.remaining(at: now) / timer.duration : 0 }
    var todaySessions: [FocusSession] { sessions.filter { Calendar.current.isDate($0.completedAt, inSameDayAs: now) } }
    var todayMinutes: Int { Int(todaySessions.reduce(0) { $0 + $1.duration } / 60) }
    var totalMinutes: Int { Int(sessions.reduce(0) { $0 + $1.duration } / 60) }
    var isInProgress: Bool { timer.phase == .running || timer.phase == .paused }
    private var suggestedBreakMode: TimerMode { todaySessions.count % 4 == 0 ? .longBreak : .shortBreak }
    var focusCompletionBreakButtonTitle: String {
        let minutes = Int(duration(for: suggestedBreakMode) / 60)
        return "Start \(minutes)-minute break"
    }
    var primaryTitle: String {
        switch timer.phase {
        case .running: return "Pause"
        case .paused: return "Continue"
        case .completed: return timer.mode.isFocus ? "Take a breath" : "Back to focus"
        case .ready:
            if timer.mode == .openFocus { return "Start open focus" }
            return timer.mode.isFocus ? "Begin focus" : "Begin rest"
        }
    }
    var subtitle: String {
        switch timer.phase {
        case .running: return timer.mode.isFocus ? "One thing at a time." : "A little room to breathe."
        case .paused: return "Here when you’re ready."
        case .completed: return timer.mode.isFocus ? "A little more, well done." : "A fresh beginning."
        case .ready: return timer.mode.isFocus ? "Make room for what matters." : "Rest is part of the rhythm."
        }
    }

    func duration(for mode: TimerMode) -> TimeInterval {
        switch mode {
        case .focus: return Double(preferences.focusMinutes * 60)
        case .openFocus: return mode.defaultDuration
        case .shortBreak: return Double(preferences.shortBreakMinutes * 60)
        case .longBreak: return Double(preferences.longBreakMinutes * 60)
        }
    }
    func primaryAction() {
        advance(to: Date())
        switch timer.phase {
        case .running: timer.pause(at: now)
        case .ready, .paused:
            focusCompletionAlertActive = false
            startTimer()
        case .completed:
            focusCompletionAlertActive = false
            let next: TimerMode = timer.mode.isFocus ? suggestedBreakMode : .focus
            timer.configure(mode: next, duration: duration(for: next))
            startTimer()
        }
        persist()
        syncNotification(requestPermission: timer.phase == .running)
    }
    func startFocus(minutes: Int) {
        startInterval(.focus, duration: Double(min(180, max(1, minutes)) * 60))
    }
    func startOpenFocus() {
        startInterval(.openFocus, duration: duration(for: .openFocus))
    }
    func finishOpenFocus() {
        guard timer.mode == .openFocus, isInProgress else { return }
        now = Date()
        guard let session = timer.finishOpenFocus(at: now) else { return }
        recordCompletion(session)
        presentFocusCompletion()
    }
    func stopFocusForInterruption(_ reason: FocusInterruption, at date: Date = Date()) {
        guard timer.mode.isFocus, isInProgress else { return }
        lastFocusInterruption = reason
        let session = timer.interruptFocus(at: date)
        now = date
        syncNotification(requestPermission: false)
        if let session { recordCompletion(session) }
        else { persist() }
    }
    func startBreak(_ mode: TimerMode) {
        guard !mode.isFocus else { return }
        startInterval(mode, duration: duration(for: mode))
    }
    private func startInterval(_ mode: TimerMode, duration: TimeInterval) {
        guard !isInProgress else { return }
        now = Date()
        focusCompletionAlertActive = false
        timer.configure(mode: mode, duration: duration)
        startTimer()
        persist()
        syncNotification(requestPermission: true)
    }
    private func startTimer() {
        let isNewFocus = timer.phase == .ready && timer.mode.isFocus
        timer.start(at: now)
        guard isNewFocus, let sessionID = timer.sessionID else { return }
        focusStarts.send(sessionID)
        if preferences.soundEnabled { playTone(.focusStart) }
    }
    func selectMode(_ mode: TimerMode) {
        guard !isInProgress else { return }
        focusCompletionAlertActive = false
        timer.configure(mode: mode, duration: duration(for: mode))
        now = Date()
        persist()
        syncNotification(requestPermission: false)
    }
    func reset() {
        lastFocusInterruption = nil
        focusCompletionAlertActive = false
        timer.configure(mode: timer.mode, duration: duration(for: timer.mode))
        now = Date()
        persist()
        syncNotification(requestPermission: false)
    }
    /// - Parameter minutes: nil keeps the Mac awake until turned off.
    func startStayAwake(minutes: Int?) {
        stayAwake.start(minutes: minutes, lidClosed: preferences.stayAwakeLidClosed)
    }
    /// Saves the lid-closed choice and applies it to a running session, keeping its end time.
    func setStayAwakeLidClosed(_ enabled: Bool) {
        preferences.stayAwakeLidClosed = enabled
        savePreferences()
        guard let until = stayAwake.until else { return }
        startStayAwake(minutes: until == .distantFuture ? nil : max(1, Int((until.timeIntervalSinceNow / 60).rounded())))
    }
    func savePreferences() {
        preferences.sanitize()
        if timer.phase == .ready { timer.configure(mode: timer.mode, duration: duration(for: timer.mode)) }
        persist()
        onWindowPreferencesChanged?()
        syncNotification(requestPermission: false)
        refreshRestReminder(to: Date())
        scheduleClock()
        syncRestNotification()
    }
    func advance(to date: Date) {
        now = date
        let wasRunning = timer.phase == .running
        // Calling a mutating method through @Published also publishes no-op ticks.
        // Work on a value copy, publishing only a real phase transition.
        var updated = timer
        let session = updated.tick(at: date)
        if updated.phase != timer.phase || session != nil { timer = updated }
        if let session {
            recordCompletion(session)
            if wasRunning { presentFocusCompletion() }
        } else if wasRunning && timer.phase == .completed {
            persist()
            if preferences.soundEnabled && !systemChimeScheduled {
                playTone(preferences.timerTone)
            }
        }
    }

    private func recordCompletion(_ session: FocusSession) {
        add(session)
        persist()
        synchronizeJournal()
    }

    private func presentFocusCompletion() {
        focusCompletionAlertActive = true
        if shouldPlayDirectChime(for: timer.mode) { playTone(preferences.timerTone) }
    }

    func dismissFocusCompletionAlert() {
        focusCompletionAlertActive = false
    }

    /// The live focus sound must not depend on notification sounds being allowed.
    /// Internal so the timer self-check can cover the decision without playing audio.
    func shouldPlayDirectChime(for completedMode: TimerMode) -> Bool {
        completedMode.isFocus && preferences.soundEnabled
    }
    private func scheduleClock(after date: Date = Date()) {
        let delay = nextClockUpdate(after: date).timeIntervalSinceNow
        clock.schedule(wallDeadline: .now() + max(0.001, delay), leeway: .milliseconds(20))
    }

    func nextClockUpdate(after date: Date, calendar: Calendar = .current) -> Date {
        if timer.phase == .running {
            if let deadline = timer.deadline {
                let remaining = deadline.timeIntervalSince(date)
                // The countdown rounds up. Its last display boundary is the actual deadline.
                if remaining <= 1 { return deadline }
                return deadline.addingTimeInterval(1 - ceil(remaining))
            }
            let elapsed = timer.elapsed(at: date)
            return date.addingTimeInterval(1 - elapsed.truncatingRemainder(dividingBy: 1))
        }
        var next = RestSchedule.nextClockBoundary(after: date, preferences: preferences, calendar: calendar)
        if let restSnoozedUntil, restSnoozedUntil > date { next = min(next, restSnoozedUntil) }
        return next
    }

    func refreshClock(to date: Date) {
        refreshRestReminder(to: date)
        if (timer.phase == .running && displayedSeconds(at: date) != displayedSeconds(at: now))
            || !Calendar.current.isDate(date, inSameDayAs: now) {
            advance(to: date)
        }
    }
    private func clockChanged() {
        let date = Date()
        advance(to: date)
        refreshRestReminder(to: date)
        scheduleClock()
    }
    func snoozeRestReminder(at date: Date = Date()) {
        restSnoozedUntil = date.addingTimeInterval(5 * 60)
        refreshRestReminder(to: date)
        scheduleClock()
    }
    private func refreshRestReminder(to date: Date) {
        let inWindow = preferences.restReminderEnabled && RestSchedule.contains(
            date, startMinute: preferences.restStartMinute, endMinute: preferences.restEndMinute)
        let shouldShow = inWindow && (restSnoozedUntil.map { date >= $0 } ?? true)
        if restReminderActive != shouldShow { restReminderActive = shouldShow }
        if !inWindow { restSnoozedUntil = nil }
    }
    private func add(_ session: FocusSession) {
        if !sessions.contains(where: { $0.id == session.id }) {
            sessions.append(session)
            journalSessionRevision += 1
        }
    }
    var journalDisplayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return preferences.journalPath.hasPrefix(home + "/") ? "~" + preferences.journalPath.dropFirst(home.count) : preferences.journalPath
    }
    @discardableResult
    func setJournalPath(_ path: String) -> Bool {
        guard !isPreview else { preferences.journalPath = path; return true }
        guard let normalizedPath = normalizedJournalPath(path) else { return false }
        let intent = beginJournalPathChange(to: normalizedPath)
        let url = URL(fileURLWithPath: normalizedPath)
        do {
            let existing = FileManager.default.fileExists(atPath: url.path) ? try MarkdownJournal.read(from: url) : []
            let merged = Self.mergedSessions(sessions, existing)
            try MarkdownJournal.synchronize(sessions: merged, to: url)
            if merged.count != sessions.count { journalSessionRevision += 1 }
            sessions = merged
            preferences.journalPath = normalizedPath
            pendingJournalPath = nil
            journalError = nil
            persist()
            refreshJournalBusy()
            return true
        } catch {
            if intent == journalPathIntent {
                pendingJournalPath = nil
                journalError = "Could not use this Markdown file: \(error.localizedDescription)"
                refreshJournalBusy()
            }
            return false
        }
    }

    /// Nonblocking UI path selection. The returned value is available after the
    /// background worker has validated and synchronized the requested Markdown file.
    func setJournalPathAsync(_ path: String) async -> Bool {
        guard !isPreview else { preferences.journalPath = path; return true }
        guard let normalizedPath = normalizedJournalPath(path) else { return false }
        let intent = beginJournalPathChange(to: normalizedPath)

        return await withCheckedContinuation { continuation in
            journalPathWaiters[intent] = continuation
            enqueueJournalSync(
                path: normalizedPath,
                intent: intent,
                adoptsPath: true,
                createsIfMissing: true
            )
        }
    }

    private func synchronizeJournal() {
        guard !isPreview else { return }
        let path = pendingJournalPath ?? preferences.journalPath
        guard !path.isEmpty else { return }
        enqueueJournalSync(
            path: path,
            intent: journalPathIntent,
            adoptsPath: pendingJournalPath == path,
            createsIfMissing: !sessions.isEmpty || pendingJournalPath == path
        )
    }

    private func normalizedJournalPath(_ path: String) -> String? {
        let expanded = (path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"), !expanded.isEmpty else {
            journalError = "Choose an absolute path ending in .md."
            return nil
        }
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    private var currentJournalTargetPath: String {
        pendingJournalPath ?? preferences.journalPath
    }

    private func beginJournalPathChange(to path: String) -> Int {
        journalPathIntent += 1
        let intent = journalPathIntent
        pendingJournalPath = path
        for continuation in journalPathWaiters.values {
            continuation.resume(returning: false)
        }
        journalPathWaiters.removeAll()
        queuedJournalRequests = queuedJournalRequests.filter { $0.value.pathIntent == intent }
        journalError = nil
        refreshJournalBusy()
        return intent
    }

    private func enqueueJournalSync(path: String, intent: Int, adoptsPath: Bool, createsIfMissing: Bool) {
        guard intent == journalPathIntent, path == currentJournalTargetPath else { return }
        queuedJournalRequests[path] = JournalSyncRequest(
            path: path,
            pathIntent: intent,
            sessionRevision: journalSessionRevision,
            sessions: sessions,
            adoptsPath: adoptsPath,
            createsIfMissing: createsIfMissing
        )
        startQueuedJournalSync(for: path)
        refreshJournalBusy()
    }

    private func startQueuedJournalSync(for path: String) {
        guard !activeJournalPaths.contains(path), let request = queuedJournalRequests.removeValue(forKey: path) else { return }
        guard isCurrentJournalRequest(request) else {
            refreshJournalBusy()
            return
        }

        activeJournalPaths.insert(path)
        refreshJournalBusy()
        Task.detached(priority: .utility) { [weak self] in
            let result = AppModel.performJournalSync(request)
            guard let self else { return }
            await self.completeJournalSync(request, result: result)
        }
    }

    private func completeJournalSync(_ request: JournalSyncRequest, result: JournalSyncResult) {
        activeJournalPaths.remove(request.path)
        defer {
            startQueuedJournalSync(for: request.path)
            refreshJournalBusy()
        }

        guard isCurrentJournalRequest(request) else { return }

        switch result {
        case let .success(journalSessions):
            let cacheChanged = mergeJournalSessions(journalSessions)
            var shouldPersist = cacheChanged
            if request.adoptsPath {
                preferences.journalPath = request.path
                pendingJournalPath = nil
                shouldPersist = true
                journalPathWaiters.removeValue(forKey: request.pathIntent)?.resume(returning: true)
            }
            journalError = nil
            if shouldPersist { persist() }

            // A session may have completed while the worker held an older snapshot.
            // Queue the newest cache without overlapping work on this path.
            if journalSessionRevision != request.sessionRevision {
                synchronizeJournal()
            }

        case let .failure(message):
            if request.adoptsPath {
                pendingJournalPath = nil
                journalPathWaiters.removeValue(forKey: request.pathIntent)?.resume(returning: false)
            }
            journalError = "Markdown could not be updated. Your session is retained locally; reopen Still or save the path again to retry. \(message)"
        }
    }

    private func isCurrentJournalRequest(_ request: JournalSyncRequest) -> Bool {
        request.pathIntent == journalPathIntent && request.path == currentJournalTargetPath
    }

    private func mergeJournalSessions(_ journalSessions: [FocusSession]) -> Bool {
        let merged = Self.mergedSessions(sessions, journalSessions)
        guard merged.count != sessions.count else { return false }
        sessions = merged
        return true
    }

    private func refreshJournalBusy() {
        let target = currentJournalTargetPath
        journalIsBusy = !target.isEmpty && (activeJournalPaths.contains(target) || queuedJournalRequests[target] != nil)
    }

    private nonisolated static func performJournalSync(_ request: JournalSyncRequest) -> JournalSyncResult {
        let url = URL(fileURLWithPath: request.path)
        do {
            let exists = FileManager.default.fileExists(atPath: url.path)
            let existing = exists ? try MarkdownJournal.read(from: url) : []
            let merged = mergedSessions(request.sessions, existing)
            if exists || !merged.isEmpty || request.createsIfMissing {
                try MarkdownJournal.synchronize(sessions: merged, to: url)
            }
            return .success(merged)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private nonisolated static func mergedSessions(_ first: [FocusSession], _ second: [FocusSession]) -> [FocusSession] {
        var ids = Set<UUID>()
        let merged = (first + second).filter { ids.insert($0.id).inserted }
        return merged.sorted {
            if $0.completedAt == $1.completedAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.completedAt < $1.completedAt
        }
    }

    func openJournal() {
        guard allowsSystemIntegration else { return }
        guard !preferences.journalPath.isEmpty else { return }
        let path = preferences.journalPath
        Task { @MainActor [weak self] in
            guard let self, await self.setJournalPathAsync(path) else { return }
            NSWorkspace.shared.open(URL(fileURLWithPath: self.preferences.journalPath))
        }
    }
    func showJournalInFinder() {
        guard allowsSystemIntegration else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: preferences.journalPath)])
    }
    func enableNotifications() {
        guard allowsSystemIntegration else { return }
        Task {
            do { _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
            catch { notificationStatus = "Unavailable: \(error.localizedDescription)" }
            await refreshNotificationStatus()
            syncNotification(requestPermission: false)
            syncRestNotification()
        }
    }
    func openNotificationSettings() {
        guard allowsSystemIntegration else { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }
    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        hasNotificationPermission = false
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            hasNotificationPermission = true
            notificationStatus = settings.alertSetting == .enabled && settings.alertStyle != .none
                ? "Allowed" : "Banners off in System Settings"
        case .denied: notificationStatus = "Off in System Settings"
        case .notDetermined: notificationStatus = "Not requested"
        @unknown default: notificationStatus = "Unavailable"
        }
    }
    private func syncNotification(requestPermission: Bool) {
        guard allowsSystemIntegration else { return }
        systemChimeScheduled = false
        notificationGeneration += 1
        let generation = notificationGeneration
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["still.timer"])
        guard preferences.notificationsEnabled, timer.phase == .running, let deadline = timer.deadline else { return }
        let mode = timer.mode
        let soundEnabled = preferences.soundEnabled
        Task {
            if requestPermission {
                do { _ = try await center.requestAuthorization(options: [.alert, .sound]) }
                catch { notificationStatus = "Unavailable: \(error.localizedDescription)" }
            }
            await refreshNotificationStatus()
            guard generation == notificationGeneration, hasNotificationPermission, deadline > Date() else { return }
            let content = UNMutableNotificationContent()
            content.title = mode == .focus ? "A moment, well spent." : "Ready for a fresh start?"
            content.body = mode == .focus ? "Your focus session is complete. Take a slow breath and a little break." : "Your break is over. Come back to one thing that matters."
            // A running focus timer plays the selected tone itself at the live
            // transition. Leave its notification silent to prevent two chimes.
            // Breaks retain their existing system-notification sound behavior.
            let usesSystemChime = soundEnabled && mode != .focus
            if usesSystemChime { content.sound = preferences.timerTone.notificationSound }
            let id = "still.timer"
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                if generation == notificationGeneration {
                    systemChimeScheduled = usesSystemChime
                } else if timer.phase != .running || timer.deadline == nil {
                    // The session may have stopped while the system was accepting its request.
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                }
            } catch { notificationStatus = "Could not schedule: \(error.localizedDescription)" }
        }
    }
    /// A focus notification is intentionally silent while Still is alive to avoid
    /// duplicating the direct chime. On a normal quit, replace it with an audible
    /// fallback and wait only briefly for the notification service to accept it.
    func prepareNotificationForTermination() {
        guard allowsSystemIntegration,
              preferences.notificationsEnabled,
              preferences.soundEnabled,
              timer.phase == .running,
              timer.mode == .focus,
              let deadline = timer.deadline,
              deadline > Date() else { return }

        notificationGeneration += 1
        let content = UNMutableNotificationContent()
        content.title = "A moment, well spent."
        content.body = "Your focus session is complete. Take a slow breath and a little break."
        content.sound = preferences.timerTone.notificationSound
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)
        let request = UNNotificationRequest(identifier: "still.timer", content: content, trigger: trigger)
        let accepted = DispatchSemaphore(value: 0)
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if let error { Task { @MainActor in self?.notificationStatus = "Could not schedule: \(error.localizedDescription)" } }
            accepted.signal()
        }
        _ = accepted.wait(timeout: .now() + 0.35)
    }
    func syncRestNotification() {
        guard allowsSystemIntegration else { return }
        restNotificationGeneration += 1
        let generation = restNotificationGeneration
        let center = UNUserNotificationCenter.current()
        guard let request = RestSchedule.notificationRequest(for: preferences) else {
            center.removePendingNotificationRequests(withIdentifiers: [RestSchedule.notificationID])
            return
        }
        Task {
            await refreshNotificationStatus()
            guard generation == restNotificationGeneration else { return }
            guard hasNotificationPermission else {
                bedtimeNotificationStatus = "Daily notification: " + notificationStatus
                return
            }
            let pending = await center.pendingNotificationRequests()
            guard generation == restNotificationGeneration else { return }
            let existing = pending.first { $0.identifier == request.identifier }
            do {
                if existing?.trigger != request.trigger || existing?.content.body != request.content.body {
                    // Adding the same identifier replaces the previous bedtime without a gap.
                    try await center.add(request)
                }
                guard generation == restNotificationGeneration else { return }
                bedtimeNotificationStatus = notificationStatus == "Allowed"
                    ? "Daily notification scheduled." : "Daily notification scheduled. Banners are off."
            } catch {
                guard generation == restNotificationGeneration else { return }
                bedtimeNotificationStatus = "Could not schedule daily notification: \(error.localizedDescription)"
            }
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        var options: UNNotificationPresentationOptions = [.banner]
        if notification.request.content.sound != nil { options.insert(.sound) }
        completionHandler(options)
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in NotificationCenter.default.post(name: .showStill, object: nil) }
        completionHandler()
    }
    func persist() {
        guard !isPreview, canSave else { return }
        do {
            try FileManager.default.createDirectory(at: dataURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let archive = LocalArchive(timer: timer, sessions: sessions, preferences: preferences)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(archive).write(to: dataURL, options: .atomic)
            storageError = nil
        } catch { storageError = "Your session could not be saved: \(error.localizedDescription)" }
    }
    private func load() {
        guard FileManager.default.fileExists(atPath: dataURL.path) else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let archive = try decoder.decode(LocalArchive.self, from: Data(contentsOf: dataURL))
            timer = archive.timer
            sessions = archive.sessions
            preferences = archive.preferences
            preferences.focusMinutes = min(180, max(1, preferences.focusMinutes))
            preferences.shortBreakMinutes = min(60, max(1, preferences.shortBreakMinutes))
            preferences.longBreakMinutes = min(90, max(1, preferences.longBreakMinutes))
        } catch {
            let backup = dataURL.deletingLastPathComponent().appendingPathComponent("state-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            do {
                try FileManager.default.copyItem(at: dataURL, to: backup)
                storageError = "Could not read saved data. The original is preserved as \(backup.lastPathComponent)."
            } catch {
                canSave = false
                storageError = "Could not read or back up saved data. Saving is paused to preserve the original."
            }
        }
    }
}

extension Notification.Name { static let showStill = Notification.Name("showStill") }
