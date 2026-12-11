import AppKit
import SwiftUI

/// A small overlay in the top-right corner of the screen, like the system's
/// volume / brightness HUD. Doesn't take focus or clicks, shows on every
/// Space (and over full-screen apps), and fades out on its own. A new alert
/// replaces the one on screen.
final class ChangeHUD {
    static let shared = ChangeHUD()

    private static let visibleFor: Duration = .milliseconds(1600)
    private static let margin: CGFloat = 12

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ alert: ChangeAlert) {
        let panel = panel ?? makePanel()
        self.panel = panel

        let hosting = NSHostingView(rootView: ChangeHUDView(alert: alert))
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)
        position(panel)

        if !panel.isVisible || panel.alphaValue < 1 {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        }

        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: Self.visibleFor)
            guard !Task.isCancelled else { return }
            self?.fadeOut()
        }
    }

    private func fadeOut() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; panel.animator().alphaValue = 0 }) {
            // Only hide if no new alert came in meanwhile.
            MainActor.assumeIsolated { if panel.alphaValue == 0 { panel.orderOut(nil) } }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }

    /// Top-right of the screen the mouse is on (that's where the user looks).
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - Self.margin,
                                     y: area.maxY - size.height - Self.margin))
    }
}

struct ChangeHUDView: View {
    let alert: ChangeAlert

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: alert.symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(alert.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(alert.value)
                    .font(.headline)
                if let detail = alert.detail {
                    Text(detail)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let level = alert.level {
                    LevelMeter(current: level.current, max: level.max)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 260)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(.primary.opacity(0.08)))
    }
}

private struct LevelMeter: View {
    let current: Int
    let max: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...Swift.max(max, 1), id: \.self) { i in
                Capsule()
                    .fill(i <= current ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Level \(current) of \(max)")
    }
}

#Preview {
    ChangeHUDView(alert: .sample).padding()
}
