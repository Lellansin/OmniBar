import AppKit
import OmniBarCore
import SwiftUI

struct KeyRecorderView: View {
    @Binding var keyCode: Int?
    @Binding var modifierFlags: Int?
    @Binding var keyDisplay: String?
    var onChange: () -> Void = {}

    @State private var isRecording = false

    private var isBound: Bool {
        keyCode != nil && modifierFlags != nil
    }

    var body: some View {
        HStack(spacing: 4) {
            if isBound || isRecording {
                Button {
                    isRecording = false
                    keyCode = nil
                    modifierFlags = nil
                    keyDisplay = nil
                    onChange()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isRecording ? "Clear shortcut and stop recording" : "Clear shortcut")
            } else {
                Color.clear
                    .frame(width: 18, height: 18)
            }

            KeyRecorderRepresentable(
                keyCode: $keyCode,
                modifierFlags: $modifierFlags,
                keyDisplay: $keyDisplay,
                isRecording: $isRecording,
                onChange: onChange
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct KeyRecorderRepresentable: NSViewRepresentable {
    @Binding var keyCode: Int?
    @Binding var modifierFlags: Int?
    @Binding var keyDisplay: String?
    @Binding var isRecording: Bool
    var onChange: () -> Void

    func makeNSView(context: Context) -> KeyRecorderButton {
        let button = KeyRecorderButton()
        configureCallbacks(for: button)
        return button
    }

    func updateNSView(_ nsView: KeyRecorderButton, context: Context) {
        configureCallbacks(for: nsView)
        nsView.syncRecordingState(isRecording)
        nsView.updateDisplay(keyCode: keyCode, modifierFlags: modifierFlags, keyDisplay: keyDisplay)
    }

    private func configureCallbacks(for button: KeyRecorderButton) {
        button.onRecorded = { code, flags, display in
            keyCode = code
            modifierFlags = flags
            keyDisplay = display
            onChange()
        }
        button.onRecordingChanged = { recording in
            if isRecording != recording {
                isRecording = recording
            }
        }
    }
}

final class KeyRecorderButton: NSButton {
    private var isRecording = false
    private var localMonitor: Any?
    var onRecorded: ((Int?, Int?, String?) -> Void)?
    var onRecordingChanged: ((Bool) -> Void)?

    private var currentKeyCode: Int?
    private var currentModifierFlags: Int?
    private var currentKeyDisplay: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        lineBreakMode = .byTruncatingTail
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        target = self
        action = #selector(toggleRecording)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopRecording(notify: false)
    }

    func syncRecordingState(_ desired: Bool) {
        if !desired && isRecording {
            stopRecording(notify: false)
        }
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
        title = "Press keys…"
        onRecordingChanged?(true)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Escape cancels
                self.stopRecording()
                return nil
            }
            if (event.keyCode == 51 || event.keyCode == 117)
                && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                // Backspace or Forward Delete clears shortcut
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

    private func stopRecording(notify: Bool = true) {
        let wasRecording = isRecording
        isRecording = false
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        updateDisplay(keyCode: currentKeyCode, modifierFlags: currentModifierFlags, keyDisplay: currentKeyDisplay)
        if notify && wasRecording {
            onRecordingChanged?(false)
        }
    }
}
