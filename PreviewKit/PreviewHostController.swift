import AppKit
import Foundation
import QuickLookUI
import UniformTypeIdentifiers

/// 所有 Quick Look appex 共用的宿主控制器。
/// 子类只需要覆盖 `scope`，系统负责实例化 principal class。
open class PreviewHostController: NSViewController, QLPreviewingController {

    open var scope: PreviewScope {
        PreviewScope(allowed: Set(PreviewRoute.allCases), fallback: .plainText)
    }

    private var currentChild: NSViewController?

    open override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 720, height: 520))
        container.wantsLayer = true
        view = container
    }

    public func preparePreviewOfFile(
        at url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        #if DEBUG
        markPreviewActivity("enter: \(url.path)")
        NSLog("LookKit preview enter: %@", url.path)
        #endif
        do {
            let route = try resolveRoute(for: url)
            #if DEBUG
            markPreviewActivity("route: \(route.rawValue)")
            NSLog("LookKit preview route: %@", route.rawValue)
            #endif
            let controller = makeController(for: route)
            install(controller)

            if let deferred = controller as? DeferredPreviewContentController {
                deferred.prepare(url: url) { error in
                    #if DEBUG
                    if let error {
                        self.markPreviewActivity("error: \(error.localizedDescription)")
                    } else {
                        self.markPreviewActivity("rendered: \(route.rawValue)")
                    }
                    #endif
                    completionHandler(error)
                }
            } else if let content = controller as? PreviewContentController {
                try content.prepare(url: url)
                #if DEBUG
                markPreviewActivity("rendered: \(route.rawValue)")
                #endif
                completionHandler(nil)
            } else {
                completionHandler(nil)
            }
        } catch {
            #if DEBUG
            markPreviewActivity("error: \(error.localizedDescription)")
            NSLog("LookKit preview error: %@", String(describing: error))
            #endif
            completionHandler(error)
        }
    }

    #if DEBUG
    /// MVP 调试用：把最近一次预览写进扩展自己的容器。
    private func markPreviewActivity(_ message: String) {
        guard let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? message.write(
            to: directory.appendingPathComponent("lookkit-last-preview.txt"),
            atomically: true,
            encoding: .utf8
        )
    }
    #endif

    // MARK: - Routing

    private static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz",
        "7z", "rar", "xz", "bz2", "zst", "iso", "cpio", "lzma", "lz4"
    ]

    /// 只处理系统不认识的常见格式。AVFoundation / 系统预览能接管的 MP4、MOV、MKV、WebM 都交给系统。
    private static let videoExtensions: Set<String> = [
        "avi"
    ]

    private static let markdownExtensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "mkdn", "mdx"
    ]

    private static let sourceExtensions: Set<String> = [
        "swift", "m", "mm", "h", "c", "cc", "cpp", "cxx", "hpp", "hh",
        "py", "pyw", "rb", "php", "pl", "pm", "lua", "r", "jl",
        "js", "jsx", "mjs", "cjs", "ts", "tsx", "vue", "svelte", "astro",
        "go", "rs", "java", "kt", "kts", "scala", "cs", "fs",
        "sh", "bash", "zsh", "fish", "csh", "ksh", "tcsh",
        "json", "jsonc", "json5", "jsonl", "yaml", "yml", "toml",
        "xml", "plist", "html", "htm", "xhtml", "css", "scss", "sass", "less",
        "sql", "graphql", "gql", "proto", "diff", "patch",
        "cmake", "mk", "make", "gradle", "dockerfile", "tf", "hcl", "nix",
        "tex", "bib", "lhs", "ex", "exs", "erl", "hrl", "hs",
        "clj", "cljs", "edn", "vim", "asm", "s", "v", "sv", "vhd", "vhdl",
        "ps1", "psm1", "bat", "cmd", "ini", "conf", "cfg", "properties",
        "log", "csv", "tsv", "env"
    ]

    private func resolveRoute(for url: URL) throws -> PreviewRoute {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            return try checked(.folder)
        }

        let ext = url.pathExtension.lowercased()
        let type = UTType(filenameExtension: ext)

        if Self.videoExtensions.contains(ext) || conforms(type, to: "public.avi") {
            return try checked(.video)
        }
        if Self.archiveExtensions.contains(ext)
            || conforms(type, to: "public.zip-archive")
            || conforms(type, to: "public.tar-archive")
            || conforms(type, to: "org.gnu.gnu-zip-archive")
            || conforms(type, to: "org.gnu.gnu-zip-tar-archive")
            || conforms(type, to: "org.7-zip.7-zip-archive")
            || conforms(type, to: "com.rarlab.rar-archive")
            || conforms(type, to: "org.tukaani.xz-archive")
            || conforms(type, to: "public.bzip2-archive")
            || conforms(type, to: "com.facebook.zstandard-archive")
            || conforms(type, to: "public.iso-image")
            || conforms(type, to: "public.cpio-archive") {
            return try checked(.archive)
        }
        if Self.markdownExtensions.contains(ext) || conforms(type, to: "public.markdown") {
            return try checked(.markdown)
        }
        if Self.sourceExtensions.contains(ext) || conforms(type, to: "public.source-code") {
            return try checked(.sourceCode)
        }
        if conforms(type, to: "public.plain-text") || conforms(type, to: "public.text") {
            return try checked(.plainText)
        }
        return try checked(.plainText)
    }

    private func conforms(_ type: UTType?, to identifier: String) -> Bool {
        guard let type, let target = UTType(identifier) else { return false }
        return type.conforms(to: target)
    }

    private func checked(_ route: PreviewRoute) throws -> PreviewRoute {
        guard scope.allowed.contains(route) else {
            return scope.fallback
        }
        return route
    }

    private func makeController(for route: PreviewRoute) -> NSViewController {
        switch route {
        case .markdown:
            return MarkdownPreviewController()
        case .sourceCode:
            return SourceCodePreviewController()
        case .plainText:
            return TextPreviewController()
        case .folder:
            return FolderPreviewController()
        case .archive:
            return ArchivePreviewController()
        case .video:
            return VideoPreviewController()
        }
    }

    // MARK: - View hierarchy

    private func install(_ controller: NSViewController) {
        currentChild?.view.removeFromSuperview()
        currentChild?.removeFromParent()

        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        currentChild = controller
    }
}
