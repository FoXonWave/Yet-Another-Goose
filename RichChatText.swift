import AppKit
import SwiftUI
import Combine

// Entirely local Markdown/code rendering. No web view, remote images or executable
// HTML. Parsing preserves source bytes (including CRLF and final newline) for copy.
enum GooseRichTextParser {
    struct Block: Equatable {
        enum Kind: Equatable { case prose, code(language: String, fenced: Bool, closed: Bool) }
        let kind: Kind
        let text: String
    }
    private struct Line {
        let body: String
        let source: String
    }
    private struct Fence {
        let marker: Character
        let count: Int
        let label: String
    }

    private static func lines(_ source: String) -> [Line] {
        // NSString line range honors CRLF and retains actual line terminators.
        let ns = source as NSString
        guard ns.length > 0 else { return [] }
        var result: [Line] = [], offset = 0
        while offset < ns.length {
            var start = 0, end = 0, contentEnd = 0
            ns.getLineStart(&start, end: &end, contentsEnd: &contentEnd, for: NSRange(location: offset, length: 0))
            guard end > offset else { break }
            result.append(Line(body: ns.substring(with: NSRange(location: offset, length: contentEnd - offset)),
                               source: ns.substring(with: NSRange(location: offset, length: end - offset))))
            offset = end
        }
        return result
    }

