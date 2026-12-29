import AppKit
import SwiftUI

@MainActor
final class OverlayController {
    private let state: AppState
    private let paletteSelection = PanelSelection()
    private let slashSelection = PanelSelection()
    private let quickOpenSelection = PanelSelection()
    private let toolbarReveal = RevealClock()
    private let paletteReveal = RevealClock()
    private let slashReveal = RevealClock()
    private let quickOpenReveal = RevealClock()
    private let templateReveal = RevealClock()
    private let tocReveal = RevealClock()
    private let previewReveal = RevealClock()
    private var closingPanels = Set<ObjectIdentifier>()
    private var toolbarWasVisible = false
    private var toolbarPanel: NSPanel?
    private var palettePanel: NSPanel?
    private var slashPanel: NSPanel?
    private var quickOpenPanel: NSPanel?
    private var tocPanel: NSPanel?
    private var previewPanel: NSPanel?
    private var templatePanel: NSPanel?
    private var inlinePanel: NSPanel?
    private var onboardingWindow: NSWindow?

    private let chromeRadius: CGFloat = 16

    init(state: AppState) {
        self.state = state
        buildToolbar()
        inlinePanel = makeHUDPanel(size: NSSize(width: 360, height: 40))
        inlinePanel?.contentView = NSHostingView(rootView: InlineToolbarView(state: state))
    }

