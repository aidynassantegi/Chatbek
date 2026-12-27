import AppKit

/// Стопка блоков ответа: абзацы, код, таблицы, цитаты, разделители. Уже созданные виды переиспользуются,
/// чтобы при стриминге не пересоздавать всё на каждый кусок. Используется и внутри цитат.
final class BlockStackView: NSStackView {
    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 12
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ blocks: [Markdown.Block]) {
        var views = arrangedSubviews
        for (index, block) in blocks.enumerated() {
            let existing = index < views.count ? views[index] : nil
            switch block {
            case .text(let text):
                if let label = existing as? WrappingLabel {
                    if label.attributedStringValue != text { label.attributedStringValue = text }
                } else {
                    let label = WrappingLabel.make()
                    label.attributedStringValue = text
                    replace(at: index, in: &views, with: label)
                }
            case .code(let language, let code):
                let view = existing as? CodeBlockView ?? CodeBlockView()
                view.update(language: language, code: code)
                if view !== existing { replace(at: index, in: &views, with: view) }
            case .table(let header, let rows, let alignments):
                let view = existing as? TableBlockView ?? TableBlockView()
                view.update(header: header, rows: rows, alignments: alignments)
                if view !== existing { replace(at: index, in: &views, with: view) }
            case .quote(let inner):
                let view = existing as? QuoteBlockView ?? QuoteBlockView()
                view.update(inner)
                if view !== existing { replace(at: index, in: &views, with: view) }
            case .rule:
                if !(existing is RuleView) { replace(at: index, in: &views, with: RuleView()) }
            }
        }
        for view in views.dropFirst(blocks.count) { view.removeFromSuperview() }
    }

    /// Текст блоков так, как он виден, — для кнопки «Копировать» у цитаты.
    var plainText: String {
        arrangedSubviews.compactMap { view -> String? in
            switch view {
            case let label as WrappingLabel: return label.attributedStringValue.string.replacingOccurrences(of: "\t", with: " ")
            case let table as TableBlockView: return table.plainText
            case let code as CodeBlockView: return code.text
            case let quote as QuoteBlockView: return quote.plainText
            default: return nil
            }
        }.joined(separator: "\n\n")
    }

    private func replace(at index: Int, in views: inout [NSView], with view: NSView) {
        if index < views.count {
            views[index].removeFromSuperview()
            views.remove(at: index)
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        insertArrangedSubview(view, at: index)
        view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        views.insert(view, at: index)
    }
}

/// Таблица из Markdown: шапка на сером фоне, строки через тонкие линии, рамка со скруглением.
final class TableBlockView: BubbleView {
    private let stack = NSStackView()
    private var shape: (header: [String], rows: [[String]], alignments: [NSTextAlignment])?
    private let copyButton = HoverButton(symbol: "doc.on.doc", toolTip: String(localized: "Copy table"), pointSize: 12)

    init() {
        super.init(color: .clear, radius: 8, border: Palette.border)
        layer?.masksToBounds = true
        // Кнопка поверх шапки таблицы, видна при наведении.
        copyButton.onClick = { [weak self] in self?.copy() }
        copyButton.isHidden = true
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(copyButton)
        NSLayoutConstraint.activate([
            copyButton.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            copyButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Строки через перевод строки, ячейки через табуляцию: при вставке в Excel или Numbers разложится по ячейкам.
    var tsv: String {
        guard let shape else { return "" }
        let plain = { (cell: String) in Markdown.inline(cell).string }
        return ([shape.header] + shape.rows).map { $0.map(plain).joined(separator: "\t") }.joined(separator: "\n")
    }

    /// Для вставки в сообщение: «Время | Статус» построчно, без линий разметки.
    var plainText: String {
        guard let shape else { return "" }
        let plain = { (cell: String) in Markdown.inline(cell).string }
        return ([shape.header] + shape.rows).map { $0.map(plain).joined(separator: " | ") }.joined(separator: "\n")
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tsv, forType: .string)
        copyButton.flashCheckmark()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { copyButton.isHidden = false }
    override func mouseExited(with event: NSEvent) { copyButton.isHidden = true }

    func update(header: [String], rows: [[String]], alignments: [NSTextAlignment]) {
        // При стриминге строки добавляются по одной: перестраиваем, только если что-то изменилось.
        if let shape, shape.header == header, shape.rows == rows, shape.alignments == alignments { return }
        shape = (header, rows, alignments)
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        addRow(header, alignments: alignments, isHeader: true)
        for row in rows {
            addSeparator()
            addRow(row, alignments: alignments, isHeader: false)
        }
    }

    private func addRow(_ cells: [String], alignments: [NSTextAlignment], isHeader: Bool) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.alignment = .top
        row.spacing = 0
        for (index, cell) in cells.enumerated() {
            let style = NSMutableParagraphStyle()
            style.alignment = index < alignments.count ? alignments[index] : .left
            style.lineSpacing = 2
            let font = isHeader ? NSFont.systemFont(ofSize: 13, weight: .semibold) : NSFont.systemFont(ofSize: 13)
            let label = WrappingLabel.make()
            label.attributedStringValue = Markdown.inline(cell, font: font, style: style)
            let padded = NSView()
            padded.translatesAutoresizingMaskIntoConstraints = false
            padded.addSubview(label)
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: padded.topAnchor, constant: 7),
                label.bottomAnchor.constraint(equalTo: padded.bottomAnchor, constant: -7),
                label.leadingAnchor.constraint(equalTo: padded.leadingAnchor, constant: 10),
                label.trailingAnchor.constraint(equalTo: padded.trailingAnchor, constant: -10),
            ])
            row.addArrangedSubview(padded)
        }
        let container = isHeader ? BubbleView(color: Palette.codeBlock, radius: 0) : NSView()
        container.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: container.topAnchor),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        add(container)
    }

    private func addSeparator() {
        let line = BubbleView(color: Palette.border, radius: 0)
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        add(line)
    }

    private func add(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
}

/// Цитата или готовый текст (ответ, письмо, перевод): карточка с полосой слева и своей кнопкой «Копировать».
/// Внутри — те же блоки, что в ответе (абзацы, таблицы, код). Копируется читаемый текст без разметки.
final class QuoteBlockView: BubbleView {
    private let bar = BubbleView(color: Palette.accent, radius: 1.5)
    private let content = BlockStackView()
    private let copyButton = HoverButton(symbol: "doc.on.doc", toolTip: String(localized: "Copy"), pointSize: 12)

    init() {
        super.init(color: Palette.codeBlock, radius: 10)
        content.spacing = 10
        copyButton.onClick = { [weak self] in self?.copy() }
        for view in [bar, content, copyButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            bar.widthAnchor.constraint(equalToConstant: 3),
            content.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 12),
            content.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -4),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            copyButton.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            copyButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ blocks: [Markdown.Block]) { content.update(blocks) }

    var plainText: String { content.plainText }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(plainText, forType: .string)
        copyButton.flashCheckmark()
    }
}

/// Разделитель «---»: тонкая линия.
final class RuleView: NSView {
    init() {
        super.init(frame: .zero)
        let line = BubbleView(color: Palette.border, radius: 0)
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 9),
            line.heightAnchor.constraint(equalToConstant: 1),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
