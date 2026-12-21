import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Un raccourci clavier : une touche et ses modificateurs (⌃ ⌥ ⇧ ⌘), gardé dans les réglages sous la forme « touche:modificateurs ».
struct KeyCombo: Equatable {
    var code: Int
    var mods: Int       // les modificateurs Carbon (cmdKey, shiftKey, optionKey, controlKey)

    init(code: Int, mods: Int) { self.code = code; self.mods = mods }

    init?(_ text: String) {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        self.init(code: parts[0], mods: parts[1])
    }

    var text: String { "\(code):\(mods)" }

    init(event: NSEvent) {
        var m = 0
        let f = event.modifierFlags
        if f.contains(.command) { m |= cmdKey }
        if f.contains(.shift) { m |= shiftKey }
        if f.contains(.option) { m |= optionKey }
        if f.contains(.control) { m |= controlKey }
        self.init(code: Int(event.keyCode), mods: m)
    }

    /// « ⌃⌥ Espace », comme dans les réglages de macOS.
    var label: String {
        var s = ""
        if mods & controlKey != 0 { s += "⌃" }
        if mods & optionKey != 0 { s += "⌥" }
        if mods & shiftKey != 0 { s += "⇧" }
        if mods & cmdKey != 0 { s += "⌘" }
        return s + Self.name(code)
    }

    private static func name(_ code: Int) -> String {
        let special: [Int: String] = [kVK_Space: "Espace", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫",
                                      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                                      kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                                      kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        if let name = special[code] { return name }
        // La lettre que la touche donne sur le clavier de la personne.
        if let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
           let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
            var dead: UInt32 = 0, length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = data.withUnsafeBytes { buffer -> OSStatus in
                guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
                return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                      OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
            }
            if status == noErr, length > 0 { return String(utf16CodeUnits: chars, count: length).uppercased() }
        }
        return "#\(code)"
    }
}

/// Le raccourci qui marche partout sur le Mac (même quand une autre app est devant) : il ouvre l'îlot sur la recherche.
/// Carbon `RegisterEventHotKey` : aucun droit à demander (ni Accessibilité, ni Surveillance de l'entrée).
final class GlobalShortcut {
    static let shared = GlobalShortcut()
    var action: () -> Void = {}
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func set(_ combo: KeyCombo?) {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        guard let combo, combo.mods != 0 || combo.code >= kVK_F1 else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { OneAtATime.log("raccourci appuyé"); GlobalShortcut.shared.action() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let status = RegisterEventHotKey(UInt32(combo.code), UInt32(combo.mods), EventHotKeyID(signature: OSType(0x4D49_5252), id: 1),
                            GetApplicationEventTarget(), 0, &ref)
        OneAtATime.log("raccourci \(combo.label) : \(status == noErr ? "posé" : "refusé (\(status))")")
    }
}

/// L'écoute d'un raccourci tapé : le premier appui valable est rendu à `done`.
final class ShortcutRecorder: ObservableObject {
    @Published var recording = false
    private var monitor: Any?

    func start(_ done: @escaping (String) -> Void) {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == UInt16(kVK_Escape) { stop(); return nil }
            if event.keyCode == UInt16(kVK_Delete) { done(""); stop(); return nil }
            let combo = KeyCombo(event: event)
            // Il faut au moins ⌃, ⌥ ou ⌘ (ou une touche F) : sinon on ne pourrait plus écrire.
            guard combo.mods & (cmdKey | controlKey | optionKey) != 0 || combo.code >= kVK_F1 else { return nil }
            done(combo.text)
            stop()
            return nil
        }
    }

    func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// La ligne des réglages : on clique, on tape le raccourci, c'est enregistré. ⌫ le retire, ⎋ annule.
struct ShortcutRow: View {
    let title: String
    @Binding var value: String
    var first = false
    @StateObject private var recorder = ShortcutRecorder()

    var body: some View {
        if !first { Separator() }
        HStack {
            Text(tr(title))
            Spacer()
            Button {
                if recorder.recording { recorder.stop() } else { recorder.start { value = $0 } }
            } label: {
                Text(recorder.recording ? tr("Tape le raccourci…") : (KeyCombo(value)?.label ?? tr("Aucun")))
                    .frame(minWidth: 110)
            }
            if KeyCombo(value) != nil, !recorder.recording {
                Button { value = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 50)
        .padding(.horizontal, 16)
        .onDisappear { recorder.stop() }
    }
}
