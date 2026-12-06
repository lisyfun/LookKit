import AppKit

final class FolderPreviewController: NSViewController, PreviewContentController,
                                     NSTableViewDataSource, NSTableViewDelegate {

    private struct Entry {
        let url: URL
        let name: String
        let isDirectory: Bool
        let size: Int64?
        let modified: Date?
    }

    private var entries: [Entry] = []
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
        nameColumn.minWidth = 180
        nameColumn.width = 340

        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "大小"
        sizeColumn.minWidth = 70
        sizeColumn.width = 90
        sizeColumn.maxWidth = 120

        let dateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
        dateColumn.title = "修改时间"
        dateColumn.minWidth = 130
        dateColumn.width = 160

        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(sizeColumn)
        tableView.addTableColumn(dateColumn)
        tableView.headerView = NSTableHeaderView()
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 22
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(openSelected)
    }

    func prepare(url: URL) throws {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .fileSizeKey, .contentModificationDateKey
        ]

        do {
            let urls = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            )

            entries = urls.prefix(1000).compactMap { child -> Entry? in
                let values = try? child.resourceValues(forKeys: keys)
                return Entry(
                    url: child,
                    name: child.lastPathComponent,
                    isDirectory: values?.isDirectory ?? false,
                    size: values?.fileSize.map(Int64.init),
                    modified: values?.contentModificationDate
                )
            }
            entries.sort { left, right in
                if left.isDirectory != right.isDirectory {
                    return left.isDirectory && !right.isDirectory
                }
                return left.name.localizedStandardCompare(right.name) == .orderedAscending
            }

            headerLabel.textColor = .secondaryLabelColor
            headerLabel.stringValue = entries.isEmpty
                ? "空文件夹 · \(url.path)"
                : "\(entries.count) 项 · \(url.path)"
        } catch {
            entries = []
            headerLabel.textColor = .systemRed
            headerLabel.stringValue = "无法读取文件夹：\(error.localizedDescription)"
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
        cell.toolTip = entry.url.path

        let field = NSTextField(labelWithString: "")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.lineBreakMode = .byTruncatingMiddle
        field.font = .systemFont(ofSize: 12, weight: entry.isDirectory ? .medium : .regular)
        cell.addSubview(field)
        cell.textField = field

        switch column.identifier.rawValue {
        case "name":
            let icon = NSImageView()
            icon.image = NSWorkspace.shared.icon(forFile: entry.url.path)
            icon.imageScaling = .scaleProportionallyDown
            icon.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(icon)
            cell.imageView = icon

            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16),
                field.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            field.stringValue = entry.name

        case "size":
            field.alignment = .right
            field.textColor = .secondaryLabelColor
            field.stringValue = entry.isDirectory
                ? "—"
                : ByteCountFormatter.string(fromByteCount: entry.size ?? 0, countStyle: .file)
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])

        case "date":
            field.textColor = .secondaryLabelColor
            field.stringValue = entry.modified.map(Self.dateFormatter.string(from:)) ?? ""
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])

        default:
            break
        }

        return cell
    }

    @objc private func openSelected() {
        let row = tableView.clickedRow
        guard row >= 0, row < entries.count else { return }
        NSWorkspace.shared.open(entries[row].url)
    }
}
