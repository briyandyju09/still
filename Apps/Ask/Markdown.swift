import SwiftUI
import UIKit

// A small block-level Markdown parser for chat replies. Inline syntax (bold, italic,
// code spans, links) is handed to AttributedString(markdown:).

struct MDListItem {
    var indent: Int
    var marker: String
    var text: String
}

enum MDBlock {
    case paragraph(String)
    case heading(Int, String)
    case list([MDListItem])
    case quote(String)
    case code(lang: String, text: String)
    case table([[String]])
    case rule
}

enum MarkdownParser {
    static func parse(_ source: String) -> [MDBlock] {
        var blocks: [MDBlock] = []
        var para: [String] = []
        var list: [MDListItem] = []
        var quote: [String] = []
        var table: [String] = []
        var inCode = false
        var codeLang = ""
        var code: [String] = []

        func flushPara() {
            if !para.isEmpty { blocks.append(.paragraph(para.joined(separator: "\n"))); para = [] }
        }
        func flushList() {
            if !list.isEmpty { blocks.append(.list(list)); list = [] }
        }
        func flushQuote() {
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
        }
        func flushTable() {
            if !table.isEmpty { blocks.append(.table(tableRows(table))); table = [] }
        }
        func flushAll() { flushPara(); flushList(); flushQuote(); flushTable() }

        for raw in source.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            if inCode {
                if trimmed.hasPrefix("```") {
                    blocks.append(.code(lang: codeLang, text: code.joined(separator: "\n")))
                    code = []
                    inCode = false
                } else {
                    code.append(raw)
                }
                continue
            }
            if trimmed.hasPrefix("```") {
                flushAll()
                inCode = true
                codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if trimmed.isEmpty { flushAll(); continue }
            if let h = heading(trimmed) {
                flushAll()
                blocks.append(.heading(h.0, h.1))
                continue
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushAll()
                blocks.append(.rule)
                continue
            }
            if trimmed.hasPrefix(">") {
                flushPara(); flushList(); flushTable()
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if trimmed.hasPrefix("|") {
                flushPara(); flushList(); flushQuote()
                table.append(trimmed)
                continue
            }
            if let item = listItem(raw) {
                flushPara(); flushQuote(); flushTable()
                list.append(item)
                continue
            }
            if !list.isEmpty && raw.hasPrefix("  ") {
                list[list.count - 1].text += " " + trimmed
                continue
            }
            flushList(); flushQuote(); flushTable()
            para.append(trimmed)
        }
        if inCode { blocks.append(.code(lang: codeLang, text: code.joined(separator: "\n"))) }
        flushAll()
        return blocks
    }

    private static func heading(_ line: String) -> (Int, String)? {
        var level = 0
        for ch in line { if ch == "#" { level += 1 } else { break } }
        guard (1...6).contains(level) else { return nil }
        let rest = line.dropFirst(level)
        guard rest.first == " " else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ raw: String) -> MDListItem? {
        let spaces = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let body = raw.drop(while: { $0 == " " || $0 == "\t" })
        let indent = min(spaces / 2, 3)
        for bullet in ["- ", "* ", "+ ", "• "] where body.hasPrefix(bullet) {
            return MDListItem(indent: indent, marker: "•", text: String(body.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        let digits = body.prefix(while: { $0.isNumber })
        if !digits.isEmpty, digits.count <= 3 {
            let after = body.dropFirst(digits.count)
            if after.hasPrefix(". ") || after.hasPrefix(") ") {
                return MDListItem(indent: indent, marker: String(digits) + ".", text: String(after.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    private static func tableRows(_ lines: [String]) -> [[String]] {
        lines.compactMap { line -> [String]? in
            let isSeparator = line.allSatisfy { "|-: ".contains($0) }
            if isSeparator { return nil }
            var cells = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if cells.first == "" { cells.removeFirst() }
            if cells.last == "" { cells.removeLast() }
            return cells
        }
    }
}

enum Inline {
    static func attributed(_ s: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: s, options: options)) ?? AttributedString(s)
    }
}

// MARK: - Rendering

struct MarkdownView: View {
    let text: String

    var body: some View {
        let blocks = MarkdownParser.parse(text)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MDBlock) -> some View {
        switch block {
        case .paragraph(let s):
            Text(Inline.attributed(s))
                .font(Typo.regular(16))
                .foregroundColor(Ink.primary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let s):
            Text(Inline.attributed(s))
                .font(level == 1 ? Typo.display(22) : level == 2 ? Typo.bold(19) : Typo.bold(17))
                .foregroundColor(Ink.primary)
                .padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)
        case .list(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.marker)
                            .font(Typo.semibold(16))
                            .foregroundColor(Ink.secondary)
                            .frame(minWidth: 14, alignment: .leading)
                        Text(Inline.attributed(item.text))
                            .font(Typo.regular(16))
                            .foregroundColor(Ink.primary)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.indent) * 18)
                }
            }
        case .quote(let s):
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Ink.tertiary)
                    .frame(width: 3)
                Text(Inline.attributed(s))
                    .font(Typo.serif(16))
                    .foregroundColor(Ink.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let lang, let code):
            CodeBlock(lang: lang, code: code)
        case .table(let rows):
            TableBlock(rows: rows)
        case .rule:
            Rectangle().fill(Ink.hairline).frame(height: 1).padding(.vertical, 4)
        }
    }
}

struct CodeBlock: View {
    let lang: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(lang.isEmpty ? "code" : lang)
                    .font(Typo.semibold(12))
                    .foregroundColor(Ink.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    Haptics.tap()
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(Typo.semibold(12))
                        .foregroundColor(Ink.primary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Rectangle().fill(Ink.hairline).frame(height: 1)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(Typo.mono(13))
                    .foregroundColor(Ink.primary)
                    .lineSpacing(2)
                    .padding(12)
            }
        }
        .background(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).fill(Ink.card))
        .overlay(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).stroke(Ink.hairline, lineWidth: 1))
    }
}

struct TableBlock: View {
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(Inline.attributed(cell))
                                .font(r == 0 ? Typo.semibold(14) : Typo.regular(14))
                                .foregroundColor(Ink.primary)
                                .frame(width: 140, alignment: .leading)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 10)
                        }
                    }
                    if r == 0 { Rectangle().fill(Ink.hairline).frame(height: 1) }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).fill(Ink.card))
    }
}
