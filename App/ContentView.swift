import AppKit
import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("LookKit 快速查看")
                        .font(.title2.bold())
                    Text("Markdown · 代码 · 纯文本 · 文件夹")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            GroupBox("启用扩展") {
                VStack(alignment: .leading, spacing: 9) {
                    Label("首次使用，需要在系统设置里手动开启「快速查看」扩展。", systemImage: "1.circle")
                    Label("开启后，在 Finder 中选中文件按空格即可预览。", systemImage: "2.circle")
                    Label("如果没反应，点下面的「重置预览服务」。", systemImage: "3.circle")
                    HStack(spacing: 10) {
                        Button("打开扩展设置") { openExtensionSettings() }
                        Button("生成示例文件") { makeSamples() }
                        Button("重置预览服务") { resetQuickLook() }
                    }
                    .padding(.top, 4)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("命令行排查") {
                VStack(alignment: .leading, spacing: 7) {
                    Text("查看已注册的扩展")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("pluginkit -m -p com.apple.quicklook.preview | grep lookkit")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)

                    Text("重置预览服务")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("qlmanage -r && qlmanage -r cache && killall Finder")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            Text("LookKit MVP 0.1 · MIT")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(24)
        .frame(width: 600)
    }

    private func openExtensionSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.quicklook.preview",
            "x-apple.systempreferences:com.apple.ExtensionsPreferences",
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private func makeSamples() {
        let fm = FileManager.default
        guard let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let dir = base.appendingPathComponent("LookKit/Samples", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let markdown = """
        # LookKit 示例

        这是一个用来测试 **Markdown** 预览的文件。

        ## 支持的内容

        - 标题、段落、列表
        - **粗体**、*斜体*、~~删除线~~、`行内代码`
        - [链接](https://example.com)
        - 引用、分割线、表格
        - 围栏代码块

        > 选中这个文件，按空格看看效果。

        | 格式 | 状态 |
        | --- | --- |
        | Markdown | 已支持 |
        | 源码 | 已支持 |
        | 文件夹 | 已支持 |

        ```swift
        struct Hello {
            let message = "Hello, Quick Look"
        }
        ```

        ---

        最后一行。
        """
        try? markdown.write(
            to: dir.appendingPathComponent("README.md"),
            atomically: true,
            encoding: .utf8
        )

        let swift = """
        import Foundation

        /// 一个用来测试代码高亮的小文件。
        struct Greeter {
            let name: String

            func greet() -> String {
                // 注释应该显示为绿色
                return "Hello, \\(name)! 42"
            }
        }

        let greeter = Greeter(name: "LookKit")
        print(greeter.greet())
        """
        try? swift.write(
            to: dir.appendingPathComponent("Demo.swift"),
            atomically: true,
            encoding: .utf8
        )

        let text = """
        LookKit 纯文本预览
        ==================

        这里是普通文本文件。
        它应该用等宽字体显示，并且可以选中、复制。
        """
        try? text.write(
            to: dir.appendingPathComponent("notes.txt"),
            atomically: true,
            encoding: .utf8
        )

        let folder = dir.appendingPathComponent("SampleFolder", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? "first".write(to: folder.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try? "second".write(to: folder.appendingPathComponent("b.md"), atomically: true, encoding: .utf8)
        try? fm.createDirectory(at: folder.appendingPathComponent("Nested", isDirectory: true), withIntermediateDirectories: true)

        NSWorkspace.shared.activateFileViewerSelecting([dir])
    }

    private func resetQuickLook() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-c", "qlmanage -r; qlmanage -r cache; killall Finder"]
        try? task.run()
    }
}

#Preview {
    ContentView()
}
