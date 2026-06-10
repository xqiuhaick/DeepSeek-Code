import SwiftUI
import AppKit

// MARK: - Streaming plain text (AppKit)
// SwiftUI `Text` re-layouts the whole string on every streamed chunk. This view
// appends only the new suffix into an NSTextView so long replies stay smooth.

struct StreamingPlainTextView: View {
    let text: String
    var fontSize: CGFloat = 15
    var lineSpacing: CGFloat = 6
    var monospaced: Bool = false

    @State private var measuredHeight: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            StreamingPlainTextRepresentable(
                text: text,
                width: max(1, geo.size.width),
                fontSize: fontSize,
                lineSpacing: lineSpacing,
                monospaced: monospaced,
                onHeightChange: { measuredHeight = max(22, $0) }
            )
            .frame(width: geo.size.width, height: measuredHeight, alignment: .topLeading)
        }
        .frame(height: measuredHeight)
    }
}

private struct StreamingPlainTextRepresentable: NSViewRepresentable {
    let text: String
    let width: CGFloat
    var fontSize: CGFloat
    var lineSpacing: CGFloat
    var monospaced: Bool
    var onHeightChange: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> IntrinsicHeightTextView {
        let view = IntrinsicHeightTextView()
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.isRichText = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.minSize = NSSize(width: 0, height: 0)
        view.onHeightChange = onHeightChange
        view.typingAttributes = typingAttributes()
        return view
    }

    func updateNSView(_ view: IntrinsicHeightTextView, context: Context) {
        view.typingAttributes = typingAttributes()
        view.preferredWidth = width
        view.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)

        let rendered = context.coordinator.renderedText
        guard text != rendered else {
            view.refreshHeight()
            return
        }

        if !rendered.isEmpty, text.hasPrefix(rendered) {
            let delta = String(text.dropFirst(rendered.count))
            if !delta.isEmpty {
                view.append(delta, attributes: typingAttributes())
            }
        } else {
            view.replaceAll(text, attributes: typingAttributes())
        }
        context.coordinator.renderedText = text
        view.refreshHeight()
    }

    private func typingAttributes() -> [NSAttributedString.Key: Any] {
        let font: NSFont = monospaced
            ? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            : NSFont.systemFont(ofSize: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        return [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
    }

    final class Coordinator {
        var renderedText = ""
    }
}

private final class IntrinsicHeightTextView: NSTextView {
    var preferredWidth: CGFloat = 0
    var onHeightChange: ((CGFloat) -> Void)?

    func replaceAll(_ string: String, attributes: [NSAttributedString.Key: Any]) {
        textStorage?.setAttributedString(NSAttributedString(string: string, attributes: attributes))
    }

    func append(_ string: String, attributes: [NSAttributedString.Key: Any]) {
        guard !string.isEmpty else { return }
        textStorage?.append(NSAttributedString(string: string, attributes: attributes))
    }

    func refreshHeight() {
        guard let container = textContainer, let manager = layoutManager else { return }
        if preferredWidth > 0 {
            container.containerSize = NSSize(width: preferredWidth, height: .greatestFiniteMagnitude)
        }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        onHeightChange?(max(22, ceil(used.height + textContainerInset.height * 2)))
    }
}
