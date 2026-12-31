//
//  ShortcutCell.swift
//  ServicesManager
//

import SwiftUI

/// Shows a service's keyboard shortcut. Double-click to edit it in place.
struct ShortcutCell: View {
    let displayName: String?
    @Binding var isRecording: Bool
    /// Called with a nil key to remove the shortcut.
    let onChange: (_ key: String?, _ modifiers: UInt) -> Void

    var body: some View {
        if isRecording {
            ShortcutField(displayName: displayName ?? "") { result in
                isRecording = false
                switch result {
                case .recorded(let shortcut): onChange(shortcut.keyEquivalent, shortcut.modifiers)
                case .cleared: onChange(nil, 0)
                case .cancelled: break
                }
            }
        } else {
            Text(displayName ?? " ")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                // Simultaneous, so single clicks still select the row.
                .simultaneousGesture(TapGesture(count: 2).onEnded { isRecording = true })
                .help("Double-click to change the shortcut. While editing, press Delete to remove it or Esc to cancel.")
                .accessibilityLabel(displayName ?? String(localized: "No Shortcut"))
                .accessibilityAction(named: "Change Shortcut") { isRecording = true }
        }
    }
}

/// A stock text field that records a shortcut instead of accepting text.
private struct ShortcutField: NSViewRepresentable {
    let displayName: String
    let onFinish: (ShortcutCaptureResult) -> Void

    func makeNSView(context: Context) -> CaptureTextField {
        let field = CaptureTextField(string: displayName)
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.usesSingleLineMode = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.onFinish = onFinish
        return field
    }

    func updateNSView(_ field: CaptureTextField, context: Context) {
        field.onFinish = onFinish
    }
}

private final class CaptureTextField: NSTextField {
    var onFinish: ((ShortcutCaptureResult) -> Void)?

    override class var cellClass: AnyClass? {
        get { CaptureTextFieldCell.self }
        set {}
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        perform(#selector(beginEditing), with: nil, afterDelay: 0)
    }

    @objc private func beginEditing() {
        window?.makeFirstResponder(self)
    }

    fileprivate func finish(_ result: ShortcutCaptureResult) {
        guard let onFinish else { return }
        self.onFinish = nil
        abortEditing()
        // Hand focus back to the table so the arrow keys keep working.
        var ancestor = superview
        while let view = ancestor, !(view is NSTableView) { ancestor = view.superview }
        window?.makeFirstResponder(ancestor)
        onFinish(result)
    }
}

private final class CaptureTextFieldCell: NSTextFieldCell {
    private lazy var captureEditor = {
        let editor = CaptureFieldEditor()
        editor.isFieldEditor = true
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        captureEditor.field = controlView as? CaptureTextField
        return captureEditor
    }
}

private final class CaptureFieldEditor: NSTextView {
    weak var field: CaptureTextField?
    private var isCapturing = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !isCapturing else { return }
        // Capturing runs a nested event loop. A run loop timer allows that, while a
        // main-queue block would stall every other main-actor task until it ends.
        perform(#selector(capture), with: nil, afterDelay: 0)
    }

    @objc private func capture() {
        guard !isCapturing, let field else { return }
        isCapturing = true
        let result = PrivateServicesAPI.captureShortcut()
        isCapturing = false
        field.finish(result)
    }
}
