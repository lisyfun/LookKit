import AppKit
import UniformTypeIdentifiers

final class ArchivePreviewController: NSViewController, PreviewContentController,
                                      NSOutlineViewDataSource, NSOutlineViewDelegate {

    private var roots: [ArchiveNode] = []
    private var format = ""

    private let headerLabel = NSTextField(labelWithString: "")
    private let outlineView = NSOutlineView()
    private let scrollView = NSScrollView()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    override func loadView() {
        let container = NSView()

        headerLabel.font = .systemFont(ofSize: 11, weight: .medium)
        headerLabel.textColor = .secondaryLabelColor
        headerLabel.lineBreakMode = .byTruncatingMiddle
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(headerLabel)

        configureOutline()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        container.addSubview(scrollView)

        NSLayoutConstraint.activate([
            headerLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            headerLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            headerLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),

            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 8),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        view = container
    }

    private func configureOutline() {
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "名称"
        nameColumn.minWidth = 200
        nameColumn.width = 360

        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "原始大小"
        sizeColumn.minWidth = 80
        sizeColumn.width = 100
        sizeColumn.maxWidth = 140

        let compressedColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("compressed"))
        compressedColumn.title = "压缩后"
        compressedColumn.minWidth = 80
        compressedColumn.width = 100
        compressedColumn.maxWidth = 140

        let dateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
        dateColumn.title = "修改时间"
        dateColumn.minWidth = 130
        dateColumn.width = 160

        outlineView.addTableColumn(nameColumn)
        outlineView.addTableColumn(sizeColumn)
        outlineView.addTableColumn(compressedColumn)
        outlineView.addTableColumn(dateColumn)
        outlineView.outlineTableColumn = nameColumn
        outlineView.headerView = NSTableHeaderView()
        outlineView.usesAlternatingRowBackgroundColors = true
        outlineView.rowHeight = 22
        outlineView.intercellSpacing = NSSize(width: 8, height: 2)
        outlineView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outlineView.allowsMultipleSelection = false
        outlineView.indentationPerLevel = 14
        outlineView.autoresizesOutlineColumn = true
        outlineView.dataSource = self
        outlineView.delegate = self
    }

    func prepare(url: URL) throws {
        do {
            let result = try ArchiveReader.read(url: url)
            format = result.format
            roots = ArchiveTree.build(from: result.entries)

            let counts = ArchiveTree.counts(in: roots)
            let totalSize = result.entries
                .filter { !$0.isDirectory }
                .reduce(Int64(0)) { $0 + $1.uncompressedSize }
            let compressedTotal = result.entries
                .compactMap { $0.compressedSize }
                .reduce(Int64(0), +)

            var summary = "\(format) · \(counts.directories) 个文件夹，\(counts.files) 个文件"
            summary += " · 原始 \(Self.bytes(totalSize))"
            if compressedTotal > 0 {
                summary += " · 压缩后 \(Self.bytes(compressedTotal))"
            }
            if result.truncated {
                summary += " · 仅显示前 \(ArchiveReader.maxEntries) 项"
            }

            headerLabel.textColor = .secondaryLabelColor
            headerLabel.stringValue = summary
        } catch {
            roots = []
            headerLabel.textColor = .systemRed
            headerLabel.stringValue = "无法解析压缩包：\(error.localizedDescription)"
        }

        outlineView.reloadData()

        if format != "" {
            outlineView.expandItem(nil, expandChildren: roots.count <= 500)
        }
    }

    // MARK: - Outline data source

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let node = item as? ArchiveNode else { return roots.count }
        return node.children.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let node = item as? ArchiveNode else { return roots[index] }
        return node.children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? ArchiveNode else { return false }
        return node.isDirectory && !node.children.isEmpty
    }

    // MARK: - Outline delegate

    func outlineView(
        _ outlineView: NSOutlineView,
        viewFor tableColumn: NSTableColumn?,
        item: Any
    ) -> NSView? {
        guard let column = tableColumn, let node = item as? ArchiveNode else { return nil }

        let cell = NSTableCellView()
        cell.identifier = column.identifier
        cell.toolTip = node.path

        let field = NSTextField(labelWithString: "")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.lineBreakMode = .byTruncatingMiddle
        field.font = .systemFont(ofSize: 12, weight: node.isDirectory ? .medium : .regular)
        cell.addSubview(field)
        cell.textField = field

        switch column.identifier.rawValue {
        case "name":
            let iconView = NSImageView()
            iconView.image = fileIcon(for: node)
            iconView.imageScaling = .scaleProportionallyDown
            iconView.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(iconView)
            cell.imageView = iconView

            NSLayoutConstraint.activate([
                iconView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 16),
                iconView.heightAnchor.constraint(equalToConstant: 16),
                field.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            field.stringValue = node.name

        case "size":
            field.alignment = .right
            field.textColor = .secondaryLabelColor
            if node.isDirectory {
                field.stringValue = node.fileCount > 0 ? Self.bytes(node.totalSize) : "—"
            } else {
                field.stringValue = Self.bytes(node.totalSize)
            }
            constrainTrailing(field, in: cell)

        case "compressed":
            field.alignment = .right
            field.textColor = .secondaryLabelColor
            if node.hasAllCompressed, node.totalCompressed > 0 || !node.isDirectory {
                field.stringValue = Self.bytes(node.totalCompressed)
            } else {
                field.stringValue = "—"
            }
            constrainTrailing(field, in: cell)

        case "date":
            field.textColor = .secondaryLabelColor
            field.stringValue = node.entry?.modified.map(Self.dateFormatter.string(from:)) ?? ""
            constrainTrailing(field, in: cell)

        default:
            break
        }

        return cell
    }

    private func constrainTrailing(_ field: NSTextField, in cell: NSTableCellView) {
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
    }

    private func fileIcon(for node: ArchiveNode) -> NSImage {
        if node.isDirectory {
            return NSWorkspace.shared.icon(for: .folder)
        }
        let ext = (node.name as NSString).pathExtension
        if let type = UTType(filenameExtension: ext) {
            return NSWorkspace.shared.icon(for: type)
        }
        return NSWorkspace.shared.icon(for: .data)
    }

    private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}
