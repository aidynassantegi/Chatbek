import AppKit

/// Рендер Markdown для ответов. Абзацы, заголовки H1–H6, списки (вложенные, нумерованные, чек-листы),
/// **жирный**, *курсив*, ~~зачёркнутый~~, `код`, ссылки. Блоки кода, таблицы, цитаты и разделители
/// отдаются отдельными блоками — их рисуют свои виды (CodeBlockView, TableBlockView, QuoteBlockView, RuleView).
enum Markdown {
    enum Block {
        case text(NSAttributedString)
        case code(language: String, code: String)
        case table(header: [String], rows: [[String]], alignments: [NSTextAlignment])
        case quote([Block])
        case rule
    }

    static let bodyFont = NSFont.systemFont(ofSize: 14)
    static let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private static let inlineCodeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .medium)
    private static let lineSpacing: CGFloat = 4

    static var bodyAttributes: [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        return [.font: bodyFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
    }

    // MARK: - Блоки

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var textLines: [String] = []
        var quoteLines: [String] = []
        var codeLines: [String]?
        var language = ""
        let lines = text.components(separatedBy: "\n")

        func flushText() {
            if let rendered = renderText(textLines) { blocks.append(.text(rendered)) }
            textLines = []
        }
        func flushQuote() {
            guard !quoteLines.isEmpty else { return }
            let inner = Markdown.blocks(quoteLines.joined(separator: "\n"))
            if !inner.isEmpty { blocks.append(.quote(inner)) }
            quoteLines = []
        }

        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            index += 1

            if trimmed.hasPrefix("```") {
                if let code = codeLines {
                    blocks.append(.code(language: language, code: code.joined(separator: "\n")))
                    codeLines = nil
                } else {
                    flushText(); flushQuote()
                    language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    codeLines = []
                }
                continue
            }
            if codeLines != nil {
                codeLines?.append(line)
                continue
            }

            // Цитата: подряд идущие строки с «>».
            if trimmed.hasPrefix(">") {
                flushText()
                quoteLines.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            flushQuote()

            // Таблица: строка с «|», за ней строка-разделитель вида | --- | :---: |.
            if trimmed.contains("|"), index < lines.count, let alignments = tableSeparator(lines[index]) {
                flushText()
                let header = tableCells(trimmed)
                var rows: [[String]] = []
                index += 1
                while index < lines.count, lines[index].contains("|"),
                      !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(tableCells(lines[index]))
                    index += 1
                }
                let columns = header.count
                blocks.append(.table(header: header,
                                     rows: rows.map { Array(($0 + Array(repeating: "", count: columns)).prefix(columns)) },
                                     alignments: Array((alignments + Array(repeating: .left, count: columns)).prefix(columns))))
                continue
            }

            if isRule(trimmed) {
                flushText()
                blocks.append(.rule)
                continue
            }
            textLines.append(line)
        }
        // Блок кода, который ещё печатается, показываем сразу.
        if let code = codeLines { blocks.append(.code(language: language, code: code.joined(separator: "\n"))) }
        flushText()
        flushQuote()
        return blocks
    }

    private static func isRule(_ line: String) -> Bool {
        let chars = line.filter { !$0.isWhitespace }
        guard chars.count >= 3, let first = chars.first, "-*_".contains(first) else { return false }
        return chars.allSatisfy { $0 == first }
    }

    /// Строка-разделитель таблицы → выравнивание столбцов, иначе nil.
    /// Понимает и «псевдотаблицы» с «+» на стыках: ---------+---------.
    private static func tableSeparator(_ line: String) -> [NSTextAlignment]? {
        let cells = tableCells(line.replacingOccurrences(of: "+", with: "|"))
        guard !cells.isEmpty else { return nil }
        var alignments: [NSTextAlignment] = []
        for cell in cells {
            let dashes = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard dashes.count >= 3, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
            case (true, true): alignments.append(.center)
            case (false, true): alignments.append(.right)
            default: alignments.append(.left)
            }
        }
        return alignments
    }

    private static func tableCells(_ line: String) -> [String] {
        var row = line.trimmingCharacters(in: .whitespaces)
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|") && !row.hasSuffix("\\|") { row.removeLast() }
        // «\|» внутри ячейки — это символ, а не граница.
        return row.replacingOccurrences(of: "\\|", with: "\u{0}")
            .components(separatedBy: "|")
            .map { $0.replacingOccurrences(of: "\u{0}", with: "|").trimmingCharacters(in: .whitespaces) }
    }

    // MARK: - Текст

    /// Каждая непустая строка — отдельный абзац. Пустые строки превращаются в отступ, а не в пустую строку.
    private static func renderText(_ lines: [String], color baseColor: NSColor = .labelColor) -> NSAttributedString? {
        let result = NSMutableAttributedString()
        var gapBefore = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                gapBefore = true
                continue
            }

            // Рамки и схемы из псевдографики вне блока кода: моноширинный шрифт и исходные отступы, иначе всё разъедется.
            if line.unicodeScalars.contains(where: { (0x2500...0x259F).contains($0.value) }) {
                let style = NSMutableParagraphStyle()
                style.lineSpacing = 0
                style.paragraphSpacingBefore = result.length == 0 ? 0 : (gapBefore ? 10 : 0)
                if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
                result.append(NSAttributedString(string: line, attributes: [
                    .font: codeFont, .foregroundColor: baseColor, .paragraphStyle: style,
                ]))
                gapBefore = false
                continue
            }

            let style = NSMutableParagraphStyle()
            style.lineSpacing = lineSpacing
            var font = bodyFont
            var color = baseColor
            var content = trimmed
            var marker: NSAttributedString?
            let isFirst = result.length == 0

            let hashes = trimmed.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).hasPrefix(" ") {
                content = String(trimmed.dropFirst(hashes + 1))
                switch hashes {
                case 1: font = .systemFont(ofSize: 20, weight: .bold)
                case 2: font = .systemFont(ofSize: 17, weight: .semibold)
                case 3: font = .systemFont(ofSize: 15, weight: .semibold)
                default:
                    font = .systemFont(ofSize: 14, weight: .semibold)
                    color = .secondaryLabelColor
                }
                style.paragraphSpacingBefore = isFirst ? 0 : (hashes <= 2 ? 16 : 12)
                style.paragraphSpacing = 2
            } else if let item = listItem(line) {
                // Висячий отступ: перенесённые строки выравниваются по тексту, а не по маркеру.
                let indent = CGFloat(item.level) * 20
                style.firstLineHeadIndent = indent
                style.headIndent = indent + 20
                style.tabStops = [NSTextTab(textAlignment: .left, location: indent + 20)]
                style.paragraphSpacingBefore = isFirst ? 0 : (gapBefore ? 10 : 4)
                content = item.text
                marker = NSAttributedString(string: item.marker + "\t", attributes: [
                    .font: item.isTask ? NSFont.systemFont(ofSize: 15) : bodyFont,
                    .foregroundColor: item.isDone ? Palette.accent : (item.isTask ? NSColor.secondaryLabelColor : color),
                    .paragraphStyle: style,
                ])
                if item.isDone { color = .secondaryLabelColor }
            } else {
                style.paragraphSpacingBefore = isFirst ? 0 : (gapBefore ? 10 : 2)
            }

            if !isFirst { result.append(NSAttributedString(string: "\n")) }
            if let marker { result.append(marker) }
            result.append(inline(content, font: font, color: color, style: style))
            gapBefore = false
        }
        return result.length == 0 ? nil : result
    }

    private struct ListItem {
        let level: Int
        let marker: String
        let text: String
        var isTask = false
        var isDone = false
    }

    private static func listItem(_ line: String) -> ListItem? {
        let spaces = line.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let rest = line.drop(while: { $0 == " " || $0 == "\t" })
        let level = min(spaces / 2, 4)
        for bullet in ["- ", "* ", "+ "] where rest.hasPrefix(bullet) {
            let text = rest.dropFirst(2)
            // Чек-листы: «- [ ] дело» и «- [x] готово».
            if text.hasPrefix("[ ] ") { return ListItem(level: level, marker: "☐", text: String(text.dropFirst(4)), isTask: true) }
            if text.hasPrefix("[x] ") || text.hasPrefix("[X] ") {
                return ListItem(level: level, marker: "☑", text: String(text.dropFirst(4)), isTask: true, isDone: true)
            }
            return ListItem(level: level, marker: ["•", "◦", "▪"][level % 3], text: String(text))
        }
        let digits = rest.prefix(while: \.isNumber)
        let afterDigits = rest.dropFirst(digits.count)
        if !digits.isEmpty, digits.count <= 3, afterDigits.hasPrefix(". ") || afterDigits.hasPrefix(") ") {
            return ListItem(level: level, marker: "\(digits).", text: String(afterDigits.dropFirst(2)))
        }
        return nil
    }

    /// Строчное форматирование: жирный, курсив, зачёркнутый, код, ссылки.
    static func inline(_ text: String, font: NSFont = bodyFont, color: NSColor = .labelColor,
                       style: NSParagraphStyle? = nil) -> NSAttributedString {
        var base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if let style { base[.paragraphStyle] = style }
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: base)
        }

        let result = NSMutableAttributedString()
        for run in parsed.runs {
            var attributes = base
            var runFont = font
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    runFont = inlineCodeFont
                    attributes[.backgroundColor] = Palette.inlineCode
                }
                if intent.contains(.stronglyEmphasized) {
                    runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask)
                }
                if intent.contains(.emphasized) {
                    runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask)
                }
                if intent.contains(.strikethrough) {
                    attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                    attributes[.foregroundColor] = NSColor.secondaryLabelColor
                }
            }
            if let link = run.link { attributes[.link] = link }
            attributes[.font] = runFont
            result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }
        return result
    }
}

