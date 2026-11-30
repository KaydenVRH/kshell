import AppKit
import SwiftUI

/// Markdown, cut into the blocks a reply is drawn from: headings, paragraphs,
/// lists, quotes, code, tables and rules. What's inside a block — bold, code
/// spans, links — is left to `AttributedString`.
///
/// Forgiving rather than strict: it reads what Claude writes, and a reply is
/// read while it's still arriving, so an unclosed fence is code to the end.
enum Markdown {
    enum Block: Equatable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case list([Item])
        case quote(String)
        case code(language: String, text: String)
        case table(header: [String], alignments: [Alignment], rows: [[String]])
        case rule
    }

    struct Item: Equatable {
        /// How deep it's nested, from 0.
        var depth: Int
        /// The number of an ordered item; nil for a bullet.
        var number: Int?
        /// A task's box: nil when it isn't a task.
        var checked: Bool?
        var text: String
    }

    enum Alignment: Equatable { case leading, center, trailing }

    static func parse(_ source: String) -> [Block] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [Block] = []
        var paragraph: [String] = []
        var index = 0

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flush()
                index += 1
                continue
            }

            // ``` or ~~~, to the matching fence or the end
            if let fence = fence(trimmed) {
                flush()
                let language = String(trimmed.dropFirst(fence.count)).trimmingCharacters(in: .whitespaces)
                let indent = line.prefix { $0 == " " }.count
                var code: [String] = []
                index += 1
                while index < lines.count {
                    let inner = lines[index]
                    if inner.trimmingCharacters(in: .whitespaces).hasPrefix(fence),
                       inner.trimmingCharacters(in: .whitespaces).allSatisfy({ $0 == fence.first }) {
                        index += 1
                        break
                    }
                    // a fence indented under a list item: so is its code
                    code.append(String(inner.dropFirst(min(indent, inner.prefix { $0 == " " }.count))))
                    index += 1
                }
                blocks.append(.code(language: language, text: code.joined(separator: "\n")))
                continue
            }

            if let level = heading(trimmed) {
                flush()
                var text = trimmed.dropFirst(level).trimmingCharacters(in: .whitespaces)
                // a closing run of #s, as in `## Title ##`
                if let closing = text.range(of: #"\s#+$"#, options: .regularExpression) {
                    text = String(text[..<closing.lowerBound])
                } else if text.allSatisfy({ $0 == "#" }) {
                    text = ""
                }
                blocks.append(.heading(level: level, text: text))
                index += 1
                continue
            }

            if isRule(trimmed) {
                flush()
                blocks.append(.rule)
                index += 1
                continue
            }

            // a table: a row of pipes, then the line of dashes under it
            if trimmed.contains("|"), index + 1 < lines.count,
               let alignments = delimiter(lines[index + 1]) {
                flush()
                let header = cells(trimmed)
                var rows: [[String]] = []
                index += 2
                while index < lines.count {
                    let row = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !row.isEmpty, row.contains("|") else { break }
                    var cells = cells(row)
                    cells += Array(repeating: "", count: max(0, header.count - cells.count))
                    rows.append(Array(cells.prefix(header.count)))
                    index += 1
                }
                let fitted = alignments + Array(repeating: .leading, count: max(0, header.count - alignments.count))
                blocks.append(.table(header: header, alignments: Array(fitted.prefix(header.count)), rows: rows))
                continue
            }

            if trimmed.hasPrefix(">") {
                flush()
                var quoted: [String] = []
                while index < lines.count {
                    let inner = lines[index].trimmingCharacters(in: .whitespaces)
                    guard inner.hasPrefix(">") else { break }
                    var rest = inner.dropFirst()
                    if rest.first == " " { rest = rest.dropFirst() }
                    quoted.append(String(rest))
                    index += 1
                }
                blocks.append(.quote(quoted.joined(separator: "\n")))
                continue
            }

            if item(line) != nil {
                flush()
                var items: [Item] = []
                // the indents seen so far, outermost first, to tell depth by
                var indents: [Int] = []
                while index < lines.count {
                    let inner = lines[index]
                    if let (indent, parsed) = item(inner) {
                        while let last = indents.last, indent < last { indents.removeLast() }
                        if indents.last.map({ indent > $0 }) ?? true { indents.append(indent) }
                        var parsed = parsed
                        parsed.depth = indents.count - 1
                        items.append(parsed)
                        index += 1
                    } else if !inner.trimmingCharacters(in: .whitespaces).isEmpty, !items.isEmpty,
                              inner.first == " " || inner.first == "\t",
                              fence(inner.trimmingCharacters(in: .whitespaces)) == nil {
                        // a wrapped line of the item above
                        items[items.count - 1].text += "\n" + inner.trimmingCharacters(in: .whitespaces)
                        index += 1
                    } else if inner.trimmingCharacters(in: .whitespaces).isEmpty,
                              index + 1 < lines.count, item(lines[index + 1]) != nil {
                        // a loose list: a blank line between items doesn't end it
                        index += 1
                    } else {
                        break
                    }
                }
                blocks.append(.list(items))
                continue
            }

            paragraph.append(trimmed)
            index += 1
        }
        flush()
        return blocks
    }

    // MARK: recognising lines

    private static func fence(_ trimmed: String) -> String? {
        for mark in ["```", "~~~"] where trimmed.hasPrefix(mark) {
            return String(trimmed.prefix { $0 == mark.first })
        }
        return nil
    }

    private static func heading(_ trimmed: String) -> Int? {
        let hashes = trimmed.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        return rest.isEmpty || rest.first == " " ? hashes : nil
    }

    private static func isRule(_ trimmed: String) -> Bool {
        let marks = trimmed.filter { $0 != " " }
        guard marks.count >= 3, let first = marks.first, "-*_".contains(first) else { return false }
        return marks.allSatisfy { $0 == first }
    }

    /// A list item: its indent, and what it says.
    private static func item(_ line: String) -> (Int, Item)? {
        let expanded = line.replacingOccurrences(of: "\t", with: "    ")
        let indent = expanded.prefix { $0 == " " }.count
        let rest = expanded.dropFirst(indent)
        var number: Int?
        var body: Substring
        if let mark = rest.first, "-*+".contains(mark), rest.dropFirst().first == " " {
            body = rest.dropFirst(2)
        } else {
            let digits = rest.prefix { $0.isNumber }
            let after = rest.dropFirst(digits.count)
            guard !digits.isEmpty, digits.count <= 9, let dot = after.first, dot == "." || dot == ")",
                  after.dropFirst().first == " " else { return nil }
            number = Int(digits)
            body = after.dropFirst(2)
        }
        var checked: Bool?
        if body.hasPrefix("[ ] ") || body == "[ ]" {
            checked = false
            body = body.dropFirst(3)
        } else if body.hasPrefix("[x] ") || body.hasPrefix("[X] ") || body == "[x]" || body == "[X]" {
            checked = true
            body = body.dropFirst(3)
        }
        return (indent, Item(depth: 0, number: number, checked: checked,
                             text: body.trimmingCharacters(in: .whitespaces)))
    }

    /// The cells of a table row, without the outer pipes.
    private static func cells(_ row: String) -> [String] {
        var row = Substring(row.trimmingCharacters(in: .whitespaces))
        if row.hasPrefix("|") { row = row.dropFirst() }
        if row.hasSuffix("|") && !row.hasSuffix("\\|") { row = row.dropLast() }
        // a pipe written `\|` is part of the cell
        var cells: [String] = []
        var cell = ""
        var escaped = false
        for character in row {
            if escaped { cell.append(character); escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if character == "|" { cells.append(cell); cell = ""; continue }
            cell.append(character)
        }
        cells.append(cell)
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The line under a table's header: `|---|:--:|`. Its alignments, if it is one.
    private static func delimiter(_ line: String) -> [Alignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-"), trimmed.allSatisfy({ "|:- ".contains($0) }) else { return nil }
        let parts = cells(trimmed)
        guard parts.allSatisfy({ $0.contains("-") }) else { return nil }
        return parts.map { part in
            switch (part.hasPrefix(":"), part.hasSuffix(":")) {
            case (true, true): return .center
            case (false, true): return .trailing
            default: return .leading
            }
        }
    }

    // MARK: inline

    /// A block's text with its inline markdown, and code spans set in a
    /// monospaced face on a faint ground.
    static func inline(_ text: String, size: CGFloat, code: Color, codeGround: Color) -> AttributedString {
        // a single line break inside a paragraph is a space, as markdown has it
        // — but two spaces or a backslash before it keep it
        let joined = text.replacingOccurrences(of: "  \n", with: "\u{2028}")
            .replacingOccurrences(of: "\\\n", with: "\u{2028}")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
        var string = (try? AttributedString(markdown: joined,
                                            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(joined)
        for run in string.runs where run.inlinePresentationIntent?.contains(.code) == true {
            string[run.range].font = .system(size: size * 0.9, design: .monospaced)
            string[run.range].foregroundColor = code
            string[run.range].backgroundColor = codeGround
        }
        return string
    }
}

// MARK: - drawing it

/// A reply, drawn block by block.
struct MarkdownView: View {
    let text: String
    let palette: KitPalette
    let font: String
    var size: CGFloat = 13

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Markdown.parse(text).enumerated()), id: \.offset) { _, block in
                view(block)
            }
        }
        .tint(palette.accent)
        .textSelection(.enabled)
    }

    private func inline(_ text: String, size: CGFloat? = nil) -> AttributedString {
        Markdown.inline(text, size: size ?? self.size, code: palette.highlight,
                        codeGround: palette.foreground.opacity(0.08))
    }

    @ViewBuilder
    private func view(_ block: Markdown.Block) -> some View {
        switch block {
        case let .heading(level, text):
            VStack(alignment: .leading, spacing: 4) {
                Text(inline(text, size: headingSize(level)))
                    .font(.custom(font, size: headingSize(level)).weight(level <= 2 ? .bold : .semibold))
                    .foregroundColor(level == 1 ? palette.accent : level == 2 ? palette.highlight : palette.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                if level <= 2 {
                    LinearGradient(colors: [palette.accent.opacity(0.5), palette.accent.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1)
                }
            }
            .padding(.top, level <= 2 ? 6 : 2)
        case let .paragraph(text):
            prose(text)
        case let .list(items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        marker(item)
                            .frame(minWidth: item.number == nil ? 10 : 18, alignment: .trailing)
                        prose(item.text)
                            .opacity(item.checked == true ? 0.6 : 1)
                    }
                    .padding(.leading, CGFloat(item.depth) * 18)
                }
            }
        case let .quote(text):
            HStack(alignment: .top, spacing: 10) {
                Capsule().fill(palette.accent.opacity(0.6)).frame(width: 3)
                MarkdownView(text: text, palette: palette, font: font, size: size)
                    .foregroundColor(palette.dim)
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .code(language, text):
            CodeBlock(language: language, text: text, palette: palette, font: font)
        case let .table(header, alignments, rows):
            table(header: header, alignments: alignments, rows: rows)
        case .rule:
            LinearGradient(colors: [palette.accent.opacity(0), palette.accent.opacity(0.45), palette.accent.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private func prose(_ text: String) -> some View {
        Text(inline(text))
            .font(.custom(font, size: size))
            .foregroundColor(palette.foreground)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return size + 6
        case 2: return size + 4
        case 3: return size + 2
        default: return size + 0.5
        }
    }

    @ViewBuilder
    private func marker(_ item: Markdown.Item) -> some View {
        if let checked = item.checked {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(.system(size: size - 1))
                .foregroundColor(checked ? palette.accent : palette.dim)
        } else if let number = item.number {
            Text("\(number).")
                .font(.system(size: size - 1, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.accent)
        } else {
            Text(["•", "◦", "▪"][item.depth % 3])
                .font(.system(size: size, weight: .bold))
                .foregroundColor(palette.accent)
        }
    }

    private func table(header: [String], alignments: [Markdown.Alignment], rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { column, cell in
                        tableCell(cell, alignment: alignments[column], header: true)
                    }
                }
                .background(palette.accent.opacity(0.14))
                ForEach(Array(rows.enumerated()), id: \.offset) { number, row in
                    Divider().overlay(palette.foreground.opacity(0.08))
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                            tableCell(cell, alignment: alignments[column], header: false)
                        }
                    }
                    .background(palette.foreground.opacity(number % 2 == 1 ? 0.03 : 0))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(palette.accent.opacity(0.3), lineWidth: 1))
            .padding(1)
        }
    }

    private func tableCell(_ text: String, alignment: Markdown.Alignment, header: Bool) -> some View {
        let frame: SwiftUI.Alignment = alignment == .center ? .center : alignment == .trailing ? .trailing : .leading
        return Text(inline(text, size: size - 1))
            .font(.custom(font, size: size - 1).weight(header ? .semibold : .regular))
            .foregroundColor(header ? palette.foreground : palette.foreground.opacity(0.9))
            .multilineTextAlignment(alignment == .center ? .center : alignment == .trailing ? .trailing : .leading)
            .frame(maxWidth: 320, alignment: frame)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .gridColumnAlignment(alignment == .center ? .center : alignment == .trailing ? .trailing : .leading)
    }
}

/// Fenced code: its language and a copy button over it, long lines scrolling
/// sideways rather than wrapping.
private struct CodeBlock: View {
    let language: String
    let text: String
    let palette: KitPalette
    let font: String

    @State private var copied = false
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.highlight.opacity(0.85))
                Spacer()
                Button(action: copy) {
                    Label(copied ? "copied" : "copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(copied ? palette.accent : palette.dim)
                }
                .buttonStyle(.plain)
                .opacity(hovered || copied ? 1 : 0.55)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.accent.opacity(0.08))
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(palette.foreground.opacity(0.92))
                    .lineSpacing(1.5)
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.3)))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(palette.accent.opacity(hovered ? 0.35 : 0.15), lineWidth: 1))
        .onHover { hovered = $0 }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }
}
