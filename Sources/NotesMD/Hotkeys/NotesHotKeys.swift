import AppKit
import Carbon

/// Registers NotesMD's shortcuts as system hot keys while Notes or NotesMD is in front.
/// Hot keys need no permission and are consumed before they reach Notes.
final class NotesHotKeys {
    private struct Shortcut {
        let key: Int
        let shift: Bool
    }

    private static let signature: OSType = 0x4E4D4421 // "NMD!"
    private static let shortcuts = [
        Shortcut(key: kVK_Return, shift: true),
        Shortcut(key: kVK_ANSI_KeypadEnter, shift: true),
        Shortcut(key: kVK_ANSI_P, shift: true),
        Shortcut(key: kVK_ANSI_M, shift: true),
        Shortcut(key: kVK_ANSI_O, shift: false),
    ]

    var onPress: ((CGKeyCode, CGEventFlags) -> Void)?
    private var handler: EventHandlerRef?
    private var registered: [EventHotKeyRef] = []
    private var observer: NSObjectProtocol?
    private var enabled = false

    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else { return }
        self.enabled = enabled
        if enabled {
            installHandler()
            observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self?.sync(frontmost: app ?? NSWorkspace.shared.frontmostApplication)
            }
            sync(frontmost: NSWorkspace.shared.frontmostApplication)
        } else {
            if let observer {
                NSWorkspace.shared.notificationCenter.removeObserver(observer)
                self.observer = nil
            }
            unregister()
        }
    }

    private func sync(frontmost: NSRunningApplication?) {
        let bundleID = frontmost?.bundleIdentifier
        let wanted = enabled && bundleID != nil
            && (bundleID == NotesBridge.bundleID || bundleID == Bundle.main.bundleIdentifier)
        if !wanted {
            unregister()
        } else if registered.isEmpty {
            register()
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &id
                )
                guard status == noErr, id.signature == NotesHotKeys.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let hotKeys = Unmanaged<NotesHotKeys>.fromOpaque(userData).takeUnretainedValue()
                hotKeys.pressed(Int(id.id))
                return noErr
            },
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
    }

    private func register() {
        guard handler != nil else { return }
        for (index, shortcut) in Self.shortcuts.enumerated() {
            let modifiers = shortcut.shift ? cmdKey | shiftKey : cmdKey
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(shortcut.key),
                UInt32(modifiers),
                EventHotKeyID(signature: Self.signature, id: UInt32(index)),
                GetEventDispatcherTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                registered.append(ref)
            }
        }
    }

    private func unregister() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered.removeAll()
    }

    private func pressed(_ index: Int) {
        guard Self.shortcuts.indices.contains(index) else { return }
        let shortcut = Self.shortcuts[index]
        let flags: CGEventFlags = shortcut.shift ? [.maskCommand, .maskShift] : .maskCommand
        onPress?(CGKeyCode(shortcut.key), flags)
    }
}
