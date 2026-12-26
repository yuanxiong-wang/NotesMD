import ApplicationServices
import Carbon
import CoreGraphics
import Foundation

final class KeyEventTap {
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

    var isTyping: Bool {
        ProcessInfo.processInfo.systemUptime - lastEditUptime < 2.0
    }

    @discardableResult
    func start() -> Bool {
        stop()
        let thread = Thread { [weak self] in
            self?.runTapLoop()
        }
        thread.name = "NotesMD.KeyEventTap"
        tapThread = thread
        thread.start()
        return true
    }

    func stop() {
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
        }
        while thread?.isExecuting == true, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        source = nil
        port = nil
        tapRunLoop = nil
        tapThread = nil
    }

    private func runTapLoop() {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let info = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<KeyEventTap>.fromOpaque(refcon).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let port = tap.port {
                        CGEvent.tapEnable(tap: port, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }
                guard type == .keyDown else {
                    return Unmanaged.passUnretained(event)
                }

                let flags = event.flags
                let command = flags.contains(.maskCommand)
                if !command && !tap.paletteCapturing {
                    tap.lastEditUptime = ProcessInfo.processInfo.systemUptime
                    return Unmanaged.passUnretained(event)
                }

                let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
                if tap.paletteCapturing, let paletteKey = PaletteKey(keyCode: key, flags: flags) {
                    DispatchQueue.main.async {
                        PaletteKeyPost.send(paletteKey)
                    }
                    return nil
                }

                guard command,
                      !flags.contains(.maskAlternate),
                      !flags.contains(.maskControl),
                      tap.notesFrontmost else {
                    return Unmanaged.passUnretained(event)
                }

                let shift = flags.contains(.maskShift)
                if shift, key == CGKeyCode(kVK_Return) || key == CGKeyCode(kVK_ANSI_KeypadEnter) {
                    DispatchQueue.main.async { tap.onPalette?() }
                    return nil
                }
                if shift, key == CGKeyCode(kVK_ANSI_P) {
                    DispatchQueue.main.async { tap.onSlash?() }
                    return nil
                }
                if shift, key == CGKeyCode(kVK_ANSI_M) {
                    DispatchQueue.main.async { tap.onToolbar?() }
                    return nil
                }
                if !shift, key == CGKeyCode(kVK_ANSI_O) {
                    DispatchQueue.main.async { tap.onQuickOpen?() }
                    return nil
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: info
        ) else {
            return
        }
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
