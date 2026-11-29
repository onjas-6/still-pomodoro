// Created 2026-11-25 · Codex
import SwiftUI

/// Geometry shared by the completion view and its borderless AppKit canvas.
/// The canvas inset must cover the strongest glow so the panel's backing store
/// never cuts it off at either side.
enum FocusCompletionMetrics {
    static let cardWidth: CGFloat = 400
    static let glowInset: CGFloat = 28
    // Leave a little display margin after the canvas so its transparent edge
    // never falls beyond the visible frame.
    static let screenRightInset: CGFloat = 34
    static let screenTopInset: CGFloat = 42
}

/// A local, actionable focus-completion cue. It stays visible independently of
/// the system notification sound, so completing a session remains apparent when
/// the Mac or Still's chime is muted.
struct FocusCompletionView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StoredViewState private var glowing = false

    private var isDark: Bool { colorScheme == .dark }
    private var fill: Color { isDark ? Color(red: 0.08, green: 0.16, blue: 0.11) : Color(red: 0.91, green: 0.98, blue: 0.92) }
    private var primary: Color { isDark ? Color(red: 0.67, green: 0.95, blue: 0.73) : Color(red: 0.08, green: 0.29, blue: 0.17) }
    private var secondary: Color { isDark ? Color.white.opacity(0.76) : Color.black.opacity(0.62) }
    private var accent: Color { isDark ? Color(red: 0.36, green: 0.82, blue: 0.49) : Color(red: 0.13, green: 0.38, blue: 0.27) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                Text("Focus complete")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(primary)

            let duration = Duration.seconds(model.timer.elapsed(at: model.now).rounded(.down))
            Text("\(duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))) completed")
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                Button("Not now") { model.dismissFocusCompletionAlert() }
                    .buttonStyle(.borderless)
                Spacer()
                Button(model.focusCompletionBreakButtonTitle) { model.primaryAction() }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
            }
            .controlSize(.regular)
        }
        .padding(24)
        .frame(width: FocusCompletionMetrics.cardWidth)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(fill)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(accent.opacity(glowing ? 0.92 : 0.35), lineWidth: glowing ? 4 : 2)
                }
                .shadow(color: accent.opacity(glowing ? 0.42 : 0.16), radius: glowing ? 20 : 10)
        }
        // This transparent canvas is part of the view's intrinsic size. It gives
        // the animated shadow equal room on all four sides while keeping the
        // card itself at the established 400 pt width.
        .padding(FocusCompletionMetrics.glowInset)
        .fixedSize(horizontal: true, vertical: true)
        .foregroundStyle(primary)
        .task(id: reduceMotion) {
            guard !reduceMotion else {
                glowing = false
                return
            }
            // A short acknowledgement pulse is noticeable without leaving a
            // continuous compositor animation behind while the cue is open.
            withAnimation(.easeInOut(duration: 0.65)) { glowing = true }
            do {
                try await Task.sleep(for: .milliseconds(650))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.65)) { glowing = false }
        }
        .preferredColorScheme(model.preferences.preferredColorScheme())
        .accessibilityElement(children: .contain)
    }
}
