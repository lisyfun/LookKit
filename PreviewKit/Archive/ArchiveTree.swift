import Foundation

/// 压缩包条目的树节点。目录可能是显式条目，也可能是文件路径隐含出来的。
final class ArchiveNode {

    let name: String
    let path: String
    let isDirectory: Bool
    var entry: ArchiveEntry?

    private(set) var children: [ArchiveNode] = []

    /// 目录聚合：所有后代文件的数量和大小。
    private(set) var fileCount = 0
    private(set) var directoryCount = 0
    private(set) var totalSize: Int64 = 0
    private(set) var totalCompressed: Int64 = 0
    private(set) var hasAllCompressed = true

    init(name: String, path: String, isDirectory: Bool, entry: ArchiveEntry?) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.entry = entry
    }

    func add(_ child: ArchiveNode) {
        children.append(child)
    }

    func finalize() {
        children.sort { left, right in
            if left.isDirectory != right.isDirectory {
                return left.isDirectory && !right.isDirectory
            }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }

        for child in children {
            child.finalize()
        }

        guard isDirectory else {
            totalSize = entry?.uncompressedSize ?? 0
            totalCompressed = entry?.compressedSize ?? 0
            hasAllCompressed = entry?.compressedSize != nil
            return
        }

        fileCount = 0
        directoryCount = 0
        totalSize = 0
        totalCompressed = 0
        hasAllCompressed = true

        for child in children {
            if child.isDirectory {
                fileCount += child.fileCount
                directoryCount += 1 + child.directoryCount
                totalSize += child.totalSize
                if child.hasAllCompressed {
                    totalCompressed += child.totalCompressed
                } else {
                    hasAllCompressed = false
                }
            } else {
                fileCount += 1
                totalSize += child.totalSize
                if let compressed = child.entry?.compressedSize {
                    totalCompressed += compressed
                } else {
                    hasAllCompressed = false
                }
            }
        }
    }
}

enum ArchiveTree {

    /// 把扁平条目列表还原成目录树，返回顶层节点。
    static func build(from entries: [ArchiveEntry]) -> [ArchiveNode] {
        var directoryNodes: [String: ArchiveNode] = [:]
        var roots: [ArchiveNode] = []

        for entry in entries {
            let components = entry.path
                .split(separator: "/", omittingEmptySubsequences: true)
                .map(String.init)
                .filter { $0 != "." }

            guard !components.isEmpty else { continue }

            var parentPath = ""
            var parent: ArchiveNode?

            for (index, component) in components.enumerated() {
                let isLast = index == components.count - 1
                let currentPath = parentPath.isEmpty ? component : parentPath + "/" + component

                if isLast && !entry.isDirectory {
                    let node = ArchiveNode(
                        name: component,
                        path: currentPath,
                        isDirectory: false,
                        entry: entry
                    )
                    if let parent {
                        parent.add(node)
                    } else {
                        roots.append(node)
                    }
                    break
                }

                if let existing = directoryNodes[currentPath] {
                    if isLast, existing.entry == nil {
                        existing.entry = entry
                    }
                    parent = existing
                    parentPath = currentPath
                    continue
                }

                let node = ArchiveNode(
                    name: component,
                    path: currentPath,
                    isDirectory: true,
                    entry: isLast ? entry : nil
                )
                directoryNodes[currentPath] = node

                if let parent {
                    parent.add(node)
                } else {
                    roots.append(node)
                }

                parent = node
                parentPath = currentPath
            }
        }

        for root in roots {
            root.finalize()
        }
        return roots
    }

    static func counts(in roots: [ArchiveNode]) -> (directories: Int, files: Int) {
        var directories = 0
        var files = 0

        for root in roots {
            if root.isDirectory {
                directories += 1 + root.directoryCount
                files += root.fileCount
            } else {
                files += 1
            }
        }
        return (directories, files)
    }
}
