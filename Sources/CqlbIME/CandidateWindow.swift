import AppKit
import CqlbCore
import CqlbCandidateUI

/// Non-activating floating panel that displays the engine's candidate list.
///
/// Positioning: the caret rect is provided by the IMK input controller, which
/// asks the client directly. When the client returns a zero rect (Terminal,
/// some Carbon apps), the panel falls back to a fixed spot near the bottom of
/// the screen.
final class CandidateWindowController {
    static let shared = CandidateWindowController()

    private let window: NSPanel
    private let panelView: CandidatePanelView
    private(set) var visible = false

    private init() {
        let initialFrame = NSRect(x: 0, y: 0, width: 400, height: 60)
        let panel = NSPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = NSColor.clear
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        // Hidden state is alpha 0, not ordered out: ignore the mouse until
        // `show` makes the panel visible (it re-enables events for
        // click-to-select).
        panel.ignoresMouseEvents = true

        panelView = CandidatePanelView(frame: initialFrame)
        panel.contentView = panelView
        self.window = panel
    }

    /// Show or update the candidate window.
    ///
    /// - Parameters:
    ///   - caretRect: screen-coordinate rect of the client's text caret
    ///     (bottom-left origin). `.zero` falls back to a fixed position.
    ///   - appearance: defaults to the live config; injectable for the
    ///     `--preview-candidates` development mode.
    func show(
        state: EngineState,
        near caretRect: NSRect,
        appearance: Config.Appearance = EngineHost.shared.currentConfig.appearance,
        onSelect: ((Int) -> Void)? = nil
    ) {
        panelView.onSelect = onSelect
        applyColorScheme(appearance.colorScheme)

        let hasCaret = !(caretRect.size == .zero || (caretRect.origin.x == 0 && caretRect.origin.y == 0))
        // Use the screen that contains the caret, not `NSScreen.main` (the
        // screen with the key window), so the panel follows the text field on
        // multi-display setups.
        let caretPoint = NSPoint(x: caretRect.midX, y: caretRect.midY)
        let screen = (hasCaret ? NSScreen.screens.first { $0.frame.contains(caretPoint) } : nil)
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let size = panelView.update(
            state: state, appearance: appearance, maxWidth: screenFrame.width - 16, animated: visible
        )
        let gap: CGFloat = 6
        var origin = NSPoint(x: caretRect.minX, y: caretRect.minY - size.height - gap)
        if !hasCaret {
            origin = NSPoint(
                x: screenFrame.midX - size.width / 2,
                y: screenFrame.minY + 200
            )
        }
        if origin.x + size.width > screenFrame.maxX { origin.x = screenFrame.maxX - size.width - 8 }
        if origin.x < screenFrame.minX { origin.x = screenFrame.minX + 8 }
        if origin.y < screenFrame.minY {
            // Not enough room below the caret (text field near the bottom of
            // the screen): flip above the line instead of clamping, which
            // would cover the text being typed.
            origin.y = hasCaret ? caretRect.maxY + gap : screenFrame.minY + 8
        }
        if origin.y + size.height > screenFrame.maxY { origin.y = screenFrame.maxY - size.height }

        let newFrame = NSRect(origin: origin, size: size)
        if window.frame != newFrame {
            // The candidate view has already invalidated its content. Let
            // AppKit coalesce paints instead of drawing inside the IMK key event.
            window.setFrame(newFrame, display: false)
        }
        if !visible {
            visible = true
            panelView.setAnimating(true)
            // A short code may commit before a fade-in even finishes.
            window.ignoresMouseEvents = false
            window.alphaValue = 1
            window.orderFrontRegardless()
        }
    }

    func hide() {
        guard visible else { return }
        window.alphaValue = 0
        // Alpha 0 alone leaves the window in place; stop it from taking
        // clicks aimed at the text underneath while hidden.
        window.ignoresMouseEvents = true
        panelView.onSelect = nil
        visible = false
        // No repeating animation while the panel is invisible.
        panelView.setAnimating(false)
    }

    private func applyColorScheme(_ scheme: Config.Appearance.ColorScheme) {
        let appearance: NSAppearance?
        switch scheme {
        case .system:
            // A floating panel without a parent window needs an explicit
            // appearance to pick up system dark mode — `nil` (inherit)
            // leaves it stuck on the first appearance it saw.
            appearance = NSApp.effectiveAppearance
        case .light:
            appearance = NSAppearance(named: .aqua)
        case .dark:
            appearance = NSAppearance(named: .darkAqua)
        }
        if window.appearance !== appearance { window.appearance = appearance }
    }
}
