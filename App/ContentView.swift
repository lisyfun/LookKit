import AppKit
import ServiceManagement
import SwiftUI

struct ContentView: View {
    private let accentTop = Color(red: 0.36, green: 0.58, blue: 1.0)
    private let accentBottom = Color(red: 0.42, green: 0.29, blue: 0.92)

    @State private var launchAtLogin = false
    @State private var launchItemStatus: SMAppService.Status = .notRegistered
    @State private var syncingLaunchItem = false
    @State private var launchItemError: String?
    @State private var showLaunchItemAlert = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
    }

    private var appIcon: NSImage {
        NSImage(named: "AppIcon") ?? NSApp.applicationIconImage
    }

    private var accentGradient: LinearGradient {
        LinearGradient(colors: [accentTop, accentBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 26)
                .padding(.top, 22)
                .padding(.bottom, 18)

            ScrollView {
                VStack(spacing: 14) {
                    formatsCard
                    setupCard
                    diagnosticsCard
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)

            footer
                .padding(.horizontal, 26)
                .padding(.vertical, 13)
        }
        .frame(width: 660, height: 756)
        .background(background)
        .onAppear {
            refreshLaunchItemStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLaunchItemStatus()
        }
        .alert("自动启动", isPresented: $showLaunchItemAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(launchItemError ?? "无法修改登录项。")
        }
    }

    private var background: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [accentTop.opacity(0.16), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 560
            )
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 15) {
            Image(nsImage: appIcon)
                .resizable()
                .frame(width: 62, height: 62)
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)

            VStack(alignment: .leading, spacing: 3) {
                Text("LookKit")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Quick Look 聚合预览")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("v\(version)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.quaternary))
        }
    }

    private var formatsCard: some View {
        Card(title: "支持的格式") {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3),
                spacing: 8
            ) {
                FormatChip(icon: "text.alignleft", title: "Markdown")
                FormatChip(icon: "chevron.left.forwardslash.chevron.right", title: "JSON / 源码")
                FormatChip(icon: "doc.plaintext", title: "纯文本")
                FormatChip(icon: "archivebox", title: "压缩包")
                FormatChip(icon: "play.rectangle", title: "视频")
                FormatChip(icon: "folder", title: "文件夹")
            }
        }
    }

    private var setupCard: some View {
        Card(title: "启用扩展") {
            VStack(alignment: .leading, spacing: 11) {
                StepRow(number: 1, text: "首次使用，在系统设置里开启「快速查看」扩展。")
                StepRow(number: 2, text: "在 Finder 中选中文件，按空格即可预览。")
                StepRow(number: 3, text: "没有反应时，用「重置预览服务」刷新缓存。")
            }

            HStack(spacing: 10) {
                Button {
                    openExtensionSettings()
                } label: {
                    Label("打开扩展设置", systemImage: "gearshape")
                }
                .buttonStyle(.borderedProminent)
                .tint(accentTop)

                Button {
                    makeSamples()
                } label: {
                    Label("生成示例文件", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.bordered)

                Button {
                    resetQuickLook()
                } label: {
                    Label("重置预览服务", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.top, 2)

            Divider()
                .padding(.vertical, 1)

            HStack(spacing: 12) {
                Toggle("", isOn: $launchAtLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: launchAtLogin) { _, enabled in
                        updateLaunchAtLogin(enabled)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text("登录时自动启动")
                        .font(.callout)
                    Text(launchItemHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if launchItemStatus == .requiresApproval {
                    Button("去允许") {
                        openLoginItemSettings()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(accentTop)
                }
            }
        }
    }

    private var diagnosticsCard: some View {
        Card(title: "排查") {
            CommandRow(
                title: "查看已注册的扩展",
                command: "pluginkit -m -p com.apple.quicklook.preview | grep lookkit"
            )
            CommandRow(
                title: "重置预览服务",
                command: "qlmanage -r && qlmanage -r cache && killall Finder"
            )
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Label("扩展独立运行，退出 LookKit 后依然可用。", systemImage: "checkmark.seal")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("退出 LookKit") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
            Text("MIT · v\(version)")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.top, 6)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(height: 1)
        }
    }

    // MARK: - 操作

    private var launchItemHint: String {
        switch launchItemStatus {
        case .enabled:
            return "已加入登录项，登录后会自动启动。"
        case .requiresApproval:
            return "已注册，需要在「系统设置 → 登录项与扩展」中允许。"
        case .notFound:
            return "系统找不到登录项，请把 App 放到「应用程序」后重试。"
        default:
            return "默认关闭；预览扩展本身不依赖 App 常驻。"
        }
    }

    private func refreshLaunchItemStatus() {
        syncingLaunchItem = true
        launchItemStatus = SMAppService.mainApp.status
        launchAtLogin = launchItemStatus == .enabled || launchItemStatus == .requiresApproval
        DispatchQueue.main.async {
            syncingLaunchItem = false
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        guard !syncingLaunchItem else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchItemStatus()
        } catch {
            launchItemError = "无法\(enabled ? "开启" : "关闭")自动启动：\(error.localizedDescription)"
            showLaunchItemAlert = true
            refreshLaunchItemStatus()
        }
    }

    private func openLoginItemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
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
        try? fm.createDirectory(at: folder.appendingPathComponent("Nested"), withIntermediateDirectories: true)

        NSWorkspace.shared.activateFileViewerSelecting([dir])
    }

    private func resetQuickLook() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-c", "qlmanage -r; qlmanage -r cache; killall Finder"]
        try? task.run()
    }
}

// MARK: - 组件

private struct Card<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(title)
                .font(.headline)
            content
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        }
    }
}

private struct FormatChip: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 15)
            Text(title)
                .font(.callout)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct StepRow: View {
    let number: Int
    let text: String

    private var gradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.36, green: 0.58, blue: 1.0),
                Color(red: 0.42, green: 0.29, blue: 0.92)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Text("\(number)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 21, height: 21)
                .background(Circle().fill(gradient))
                .padding(.top, 0.5)
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

private struct CommandRow: View {
    let title: String
    let command: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                        .foregroundStyle(copied ? .green : .secondary)
                }
                .buttonStyle(.borderless)
                .help("复制命令")
            }

            Text(command)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    Color(nsColor: .textBackgroundColor).opacity(0.75),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06))
                }
        }
    }
}

#Preview {
    ContentView()
}
