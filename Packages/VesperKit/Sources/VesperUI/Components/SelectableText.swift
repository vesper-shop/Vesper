import SwiftUI
import VesperMarkdown

#if os(iOS)
import UIKit

/// SwiftUI `Text` on iOS only copies whole; a read-only text view gives range selection.
public struct SelectableText: UIViewRepresentable {
    let document: MarkdownDocument

    public init(_ document: MarkdownDocument) {
        self.document = document
    }

    public func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.tintColor = UIColor(Theme.accent)
        view.textContainer.lineFragmentPadding = 0
        view.textContainerInset = UIEdgeInsets(top: Theme.Space.xs, left: Theme.Space.lg, bottom: Theme.Space.xl, right: Theme.Space.lg)
        view.linkTextAttributes = [.foregroundColor: UIColor(Theme.accent), .underlineStyle: NSUnderlineStyle.single.rawValue]
        view.attributedText = text
        return view
    }

    public func updateUIView(_ view: UITextView, context: Context) {}

    private var text: NSAttributedString {
        let body = UIFont.preferredFont(forTextStyle: .callout)
        let mono = UIFont.monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .regular)
        let muted = UIColor(Theme.mutedForeground)
        let marker: CGFloat = 20
        let result = NSMutableAttributedString()

        for block in document.blocks {
            let line: NSMutableAttributedString
            let indent: CGFloat
            var lead: CGFloat
            switch block {
            case .text(let text):
                let font: UIFont = switch text.style {
                case .paragraph: body
                case .heading(let level) where level <= 1: bold(.preferredFont(forTextStyle: .title2))
                case .heading(let level) where level == 2: bold(.preferredFont(forTextStyle: .title3))
                case .heading: .preferredFont(forTextStyle: .headline)
                }
                line = inline(text.content, font: font, mono: mono)
                indent = CGFloat(text.layout.listDepth) * marker
                lead = indent
                if let symbol = text.marker {
                    let label = switch symbol {
                    case .bullet: "•"
                    case .number(let number): "\(number)."
                    case .task(let done): done ? "☑︎" : "☐"
                    }
                    line.insert(NSAttributedString(string: label + "\t", attributes: [.font: font, .foregroundColor: muted]), at: 0)
                    lead = max(indent - marker, 0)
                }
            case .code(let code):
                line = NSMutableAttributedString(string: code.code, attributes: [.font: mono, .backgroundColor: UIColor(Theme.muted)])
                indent = CGFloat(code.layout.listDepth) * marker
                lead = indent
            case .table(let table):
                line = NSMutableAttributedString()
                for (index, row) in ([table.header] + table.rows).enumerated() {
                    if index > 0 { line.append(NSAttributedString(string: "\n")) }
                    for (column, cell) in row.enumerated() {
                        if column > 0 { line.append(NSAttributedString(string: "\t")) }
                        line.append(inline(cell, font: index == 0 ? bold(body) : body, mono: mono))
                    }
                }
                indent = CGFloat(table.layout.listDepth) * marker
                lead = indent
            case .rule:
                continue
            }

            let quote = CGFloat(block.layout.quoteDepth) * 14
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 5
            paragraph.paragraphSpacing = 10
            paragraph.firstLineHeadIndent = lead + quote
            paragraph.headIndent = indent + quote
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent + quote)]
            paragraph.defaultTabInterval = 120
            let range = NSRange(location: 0, length: line.length)
            line.addAttribute(.paragraphStyle, value: paragraph, range: range)
            if quote > 0 {
                line.addAttribute(.foregroundColor, value: muted, range: range)
            }
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(line)
        }
        return result
    }

    private func inline(_ content: AttributedString, font: UIFont, mono: UIFont) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        for run in content.runs {
            let intent = run.inlinePresentationIntent ?? []
            var traits: UIFontDescriptor.SymbolicTraits = []
            if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
            if intent.contains(.emphasized) { traits.insert(.traitItalic) }
            let base = intent.contains(.code) ? mono : font
            var attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont(descriptor: base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(traits))!, size: 0),
                .foregroundColor: UIColor(Theme.foreground),
            ]
            if intent.contains(.code) { attributes[.backgroundColor] = UIColor(Theme.muted) }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { attributes[.link] = link }
            result.append(NSAttributedString(string: String(content[run.range].characters), attributes: attributes))
        }
        return result
    }

    private func bold(_ font: UIFont) -> UIFont {
        UIFont(descriptor: font.fontDescriptor.withSymbolicTraits(.traitBold)!, size: 0)
    }
}
#else
public struct SelectableText: View {
    let document: MarkdownDocument

    public init(_ document: MarkdownDocument) {
        self.document = document
    }

    public var body: some View {
        ScrollView {
            MarkdownView(document)
                .textSelection(.enabled)
                .padding(Theme.Space.lg)
        }
        .frame(minWidth: 480, minHeight: 360)
    }
}
#endif