    private static func fence(_ line: String) -> Fence? {
        let indent = line.prefix { $0 == " " }.count
        guard indent <= 3 else { return nil }
        let trimmed = line.dropFirst(indent)
        guard let marker = trimmed.first, marker == "`" || marker == "~" else { return nil }
        let count = trimmed.prefix { $0 == marker }.count
        guard count >= 3 else { return nil }
        let rest = String(trimmed.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        guard marker != "`" || !rest.contains("`") else { return nil }
        return Fence(marker: marker, count: count, label: rest)
    }

    static func language(_ raw: String) -> String {
        let value = raw.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        let label = value.trimmingCharacters(in: CharacterSet(charactersIn: "{}.")).lowercased()
        let aliases: [String: String] = [
            "js": "javascript", "jsx": "javascript", "ts": "typescript", "tsx": "typescript",
            "py": "python", "sh": "shell", "bash": "shell", "zsh": "shell", "fish": "shell",
            "md": "markdown", "mdx": "markdown", "mkd": "markdown", "markdown": "markdown",
            "yml": "yaml", "c++": "cpp", "c#": "csharp", "rs": "rust", "rb": "ruby",
            "ps1": "powershell", "ps": "powershell", "html5": "html"
        ]
        return aliases[label] ?? label
    }

    static func parse(_ source: String, inferUnfenced: Bool = true) -> [Block] {
        guard !source.isEmpty else { return [] }
        var result: [Block] = []
        var plain = "", code = "", current: Fence?
        func flushPlain() {
            guard !plain.isEmpty else { return }
            if inferUnfenced {
                result.append(contentsOf: infer(plain))
            } else {
                result.append(Block(kind: .prose, text: plain))
            }
            plain = ""
        }
        for line in lines(source) {
            if let opened = current {
                if let closing = fence(line.body), closing.marker == opened.marker,
                   closing.count >= opened.count, closing.label.isEmpty {
                    result.append(Block(kind: .code(language: language(opened.label), fenced: true, closed: true), text: code))
                    code = ""; current = nil
                } else {
                    code += line.source
                }
            } else if let opened = fence(line.body) {
                flushPlain(); current = opened; code = ""
            } else {
                plain += line.source
            }
        }
        if let opened = current {
            result.append(Block(kind: .code(language: language(opened.label), fenced: true, closed: false), text: code))
        } else { flushPlain() }
        return result
    }

    // Conservative paragraph-level inference. Ordinary prose, Markdown headings,
    // lists and indented paragraphs stay prose; a valid JSON object/array or
    // recognizable multi-line source syntax may be promoted.
    private static func infer(_ source: String) -> [Block] {
        let values = lines(source)
        var result = [Block](), group = "", ordinary = ""
        func flushGroup() {
            guard !group.isEmpty else { return }
            if let lang = inferredLanguage(group) {
                if !ordinary.isEmpty { result.append(Block(kind: .prose, text: ordinary)); ordinary = "" }
                result.append(Block(kind: .code(language: lang, fenced: false, closed: true), text: group))
            } else { ordinary += group }
            group = ""
        }
        for line in values {
            if line.body.trimmingCharacters(in: .whitespaces).isEmpty {
                flushGroup(); ordinary += line.source
            } else { group += line.source }
        }
        flushGroup()
        if !ordinary.isEmpty { result.append(Block(kind: .prose, text: ordinary)) }
        return result
    }

    private static func inferredLanguage(_ source: String) -> String? {
        let value = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = lines(source).map { $0.body.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if (value.hasPrefix("{") || value.hasPrefix("[")), value.utf8.count < 100_000,
           let data = value.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data),
           object is [String: Any] || object is [Any] { return "json" }
        guard rows.count >= 2 else { return nil }
        if value.hasPrefix("<?php") { return "php" }
        if value.hasPrefix("#!/bin/") || rows.allSatisfy({ $0.hasPrefix("$ ") }) { return "shell" }
        // Every line must resemble source, not just the first line. Avoid
        // interpreting explanatory sentences around examples as code.
        let codeLine = #"^(?:[{}\[\]();,]+|(?:import |from |def |class |func |function |const |let |var |return\b|if\s*\(|else\b|for\s*\(|while\s*\(|public |private |protected |static |async |await |use |namespace |echo |print\(|#include\b|//|/\*|\*|\$[A-Za-z_]|\s*#\!).*|.*(?:[;{}]|:\s*)$|[A-Za-z_][\w.]*\s*=\s*[^=].*$|[A-Za-z_][\w.]*\([^)]*\)\s*$)"#
        guard rows.allSatisfy({ $0.range(of: codeLine, options: .regularExpression) != nil }) else { return nil }
        if value.range(of: #"(?m)^\s*(?:def\s+\w+\(|from\s+[\w.]+\s+import\s+|import\s+\w+\s*$)"#, options: .regularExpression) != nil,
           value.contains(":") { return "python" }
        if value.range(of: #"(?m)^\s*(?:func\s+\w+\(|import\s+(?:Foundation|SwiftUI|AppKit|UIKit)\b)"#, options: .regularExpression) != nil { return "swift" }
        if value.range(of: #"(?m)^\s*(?:const |let |function\s+\w+\(|import .* from\s+)"#, options: .regularExpression) != nil,
           value.contains(";") || value.contains("{") { return "javascript" }
        if value.range(of: #"(?m)^\s*(?:public |private |class |function )[^\n]*\$[a-zA-Z_]"#, options: .regularExpression) != nil { return "php" }
        return nil
    }
}

// Small, deterministic syntax lexer. The first alternative consumes an entire
// comment/string before tokenizing its contents, and coloring is presentation-only.
enum GooseSyntaxLexer {
    struct Token: Equatable {
        enum Kind: Equatable { case comment, string, keyword, number, variable, type, call, plain }
        let kind: Kind
        let range: NSRange
    }
    private static let common = "as async await break case catch class const continue def defer do else enum export extends false finally for func function guard if implements import in interface let match namespace new nil null of private protected public return self static struct super switch throw throws true try type undefined use var void while with yield"
    private static let additions: [String: String] = [
        "php": "abstract array die echo empty final foreach global include include_once isset list require require_once trait unset",
        "python": "and assert del elif except False from global is lambda None nonlocal not or pass raise True",
        "swift": "actor any associatedtype convenience extension fileprivate final get indirect init inout internal isolated mutating nonisolated open operator override protocol repeat required rethrows set some subscript where",
        "typescript": "abstract any boolean declare infer keyof never number readonly satisfies string symbol unknown",
        "shell": "alias done elif esac fi local read set then until",
        "sql": "SELECT FROM WHERE JOIN LEFT RIGHT INNER OUTER ON GROUP BY HAVING ORDER LIMIT OFFSET INSERT INTO UPDATE DELETE CREATE ALTER DROP TABLE VALUES DISTINCT AS AND OR NOT NULL ASC DESC UNION",
        "rust": "crate dyn fn impl loop mod move mut pub ref trait unsafe use where",
        "json": "true false null", "yaml": "yes no true false null"
    ]

    static func tokens(_ source: String, language raw: String) -> [Token] {
        guard !source.isEmpty, source.utf16.count <= 100_000 else { return [] }
        let lang = GooseRichTextParser.language(raw)
        let hashComment = ["python", "shell", "php", "ruby", "yaml", "powershell"].contains(lang)
        let slashComment = !["json", "markdown", "yaml", "shell", "python", "sql", "html"].contains(lang)
        var commentParts = [String]()
        if hashComment { commentParts.append(#"#[^\r\n]*"#) }
        if slashComment { commentParts += [#"//[^\r\n]*"#, #"/\*[\s\S]*?(?:\*/|\z)"#] }
        if lang == "sql" { commentParts += [#"--[^\r\n]*"#, #"/\*[\s\S]*?(?:\*/|\z)"#] }
        if lang == "html" || lang == "xml" { commentParts.append(#"<!--[\s\S]*?(?:-->|\z)"#) }
        let comments = commentParts.isEmpty ? #"(?!)"# : commentParts.joined(separator:"|")
        let strings = #""(?:\\[\s\S]|[^"\\])*?(?:"|\z)|'(?:\\[\s\S]|[^'\\])*?(?:'|\z)|`(?:\\[\s\S]|[^`\\])*?(?:`|\z)"#
        let words = (common + " " + (additions[lang] ?? "")).split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator:"|")
        let keyword = lang == "sql" ? "(?i:\\b(?:" + words + ")\\b)" : "\\b(?:" + words + ")\\b"
        let number = #"(?<![\w.])(?:0[xX][0-9a-fA-F]+|0[bB][01]+|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\b"#
        let variable = #"\$[A-Za-z_][\w]*"#
        let type = #"\b[A-Z][A-Za-z0-9_]*\b"#
        let call = #"\b[A-Za-z_][\w]*(?=\s*\()"#
        let pattern = [comments, strings, keyword, number, variable, type, call].map { "(" + $0 + ")" }.joined(separator:"|")
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let kinds:[Token.Kind] = [.comment,.string,.keyword,.number,.variable,.type,.call]
        let full = NSRange(location: 0, length: source.utf16.count)
        return regex.matches(in: source, range: full).compactMap { match in
            guard let index = kinds.indices.first(where: { match.range(at:$0+1).location != NSNotFound }) else { return nil }
            return Token(kind: kinds[index], range: match.range)
        }
    }

    static func styled(_ code: String, language: String, fontSize: CGFloat) -> AttributedString {
        let ns = NSMutableAttributedString(string: code, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.20, green: 0.25, blue: 0.18, alpha: 1)
        ])
        let colors: [Token.Kind: NSColor] = [
            .comment: NSColor(srgbRed: 0.47, green: 0.51, blue: 0.43, alpha: 1),
            .string: NSColor(srgbRed: 0.33, green: 0.48, blue: 0.22, alpha: 1),
            .keyword: NSColor(srgbRed: 0.49, green: 0.29, blue: 0.55, alpha: 1),
            .number: NSColor(srgbRed: 0.73, green: 0.40, blue: 0.17, alpha: 1),
            .variable: NSColor(srgbRed: 0.34, green: 0.42, blue: 0.66, alpha: 1),
            .type: NSColor(srgbRed: 0.21, green: 0.45, blue: 0.52, alpha: 1),
            .call: NSColor(srgbRed: 0.22, green: 0.36, blue: 0.62, alpha: 1)
        ]
        for token in tokens(code, language: language) {
            if let color = colors[token.kind] { ns.addAttribute(.foregroundColor, value: color, range: token.range) }
        }
        return (try? AttributedString(ns, including: \.appKit)) ?? AttributedString(code)
    }
}

private let gooseCodeInk = Color(red: 0.20, green: 0.25, blue: 0.18)
private let gooseCodeSage = Color(red: 0.31, green: 0.44, blue: 0.27)
private let gooseCodeSurface = Color(red: 0.947, green: 0.951, blue: 0.914)
private let gooseCodeBorder = Color(red: 0.87, green: 0.885, blue: 0.82)

private enum GooseInlineMarkdown {
    static func text(_ value: String) -> AttributedString {
        // Foundation inline parsing does not instantiate a browser or fetch data.
        // Strip hyperlink destinations so an assistant response cannot cause an
        // external navigation. Unknown/HTML syntax is rendered as literal text.
        var styled = (try? AttributedString(markdown: value, options: .init(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        ))) ?? AttributedString(value)
        let links = styled.runs.filter { $0.link != nil }.map { $0.range }
        for range in links { styled[range].link = nil }
        return styled
    }
}

private struct GooseMarkdownPreview: View {
    let source: String
    let fontSize: CGFloat
    var selectable: Bool = true
    private var rows: [String] {
        source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
    }
    var body: some View {
        if selectable {
            content.textSelection(.enabled)
        } else {
            content
        }
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                line(row)
            }
        }
        .font(.system(size: fontSize))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func line(_ row: String) -> some View {
        let trimmed = row.trimmingCharacters(in: .whitespaces)
        let hashes = trimmed.prefix { $0 == "#" }.count
        if trimmed.isEmpty {
            Spacer().frame(height: 3)
        } else if (1...6).contains(hashes) && trimmed.dropFirst(hashes).first == " " {
            Text(GooseInlineMarkdown.text(String(trimmed.dropFirst(hashes + 1))))
                .font(.system(size: fontSize + CGFloat(max(0, 4 - hashes)), weight: .semibold))
                .padding(.top, 4)
        } else if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            Divider().padding(.vertical, 3)
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            HStack(alignment:.firstTextBaseline, spacing:7) {
                Text("•").foregroundStyle(gooseCodeSage)
                Text(GooseInlineMarkdown.text(String(trimmed.dropFirst(2))))
            }
        } else if trimmed.hasPrefix("> ") {
            HStack(alignment: .top, spacing: 7) {
                RoundedRectangle(cornerRadius: 2).fill(gooseCodeSage.opacity(0.5)).frame(width: 3)
                Text(GooseInlineMarkdown.text(String(trimmed.dropFirst(2)))).italic()
            }
        } else if trimmed.hasPrefix("|") {
            Text(row).font(.system(size: max(10, fontSize - 1), design: .monospaced))
        } else {
            Text(GooseInlineMarkdown.text(row))
        }
    }
}

@MainActor private final class GooseCodePresentation: ObservableObject {
    @Published var preview = false
    @Published var copied = false
}
private struct GooseCodeBlock: View {
    let source: String
    let language: String
    let closed: Bool
    let fontSize: CGFloat
    @StateObject private var state = GooseCodePresentation()
    private var markdown: Bool { language == "markdown" }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(gooseCodeSage)
                Text(language.isEmpty ? "Код" : language)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(gooseCodeSage).lineLimit(1)
                if !closed {
                    Text("…").font(.system(size: 11)).foregroundStyle(gooseCodeSage)
                        .help("Код ещё генерируется")
                }
                Spacer(minLength: 3)
                if markdown {
                    HStack(spacing: 2) {
                        modeButton("Превью", preview: true)
                        modeButton("Источник", preview: false)
                    }
                    .padding(2).background(gooseCodeBorder.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(source, forType: .string)
                    state.copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.3))
                        state.copied = false
                    }
                } label: {
                    Image(systemName: state.copied ? "checkmark" : "document.on.document")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(gooseCodeSage)
                        .padding(5)
                }
                .buttonStyle(.plain)
                .help(state.copied ? "Скопировано" : "Скопировать код")
                .accessibilityLabel(state.copied ? "Код скопирован" : "Скопировать код")
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(gooseCodeBorder.opacity(0.46))
            Divider().overlay(gooseCodeBorder)
            if markdown && state.preview {
                GooseMarkdownPreview(source: source, fontSize: fontSize)
                    .padding(9)
            } else {
                ScrollView(.horizontal) {
                    Text(GooseSyntaxLexer.styled(source, language: language, fontSize: max(10, fontSize - 1)))
                        .fixedSize(horizontal: true, vertical: true)
                        .textSelection(.enabled)
                        .padding(9)
                }
                .scrollIndicators(.automatic)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(gooseCodeInk)
        .background(gooseCodeSurface, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(gooseCodeBorder, lineWidth: 1))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func modeButton(_ title: String, preview: Bool) -> some View {
        Button { state.preview = preview } label: {
            Text(title).font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(state.preview == preview ? Color.white : gooseCodeSage)
                .padding(.horizontal, 5).padding(.vertical, 3)
                .background(state.preview == preview ? gooseCodeSage : .clear, in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(state.preview == preview ? .isSelected : [])
    }
}

/// Reusable renderer for live replies and archived conversations.
struct GooseRichChatText: View {
    let text: String
    var fontSize: CGFloat = 13
    var onProseTap: (() -> Void)? = nil

    var body: some View {
        let blocks = GooseRichTextParser.parse(text)
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block.kind {
                case .prose:
                    // Paragraphs remain selectable; no unsafe WebKit preview.
                    if let onProseTap {
                        GooseMarkdownPreview(source: block.text, fontSize: fontSize, selectable: false)
                            .contentShape(Rectangle())
                            .onTapGesture(perform: onProseTap)
                    } else {
                        GooseMarkdownPreview(source: block.text, fontSize: fontSize)
                    }
                case .code(let language, _, let closed):
                    GooseCodeBlock(source: block.text, language: language, closed: closed, fontSize: fontSize)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// Offline checks can be invoked from the app's synthetic probe; no clipboard,
// network, user data, or permission dialogs.
enum GooseRichTextFixtures {
    static func failures() -> [String] {
        typealias Kind = GooseRichTextParser.Block.Kind
        var failures: [String] = []
        func check(_ label: String, _ condition: @autoclosure () -> Bool) {
            if !condition() { failures.append(label) }
        }
        let fenced = GooseRichTextParser.parse("Привет\r\n```php\r\n<?php\r\necho 'hi';\r\n```\r\nДалее")
        check("fenced sequence", fenced.count == 3)
        if fenced.count == 3 {
            check("prose preserved", fenced[0].text == "Привет\r\n" && fenced[2].text == "Далее")
            check("fence source exact", fenced[1].kind == Kind.code(language:"php",fenced:true,closed:true) && fenced[1].text == "<?php\r\necho 'hi';\r\n")
        }
        let markdown = GooseRichTextParser.parse("~~~~md\n# Заголовок\n~~~\nкод\n~~~\n~~~~\n")
        check("long tilde fence + markdown alias", markdown.count == 1 && markdown[0].kind == Kind.code(language:"markdown",fenced:true,closed:true))
        check("nested shorter fence stays literal", markdown.first?.text == "# Заголовок\n~~~\nкод\n~~~\n")
        let partial = GooseRichTextParser.parse("```ts\nconst x = 1")
        check("streaming fence", partial.first?.kind == Kind.code(language:"typescript",fenced:true,closed:false))
        check("no added newline", partial.first?.text == "const x = 1")
        let mixed = GooseRichTextParser.parse("```js\nx();\n~~~\n````\n")
        check("mismatched marker literal", mixed.first?.text == "x();\n~~~\n")
        let prose = GooseRichTextParser.parse("Просто текст.\n**Жирный** и `inline`.\n- пункт\n")
        check("prose stays prose", prose.count == 1 && prose.first?.kind == .prose)
        let source = "const foo = 7;\nfunction bar() {\n return foo;\n}\n"
        let detected = GooseRichTextParser.parse(source)
        check("multi-line source inferred", detected.first?.kind == Kind.code(language:"javascript",fenced:false,closed:true) && detected.first?.text == source)
        let json = GooseRichTextParser.parse("{\"name\": \"goose\", \"count\": 1}")
        check("valid JSON inferred", json.first?.kind == Kind.code(language:"json",fenced:false,closed:true))
        check("invalid JSON remains prose", GooseRichTextParser.parse("{text}").first?.kind == .prose)
        let lex = "const name = \"if 42\"; // echo"
        let tokens = GooseSyntaxLexer.tokens(lex, language:"js")
        let ns = lex as NSString
        let byKind = tokens.map { ($0.kind, ns.substring(with: $0.range)) }
        check("keyword token", byKind.contains { $0.0 == .keyword && $0.1 == "const" })
        check("string suppresses keyword/numeric matches", byKind.contains { $0.0 == .string && $0.1 == "\"if 42\"" } && !byKind.contains { $0.1 == "42" })
        check("comment suppresses keyword", byKind.contains { $0.0 == .comment && $0.1 == "// echo" } && !byKind.contains { $0.1 == "echo" })
        let inline = GooseInlineMarkdown.text("[link](https://example.invalid) **bold** <script>alert(1)</script>")
        check("no active links", inline.runs.allSatisfy { $0.link == nil })
        check("literal HTML", String(inline.characters).contains("<script>"))
        return failures
    }
}
