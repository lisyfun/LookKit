import AppKit
import UniformTypeIdentifiers

final class ArchivePreviewController: NSViewController, PreviewContentController,
                                      NSTableViewDataSource, NSTableViewDelegate {

    private var entries: [ArchiveEntry] = []
    private var format = ""

    private let headerLabel = NSTextField(labelWithString: "")
    private let tableView = NSTableView()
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

        configureTable()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = tableView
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

    private func configureTable() {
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

        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(sizeColumn)
        tableView.addTableColumn(compressedColumn)
        tableView.addTableColumn(dateColumn)
        tableView.headerView = NSTableHeaderView()
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 22
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
    }

    func prepare(url: URL) throws {
        do {
            let result = try ArchiveReader.read(url: url)
            format = result.format
            entries = result.entries.sorted { left, right in
                if left.isDirectory != right.isDirectory {
                    return left.isDirectory && !right.isDirectory
                }
                return left.path.localizedStandardCompare(right.path) == .orderedAscending
            }

            let totalSize = entries.reduce(Int64(0)) { $0 + $1.uncompressedSize }
            let compressedTotal = entries.compactMap { $0.compressedSize }.reduce(Int64(0), +)

            var summary = "\(format) · \(entries.count) 项 · 原始 \(Self.bytes(totalSize))"
            if compressedTotal > 0 {
                summary += " · 压缩后 \(Self.bytes(compressedTotal))"
            }
            if result.truncated {
                summary += " · 仅显示前 \(ArchiveReader.maxEntries) 项"
            }

            headerLabel.textColor = .secondaryLabelColor
            headerLabel.stringValue = summary
        } catch {
            entries = []
            headerLabel.textColor = .systemRed
            headerLabel.stringValue = "无法解析压缩包：\(error.localizedDescription)"
        }

        tableView.reloadData()
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        entries.count
    }

    func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        guard let column = tableColumn, row < entries.count else { return nil }
        let entry = entries[row]

        let cell = NSTableCellView()
        cell.identifier = column.identifier
        cell.toolTip = entry.path

        let field = NSTextField(labelWithString: "")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.lineBreakMode = .byTruncatingMiddle
        field.font = .systemFont(ofSize: 12, weight: entry.isDirectory ? .medium : .regular)
        cell.addSubview(field)
        cell.textField = field

        switch column.identifier.rawValue {
        case "name":
            let iconView = NSImageView()
            iconView.image = fileIcon(for: entry)
            iconView.imageScaling = .scaleProportionallyDown
            iconView.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(iconView)
            cell.imageView = iconView

            NSLayoutConstraint.activate([
                iconView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 16),
                iconView.heightAnchor.constraint(equalToConstant: 16),
                field.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            field.stringValue = entry.path

        case "size":
            field.alignment = .right
            field.textColor = .secondaryLabelColor
            field.stringValue = entry.isDirectory ? "—" : Self.bytes(entry.uncompressedSize)
            constrainTrailing(field, in: cell)

        case "compressed":
            field.alignment = .right
            field.textColor = .secondaryLabelColor
            if let compressed = entry.compressedSize {
                field.stringValue = Self.bytes(compressed)
            } else {
                field.stringValue = "—"
            }
            constrainTrailing(field, in: cell)

        case "date":
            field.textColor = .secondaryLabelColor
            field.stringValue = entry.modified.map(Self.dateFormatter.string(from:)) ?? ""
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

    private func fileIcon(for entry: ArchiveEntry) -> NSImage {
        if entry.isDirectory {
            return NSWorkspace.shared.icon(for: .folder)
        }
        let ext = (entry.path as NSString).pathExtension
        if let type = UTType(filenameExtension: ext) {
            return NSWorkspace.shared.icon(for: type)
        }
        return NSWorkspace.shared.icon(for: .data)
    }

    private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}