// MARK: - Подсветка кода

/// Простая подсветка без зависимостей: ключевые слова, строки, числа, комментарии. Цвета как в Xcode.
enum SyntaxHighlighter {
    private static let keyword = dynamic(light: (0.61, 0.14, 0.58), dark: (0.99, 0.37, 0.64))
    private static let string = dynamic(light: (0.77, 0.10, 0.09), dark: (0.99, 0.42, 0.36))
    private static let number = dynamic(light: (0.11, 0.0, 0.81), dark: (0.82, 0.75, 0.41))
    private static let comment = dynamic(light: (0.42, 0.47, 0.53), dark: (0.50, 0.55, 0.60))
    private static let type = dynamic(light: (0.04, 0.31, 0.47), dark: (0.36, 0.85, 1.0))

    private static let keywords: Set<String> = [
        "func", "let", "var", "const", "if", "else", "for", "while", "return", "class", "struct", "enum",
        "import", "from", "def", "in", "of", "true", "false", "nil", "null", "None", "True", "False", "self",
        "this", "new", "try", "catch", "throw", "throws", "async", "await", "public", "private", "protected",
        "static", "fn", "pub", "mut", "impl", "use", "package", "interface", "type", "switch", "case", "break",
        "continue", "guard", "do", "then", "end", "elif", "lambda", "with", "as", "yield", "export", "default",
        "extends", "implements", "override", "final", "protocol", "extension", "where", "and", "or", "not",
        "is", "echo", "function", "local", "select", "insert", "update", "delete", "into", "values", "join",
        "go", "chan", "defer", "match", "val", "object", "trait", "fun", "when", "void", "int", "string",
        "bool", "float", "double", "char", "long", "unsigned", "auto", "namespace", "typedef", "sizeof",
        "SELECT", "FROM", "WHERE", "INSERT", "UPDATE", "DELETE", "JOIN", "ORDER", "BY", "GROUP", "AND", "OR",
    ]
    /// Языки, где «#» начинает комментарий.
    private static let hashComments: Set<String> = [
        "python", "py", "bash", "sh", "shell", "zsh", "ruby", "rb", "yaml", "yml", "toml", "perl", "r",
        "dockerfile", "makefile", "conf", "ini", "powershell", "ps1", "elixir", "nim",
    ]

