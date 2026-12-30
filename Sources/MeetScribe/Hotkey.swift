import AppKit
import Carbon.HIToolbox
import SwiftUI

struct KeyCombo: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32   // Carbon flags
    let label: String
}

enum ShortcutAction: UInt32, CaseIterable, Identifiable {
    case screenshot = 1, record = 2

    var id: UInt32 { rawValue }
    var title: String { self == .screenshot ? "Screenshot / photo" : "Start / stop recording" }
    var key: String { "shortcut.\(rawValue)" }

    var standard: KeyCombo {
        let mods = UInt32(controlKey | optionKey)
        return self == .screenshot
            ? KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: mods, label: "⌃⌥S")
            : KeyCombo(keyCode: UInt32(kVK_ANSI_R), modifiers: mods, label: "⌃⌥R")
    }
}

/// System-wide shortcuts that work while the meeting has focus.
/// Carbon hot keys need no Accessibility permission.
@MainActor
final class Shortcuts: ObservableObject {
    static let shared = Shortcuts()

    @Published private(set) var combos: [ShortcutAction: KeyCombo] = [:]
    @Published private(set) var capturing: ShortcutAction?
    @Published var error = ""

    var onPress: ((ShortcutAction) -> Void)?
    private var refs: [ShortcutAction: EventHotKeyRef] = [:]
    private var monitor: Any?

    private init() {
        for action in ShortcutAction.allCases {
            let saved = UserDefaults.standard.data(forKey: action.key)
                .flatMap { try? JSONDecoder().decode(KeyCombo.self, from: $0) }
            combos[action] = saved ?? action.standard
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let pressed = id.id
            Task { @MainActor in
                if let action = ShortcutAction(rawValue: pressed) { Shortcuts.shared.onPress?(action) }
            }
            return noErr
        }, 1, &spec, nil, nil)
        registerAll()
    }

    func label(_ action: ShortcutAction) -> String { (combos[action] ?? action.standard).label }

    private func registerAll() {
        unregisterAll()
        for action in ShortcutAction.allCases where !register(action) {
            error = "\(label(action)) is taken by another app. Pick a different shortcut."
        }
    }

    private func unregisterAll() {
        refs.values.forEach { UnregisterEventHotKey($0) }
        refs = [:]
    }

    private func register(_ action: ShortcutAction) -> Bool {
        let combo = combos[action] ?? action.standard
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4D53_4352), id: action.rawValue)
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[action] = ref
        return true
    }

    /// Waits for the next key press and makes it the shortcut. Esc cancels.
    func capture(_ action: ShortcutAction) {
        cancelCapture()
        error = ""
        capturing = action
        unregisterAll()   // so the current shortcuts can be typed again
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { Shortcuts.shared.received(event) }
            return nil
        }
    }

    func cancelCapture() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        capturing = nil
        registerAll()
    }

    private func received(_ event: NSEvent) {
        guard let action = capturing else { return }
        if Int(event.keyCode) == kVK_Escape { cancelCapture(); return }

        let flags = event.modifierFlags
        var mods = 0
        var symbols = ""
        if flags.contains(.control) { mods |= controlKey; symbols += "⌃" }
        if flags.contains(.option) { mods |= optionKey; symbols += "⌥" }
        if flags.contains(.shift) { mods |= shiftKey; symbols += "⇧" }
        if flags.contains(.command) { mods |= cmdKey; symbols += "⌘" }

        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]
        let function = functionKeys.firstIndex(of: Int(event.keyCode))
        // A plain letter would be swallowed everywhere on the Mac.
        guard function != nil || mods & (controlKey | optionKey | cmdKey) != 0 else {
            error = "Include ⌃, ⌥ or ⌘, or use a function key."
            return
        }

        let named = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                     kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        let name = function.map { "F\($0 + 1)" } ?? named[Int(event.keyCode)]
            ?? (event.charactersIgnoringModifiers ?? "?").uppercased()
        let combo = KeyCombo(keyCode: UInt32(event.keyCode), modifiers: UInt32(mods), label: symbols + name)

        if ShortcutAction.allCases.contains(where: {
            $0 != action && combos[$0]?.keyCode == combo.keyCode && combos[$0]?.modifiers == combo.modifiers
        }) {
            error = "\(combo.label) is already used by the other shortcut."
            return
        }
        set(action, combo)
    }

    private func set(_ action: ShortcutAction, _ combo: KeyCombo) {
        let previous = combos[action]
        combos[action] = combo
        cancelCapture()   // registers everything again
        if refs[action] == nil {
            combos[action] = previous
            registerAll()
            error = "\(combo.label) is taken by another app."
        } else {
            UserDefaults.standard.set(try? JSONEncoder().encode(combo), forKey: action.key)
        }
    }

    func restoreDefaults() {
        cancelCapture()
        error = ""
        for action in ShortcutAction.allCases {
            UserDefaults.standard.removeObject(forKey: action.key)
            combos[action] = action.standard
        }
        registerAll()
    }
}

struct ShortcutSettings: View {
    @ObservedObject var shortcuts = Shortcuts.shared

    var body: some View {
        Form {
            ForEach(ShortcutAction.allCases) { action in
                LabeledContent(action.title) {
                    Button(shortcuts.capturing == action ? "Press keys… (Esc cancels)" : shortcuts.label(action)) {
                        shortcuts.capture(action)
                    }
                    .frame(minWidth: 180, alignment: .trailing)
                }
            }
            if !shortcuts.error.isEmpty {
                Text(shortcuts.error).font(.callout).foregroundStyle(.orange)
            }
            Button("Restore defaults") { shortcuts.restoreDefaults() }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .tint(Theme.accent)
        .frame(width: 440, height: 240)
        .onDisappear { shortcuts.cancelCapture() }
    }
}
