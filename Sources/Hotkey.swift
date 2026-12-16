import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Registers the one global shortcut the app has. Carbon hot keys work from
/// any app and need no accessibility permission.
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    var action: (() -> Void)?
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Replaces the registered shortcut. Returns false when macOS refuses it,
    /// which happens when another app already holds the same keys.
    @discardableResult
    func register(_ hotkey: Hotkey?) -> Bool {
        if let reference {
            UnregisterEventHotKey(reference)
            self.reference = nil
        }
        guard let hotkey else { return true }
        installHandler()
        let id = EventHotKeyID(signature: OSType(0x4F45_4244), id: 1)
        let status = RegisterEventHotKey(
            hotkey.keyCode, hotkey.modifiers, id, GetApplicationEventTarget(), 0, &reference)
        return status == noErr
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotkeyCenter.shared.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
    }
}

extension Hotkey {
    private static let keyNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// Builds a shortcut from a key press, or nil when it has no ⌘, ⌥ or ⌃ and
    /// would get in the way of normal typing.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .option, .control]).isEmpty else { return nil }
        let code = Int(event.keyCode)
        guard let key = Self.keyNames[code] ?? event.charactersIgnoringModifiers?.uppercased(),
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var modifiers: UInt32 = 0
        var label = ""
        if flags.contains(.control) { modifiers |= UInt32(controlKey); label += "⌃" }
        if flags.contains(.option) { modifiers |= UInt32(optionKey); label += "⌥" }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey); label += "⇧" }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey); label += "⌘" }
        self.init(keyCode: UInt32(code), modifiers: modifiers, label: label + key)
    }
}

/// A button that records the next key combination typed.
struct HotkeyRecorder: View {
    @Binding var hotkey: Hotkey?
    @State private var recording = false
    @State private var rejected = false
    @State private var keyMonitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            if rejected {
                Text("Already in use").font(.caption).foregroundStyle(.red)
            }
            Button(action: recording ? stop : start) {
                Text(recording ? "Type a shortcut" : hotkey?.label ?? "Record Shortcut")
                    .frame(minWidth: 96)
            }
            .help(recording ? "Press Esc to cancel" : "Click, then press the keys to use")
            if hotkey != nil, !recording {
                Button {
                    hotkey = nil
                    rejected = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove the shortcut")
                .accessibilityLabel("Remove the shortcut")
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        recording = true
        rejected = false
        // The current shortcut would fire instead of being recorded again.
        HotkeyCenter.shared.register(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                stop()
            } else if let next = Hotkey(event: event) {
                if HotkeyCenter.shared.register(next) {
                    hotkey = next
                } else {
                    rejected = true
                }
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        HotkeyCenter.shared.register(hotkey)
    }
}
