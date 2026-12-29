import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import NotesMDCore

final class KeyEventTap {
    /// Marks keys NotesMD posts to Notes, so they are not taken for shortcuts.
    static let syntheticMarker: Int64 = 0x4E4D44

    var onPalette: (() -> Void)?
    var onSlash: (() -> Void)?
    var onToolbar: (() -> Void)?
    var onQuickOpen: (() -> Void)?

    private let lock = NSLock()
    private var paletteCapturingFlag = false
    private var notesFrontmostFlag = false
    private var lastEditUptimeValue: TimeInterval = 0

    var paletteCapturing: Bool {
        get { lock.lock(); defer { lock.unlock() }; return paletteCapturingFlag }
        set { lock.lock(); paletteCapturingFlag = newValue; lock.unlock() }
    }

    var notesFrontmost: Bool {
        get { lock.lock(); defer { lock.unlock() }; return notesFrontmostFlag }
        set { lock.lock(); notesFrontmostFlag = newValue; lock.unlock() }
    }

    var lastEditUptime: TimeInterval {
        get { lock.lock(); defer { lock.unlock() }; return lastEditUptimeValue }
        set { lock.lock(); lastEditUptimeValue = newValue; lock.unlock() }
    }

    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var target: KeyTapTarget = .none
    private var localMonitor: Any?
    private let hotKeys = NotesHotKeys()

    init() {
        hotKeys.onPress = { [weak self] key, flags in
            _ = self?.handleShortcut(key: key, flags: flags)
        }
    }

    var isTyping: Bool {
        ProcessInfo.processInfo.systemUptime - lastEditUptime < 2.0
    }

    /// Keeps the listener matched to the current permission and Notes process.
    func update(access: ControlAccess, notesPID: pid_t?) {
        setLocalMonitor(enabled: access == .notesOnly)
        hotKeys.setEnabled(access == .notesOnly)
        let wanted = KeyTapTarget.resolve(access: access, notesPID: notesPID)
        if wanted == target, tapThread?.isExecuting == true { return }
        if wanted == .none {
            if tapThread != nil { stopTap() }
            return
        }
        startTap(wanted)
    }

    func stop() {
        setLocalMonitor(enabled: false)
        hotKeys.setEnabled(false)
        stopTap()
    }

    private func startTap(_ wanted: KeyTapTarget) {
        stopTap()
        target = wanted
        let thread = Thread { [weak self] in
            self?.runTapLoop(wanted)
        }
        thread.name = "NotesMD.KeyEventTap"
        tapThread = thread
        thread.start()
    }

    private func stopTap() {
        let thread = tapThread
        let deadline = Date().addingTimeInterval(1)
        while tapRunLoop == nil, thread?.isExecuting == true, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        if let tapRunLoop {
            CFRunLoopStop(tapRunLoop)
        }
        if let source, let tapRunLoop {
            CFRunLoopRemoveSource(tapRunLoop, source, .commonModes)
        }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        while thread?.isExecuting == true, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        source = nil
        port = nil
        tapRunLoop = nil
        tapThread = nil
        target = .none
    }

    /// A tap on Notes does not see keys typed into NotesMD's own panels.
    private func setLocalMonitor(enabled: Bool) {
        if enabled, localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                let modifiers = event.modifierFlags
                var flags: CGEventFlags = []
                if modifiers.contains(.command) { flags.insert(.maskCommand) }
                if modifiers.contains(.shift) { flags.insert(.maskShift) }
                if modifiers.contains(.option) { flags.insert(.maskAlternate) }
                if modifiers.contains(.control) { flags.insert(.maskControl) }
                return self.handle(key: CGKeyCode(event.keyCode), flags: flags) ? nil : event
            }
        } else if !enabled, let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    /// Returns true when the key was consumed.
    private func handle(key: CGKeyCode, flags: CGEventFlags) -> Bool {
        let command = flags.contains(.maskCommand)
        if !command && !paletteCapturing {
            lastEditUptime = ProcessInfo.processInfo.systemUptime
            return false
        }

        if paletteCapturing, let paletteKey = PaletteKey(keyCode: key, flags: flags) {
            DispatchQueue.main.async {
                PaletteKeyPost.send(paletteKey)
            }
            return true
        }

        guard notesFrontmost else { return false }
        return handleShortcut(key: key, flags: flags)
    }

    private func handleShortcut(key: CGKeyCode, flags: CGEventFlags) -> Bool {
        guard flags.contains(.maskCommand),
              !flags.contains(.maskAlternate),
              !flags.contains(.maskControl) else {
            return false
        }

        let shift = flags.contains(.maskShift)
        if shift, key == CGKeyCode(kVK_Return) || key == CGKeyCode(kVK_ANSI_KeypadEnter) {
            DispatchQueue.main.async { self.onPalette?() }
            return true
        }
        if shift, key == CGKeyCode(kVK_ANSI_P) {
            DispatchQueue.main.async { self.onSlash?() }
            return true
        }
        if shift, key == CGKeyCode(kVK_ANSI_M) {
            DispatchQueue.main.async { self.onToolbar?() }
            return true
        }
        if !shift, key == CGKeyCode(kVK_ANSI_O) {
            DispatchQueue.main.async { self.onQuickOpen?() }
            return true
        }
        return false
    }

    private func runTapLoop(_ wanted: KeyTapTarget) {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let info = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<KeyEventTap>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = tap.port {
                    CGEvent.tapEnable(tap: port, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }
            guard type == .keyDown,
                  event.getIntegerValueField(.eventSourceUserData) != KeyEventTap.syntheticMarker else {
                return Unmanaged.passUnretained(event)
            }
            let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            return tap.handle(key: key, flags: event.flags) ? nil : Unmanaged.passUnretained(event)
        }

        let created: CFMachPort?
        switch wanted {
        case .none:
            created = nil
        case .session:
            created = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: callback,
                userInfo: info
            )
        case .process(let pid):
            created = CGEvent.tapCreateForPid(
                pid: pid,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: callback,
                userInfo: info
            )
        }
        guard let port = created else { return }
        self.port = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        self.source = source
        let runLoop = CFRunLoopGetCurrent()
        tapRunLoop = runLoop
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        CFRunLoopRun()
    }
}
