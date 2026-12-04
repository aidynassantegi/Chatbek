import AppKit

/// Таблица из Markdown: шапка на сером фоне, строки через тонкие линии, рамка со скруглением.
final class TableBlockView: BubbleView {
    private let stack = NSStackView()
    private var shape: (header: [String], rows: [[String]], alignments: [NSTextAlignment])?

    init() {
        super.init(color: .clear, radius: 8, border: Palette.border)
        layer?.masksToBounds = true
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
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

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

/// Цитата: вертикальная полоса слева и приглушённый текст.
final class QuoteBlockView: NSView {
    private let bar = BubbleView(color: Palette.border, radius: 1.5)
    private let label = WrappingLabel.make()

    init() {
        super.init(frame: .zero)
        for view in [bar, label] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            bar.widthAnchor.constraint(equalToConstant: 3),
            label.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ text: NSAttributedString) {
        if label.attributedStringValue != text { label.attributedStringValue = text }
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
