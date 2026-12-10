import AppKit
import OmniBarCore
import SwiftUI

struct KeyRecorderView: NSViewRepresentable {
    @Binding var keyCode: Int?
    @Binding var modifierFlags: Int?
    @Binding var keyDisplay: String?
    var onChange: () -> Void = {}

    func makeNSView(context: Context) -> KeyRecorderButton {
        let button = KeyRecorderButton()
        button.onRecorded = { code, flags, display in
            keyCode = code
            modifierFlags = flags
            keyDisplay = display
            onChange()
        }
        return button
    }

    func updateNSView(_ nsView: KeyRecorderButton, context: Context) {
        nsView.updateDisplay(keyCode: keyCode, modifierFlags: modifierFlags, keyDisplay: keyDisplay)
    }
}

final class KeyRecorderButton: NSButton {
    private var isRecording = false
    private var localMonitor: Any?
    var onRecorded: ((Int?, Int?, String?) -> Void)?

    private var currentKeyCode: Int?
    private var currentModifierFlags: Int?
    private var currentKeyDisplay: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        target = self
        action = #selector(toggleRecording)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopRecording()
    }

    func updateDisplay(keyCode: Int?, modifierFlags: Int?, keyDisplay: String?) {
        currentKeyCode = keyCode
        currentModifierFlags = modifierFlags
        currentKeyDisplay = keyDisplay
        if !isRecording {
            let formatted = KeyCodeMap.formatShortcut(keyCode: keyCode, modifierFlags: modifierFlags, keyDisplay: keyDisplay)
            title = formatted.isEmpty ? "Record..." : formatted
        }
    }

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        title = "Press shortcut..."
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Escape cancels
                self.stopRecording()
                return nil
            }
            if event.keyCode == 51 && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                // Delete clears shortcut
                self.stopRecording()
                self.onRecorded?(nil, nil, nil)
                return nil
            }
            let rawMods = Int(event.modifierFlags.rawValue) & KeyCodeMap.nsRelevantMask
            guard rawMods != 0 else {
                NSSound.beep()
                return nil
            }
            let code = Int(event.keyCode)
            let display = event.charactersIgnoringModifiers
            self.stopRecording()
            self.onRecorded?(code, rawMods, display)
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        updateDisplay(keyCode: currentKeyCode, modifierFlags: currentModifierFlags, keyDisplay: currentKeyDisplay)
    }
}