    func tick() {
        let capturing = state.isCapturingKeys
        let leaveChromeAlone = state.notesFrontmost && state.typing.isTyping && !capturing

        if state.paletteVisible, palettePanel?.isVisible != true {
            paletteSelection.reset()
        }
        showKeyPanel(state.paletteVisible, panel: &palettePanel, size: NSSize(width: 520, height: 420), reveal: paletteReveal) {
            PaletteView(state: self.state, selection: self.paletteSelection, reveal: self.paletteReveal)
        }
        if state.slashVisible, slashPanel?.isVisible != true {
            slashSelection.reset()
        }
        showKeyPanel(state.slashVisible, panel: &slashPanel, size: NSSize(width: 360, height: 320), reveal: slashReveal) {
            SlashView(state: self.state, selection: self.slashSelection, reveal: self.slashReveal)
        }
        if state.quickOpenVisible, quickOpenPanel?.isVisible != true {
            quickOpenSelection.reset()
        }
        showKeyPanel(state.quickOpenVisible, panel: &quickOpenPanel, size: NSSize(width: 480, height: 420), reveal: quickOpenReveal) {
            QuickOpenView(state: self.state, selection: self.quickOpenSelection, reveal: self.quickOpenReveal)
        }
        showKeyPanel(state.templatePickerVisible, panel: &templatePanel, size: NSSize(width: 320, height: 280), reveal: templateReveal) {
            TemplatePickerView(state: self.state, reveal: self.templateReveal)
        }
        showOrHideHUD(state.tocVisible && state.notesFrontmost, panel: &tocPanel, size: NSSize(width: 260, height: 320), stacked: false, reveal: tocReveal) {
            TOCView(state: self.state, reveal: self.tocReveal)
        }
        showOrHideHUD(state.previewVisible && state.notesFrontmost, panel: &previewPanel, size: NSSize(width: 280, height: 420), stacked: true, reveal: previewReveal) {
            MarkdownPreviewView(state: self.state, reveal: self.previewReveal)
        }

        if capturing || state.typing.isTyping {
            inlinePanel?.orderOut(nil)
        } else {
            positionInlineToolbar()
        }

        if !leaveChromeAlone {
            let shouldShowToolbar = state.toolbarVisible && state.notesRunning && state.notesFrontmost && !capturing
            if shouldShowToolbar {
                let opening = toolbarPanel?.isVisible != true || isClosing(toolbarPanel)
                followNotesWindow()
                if opening, NotesWindowTracker.frontNotesFrame() != nil {
                    toolbarPanel?.orderFrontRegardless()
                    present(toolbarPanel, from: nil)
                    toolbarReveal.begin()
                }
                toolbarWasVisible = NotesWindowTracker.frontNotesFrame() != nil
            } else if capturing {
                toolbarPanel?.orderBack(nil)
            } else if toolbarWasVisible {
                dismiss(toolbarPanel)
                toolbarWasVisible = false
            }
        }

        if state.onboardingVisible {
            showOnboarding()
        } else if let window = onboardingWindow, window.isVisible {
            window.orderOut(nil)
            if !capturing {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    private func positionInlineToolbar() {
        guard state.showsFollowUI,
              let bounds = state.selectionBounds,
              bounds.width > 1,
              bounds.height > 1 else {
            inlinePanel?.orderOut(nil)
            return
        }
        let size = NSSize(width: 360, height: 40)
        var x = bounds.minX
        var y = bounds.maxY + 8
        if let screen = NSScreen.screens.first(where: { $0.frame.intersects(bounds) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame {
            x = min(max(x, screen.minX + 8), screen.maxX - size.width - 8)
            if y + size.height > screen.maxY - 8 {
                y = max(screen.minY + 8, bounds.minY - size.height - 8)
            }
        }
        inlinePanel?.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        inlinePanel?.orderFrontRegardless()
    }

    private func showKeyPanel<V: View>(
        _ visible: Bool,
        panel: inout NSPanel?,
        size: NSSize,
        reveal: RevealClock,
        @ViewBuilder content: () -> V
    ) {
        if visible {
            if panel == nil {
                panel = makeKeyPanel(size: size)
            }
            let opening = panel?.isVisible != true || isClosing(panel)
            if opening {
                let hosting = NSHostingView(rootView: content())
                hosting.wantsLayer = true
                hosting.layer?.backgroundColor = NSColor.clear.cgColor
                panel?.contentView = hosting
                placeMenu(panel, size: size)
                reveal.begin()
                present(panel, from: expansionAnchor(), makeKey: true)
                state.menuAnchor = nil
            } else if panel?.isKeyWindow != true {
                NSApp.activate()
                panel?.makeKeyAndOrderFront(nil)
            }
        } else {
            dismiss(panel)
        }
    }

    private func showOrHideHUD<V: View>(
        _ visible: Bool,
        panel: inout NSPanel?,
        size: NSSize,
        stacked: Bool,
        reveal: RevealClock,
        @ViewBuilder content: () -> V
    ) {
        if visible {
            if panel == nil {
                panel = makeHUDPanel(size: size)
            }
            let opening = panel?.isVisible != true || isClosing(panel)
            if opening {
                setHUDContent(panel, content(), glass: true)
                reveal.begin()
            }
            if let frame = accessoryFrame(size: size, stacked: stacked) {
                if opening {
                    panel?.setFrame(frame, display: false)
                    present(panel, from: expansionAnchor())
                    state.menuAnchor = nil
                } else {
                    setFrameIfNeeded(panel, frame)
                }
            } else if opening {
                present(panel, from: expansionAnchor())
                state.menuAnchor = nil
            }
        } else {
            dismiss(panel)
        }
    }

    /// Sit beside the icon toolbar, never over the note body.
    private func accessoryFrame(size: NSSize, stacked: Bool) -> CGRect? {
        guard let notes = NotesWindowTracker.frontNotesFrame() else { return nil }
        let screen = NSScreen.screens.first { $0.frame.intersects(notes) }?.visibleFrame
            ?? NSScreen.main?.visibleFrame
        guard let visible = screen else { return nil }
        let toolbarWidth: CGFloat = 64
        let gap: CGFloat = 10
        var y = min(notes.maxY - size.height - 12, visible.maxY - size.height - 12)
        if stacked {
            y = max(visible.minY + 12, y - 40)
        }
        let rightX = notes.maxX + gap + toolbarWidth + gap
        if rightX + size.width <= visible.maxX - 8 {
            return CGRect(x: rightX, y: max(visible.minY + 12, y), width: size.width, height: size.height)
        }
        let leftX = notes.minX - gap - size.width
        if leftX >= visible.minX + 8 {
            return CGRect(x: leftX, y: max(visible.minY + 12, y), width: size.width, height: size.height)
        }
        return CGRect(
            x: visible.maxX - size.width - 16,
            y: visible.minY + 16,
            width: size.width,
            height: size.height
        )
    }

    /// Opens beside the sidebar, level with the click that asked for the menu.
    private func placeMenu(_ panel: NSPanel?, size: NSSize) {
        guard let panel else { return }
        let anchor = state.menuAnchor
        let screen = NSScreen.screens.first { screen in
            guard let anchor else { return false }
            return screen.frame.contains(anchor)
        }?.visibleFrame ?? NSScreen.main?.visibleFrame
        guard let visible = screen else { return }

        let origin: CGPoint
        if let toolbar = toolbarPanel?.frame, toolbarPanel?.isVisible == true {
            let opensRight = toolbar.midX >= (NotesWindowTracker.frontNotesFrame()?.midX ?? toolbar.midX)
            let x = opensRight ? toolbar.maxX + 8 : toolbar.minX - 8 - size.width
            let y = (anchor?.y ?? toolbar.midY) - size.height / 2
            origin = CGPoint(
                x: min(max(x, visible.minX + 8), visible.maxX - size.width - 8),
                y: min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
            )
        } else if let anchor {
            origin = CGPoint(
                x: min(max(anchor.x - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8),
                y: min(max(anchor.y - size.height / 2, visible.minY + 8), visible.maxY - size.height - 8)
            )
        } else {
            origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + 60)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    private func buildToolbar() {
        let panel = makeHUDPanel(size: NSSize(width: 64, height: 640))
        toolbarPanel = panel
        setHUDContent(panel, ToolbarView(state: state, reveal: toolbarReveal), glass: true)
    }

    private func followNotesWindow() {
        var height: CGFloat = 640
        if let notes = NotesWindowTracker.frontNotesFrame() {
            height = min(640, max(360, notes.height - 24))
        }
        let size = CGSize(width: 64, height: height)
        guard let frame = NotesWindowTracker.dockedToolbarFrame(toolbarSize: size) else {
            toolbarPanel?.orderOut(nil)
            return
        }
        guard let panel = toolbarPanel else { return }
        let current = panel.frame
        let moved = abs(current.minX - frame.minX) > 2
            || abs(current.minY - frame.minY) > 2
            || abs(current.width - frame.width) > 2
            || abs(current.height - frame.height) > 2
        if moved {
            panel.setFrame(frame, display: false)
            panel.invalidateShadow()
        }
    }

    /// Click point, or the middle of the sidebar when the menu was opened from the keyboard.
    private func expansionAnchor() -> CGPoint? {
        if let anchor = state.menuAnchor { return anchor }
        guard let toolbar = toolbarPanel, toolbar.isVisible else { return nil }
        return CGPoint(x: toolbar.frame.midX, y: toolbar.frame.midY)
    }

    private func showOnboarding() {
        if onboardingWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 580, height: 500),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Welcome to NotesMD"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: OnboardingView(state: state))
            onboardingWindow = window
        }
        if onboardingWindow?.isVisible != true {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            onboardingWindow?.center()
            onboardingWindow?.makeKeyAndOrderFront(nil)
        }
    }

    private func makeHUDPanel(size: NSSize) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        configure(panel)
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }

    private func makeKeyPanel(size: NSSize) -> KeyablePanel {
        let panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        configure(panel)
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .modalPanel
        return panel
    }

    private func configure(_ panel: NSPanel) {
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
    }

    private func setHUDContent<V: View>(_ panel: NSPanel?, _ view: V, glass: Bool = false) {
        guard let panel else { return }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: panel.frame.size)
        wrapHUD(hosting, in: panel, glass: glass)
    }

    private func wrapHUD(_ view: NSView, in panel: NSPanel, glass: Bool = false) {
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: panel.frame.size))
        effect.material = glass ? .hudWindow : .contentBackground
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.isEmphasized = !glass
        effect.wantsLayer = true
        effect.layer?.cornerRadius = chromeRadius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        view.frame = effect.bounds
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        effect.addSubview(view)
        panel.contentView = effect
        panel.invalidateShadow()
    }

    private func isClosing(_ panel: NSPanel?) -> Bool {
        guard let panel else { return false }
        return closingPanels.contains(ObjectIdentifier(panel))
    }

    /// Grows the panel out of the click, or fades it in when there is no click.
    private func present(_ panel: NSPanel?, from anchor: CGPoint?, makeKey: Bool = false) {
        guard let panel else { return }
        closingPanels.remove(ObjectIdentifier(panel))
        panel.alphaValue = 1
        if makeKey {
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
        } else if !panel.isVisible {
            panel.orderFrontRegardless()
        }

        guard let view = panel.contentView else { return }
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        layer.removeAnimation(forKey: "notesmd.expand")
        layer.removeAnimation(forKey: "notesmd.fade")

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion || anchor == nil {
            layer.opacity = 0
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = reduceMotion ? 0.12 : 0.22
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "notesmd.fade")
            layer.opacity = 1
            return
        }

        let local = view.convert(panel.convertPoint(fromScreen: anchor!), from: nil)
        let bounds = view.bounds
        let unit = CGPoint(
            x: bounds.width > 1 ? min(max(local.x / bounds.width, 0), 1) : 0.5,
            y: bounds.height > 1 ? min(max(local.y / bounds.height, 0), 1) : 0.5
        )
        let oldAnchor = layer.anchorPoint
        let oldPosition = layer.position
        layer.anchorPoint = unit
        layer.position = CGPoint(
            x: oldPosition.x + (unit.x - oldAnchor.x) * bounds.width,
            y: oldPosition.y + (unit.y - oldAnchor.y) * bounds.height
        )

        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = CATransform3DMakeScale(0.18, 0.18, 1)
        scale.toValue = CATransform3DIdentity
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 0.38
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
        layer.add(group, forKey: "notesmd.expand")
        layer.transform = CATransform3DIdentity
        layer.opacity = 1

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak layer] in
            guard let layer else { return }
            layer.anchorPoint = oldAnchor
            layer.position = oldPosition
        }
    }

    private func dismiss(_ panel: NSPanel?) {
        guard let panel, panel.isVisible else { return }
        let id = ObjectIdentifier(panel)
        if closingPanels.contains(id) { return }
        closingPanels.insert(id)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0.08 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.closingPanels.contains(id) else { return }
            panel.orderOut(nil)
            panel.alphaValue = 1
            self.closingPanels.remove(id)
        })
    }

    private func setFrameIfNeeded(_ panel: NSPanel?, _ rect: CGRect) {
        guard let panel else { return }
        let current = panel.frame
        let moved = abs(current.minX - rect.minX) > 2
            || abs(current.minY - rect.minY) > 2
            || abs(current.width - rect.width) > 2
            || abs(current.height - rect.height) > 2
        if moved {
            panel.setFrame(rect, display: false)
            panel.invalidateShadow()
        }
    }
}