    static func highlight(_ code: String, language: String, font: NSFont,
                          style: NSParagraphStyle) -> NSAttributedString {
        let result = NSMutableAttributedString(string: code, attributes: [
            .font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
        ])
        let ns = code as NSString
        let full = NSRange(location: 0, length: ns.length)
        func paint(_ pattern: String, _ color: NSColor, options: NSRegularExpression.Options = []) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for match in regex.matches(in: code, range: full) {
                result.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }

        let words = try? NSRegularExpression(pattern: #"\b[A-Za-z_][A-Za-z0-9_]*\b"#)
        for match in words?.matches(in: code, range: full) ?? [] {
            let word = ns.substring(with: match.range)
            if keywords.contains(word) {
                result.addAttribute(.foregroundColor, value: keyword, range: match.range)
            } else if word.first?.isUppercase == true, word.count > 1 {
                result.addAttribute(.foregroundColor, value: type, range: match.range)
            }
        }
        paint(#"\b(0x[0-9A-Fa-f]+|\d+(\.\d+)?)\b"#, number)
        // Строки и комментарии — одним проходом слева направо: что началось раньше, то и считается.
        // Так «//» внутри "http://…" не станет комментарием, а кавычка в комментарии — строкой.
        let lang = language.lowercased()
        let commentPattern: String
        if hashComments.contains(lang) {
            commentPattern = #"#[^\n]*"#
        } else if ["sql", "lua", "haskell", "hs"].contains(lang) {
            commentPattern = #"--[^\n]*"#
        } else if ["html", "xml", "svg"].contains(lang) {
            commentPattern = #"<!--[\s\S]*?-->"#
        } else {
            commentPattern = #"//[^\n]*|/\*[\s\S]*?\*/"#
        }
        let stringPattern = #""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`[^`]*`"#
        if let regex = try? NSRegularExpression(pattern: "(\(commentPattern))|(\(stringPattern))") {
            for match in regex.matches(in: code, range: full) {
                let isComment = match.range(at: 1).location != NSNotFound
                result.addAttribute(.foregroundColor, value: isComment ? comment : string, range: match.range)
            }
        }
        return result
    }

    private static func dynamic(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        }
    }
}
