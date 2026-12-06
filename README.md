# LookKit

一个最小可运行的 macOS Quick Look 聚合预览 MVP，用来验证「宿主 App + 共享框架 + 多个 appex」这套架构。

## 支持的格式

- Markdown（`.md` / `.markdown` / `.mdx`）
- 源码与纯文本（常见语言，带轻量语法高亮）
- 文件夹（名称 / 大小 / 修改时间列表）
- 压缩包（ZIP / TAR / GZIP / TAR.GZ / TGZ / ZIP.GZ / 7Z / RAR / XZ / BZ2 / ZSTD / ISO / CPIO，列出条目、原始大小、压缩后大小）

## 结构

```
LookKit.app
├── Contents/MacOS/LookKit               SwiftUI 宿主 App
├── Contents/Frameworks/LookKitPreviewKit.framework
└── Contents/PlugIns/
    ├── MarkdownPreview.appex            Markdown / 代码 / 纯文本
    ├── FolderPreview.appex              文件夹
    └── ArchivePreview.appex             压缩包（含 7z / RAR）
```

- `PreviewKit/PreviewHostController.swift`：所有扩展共用的入口，负责 `QLPreviewingController` 与路由。
- `PreviewKit/Renderers/`：四个渲染器。
- `Extensions/*`：极瘦 appex，只声明自己允许的路由和 `QLSupportedContentTypes`。

## 构建与安装

```sh
brew install xcodegen        # 只需要一次
./Scripts/install.sh
```

脚本会：

1. `xcodegen generate`
2. `xcodebuild` 构建 Debug
3. 复制到 `/Applications/LookKit.app`
4. 启动一次 App，让 PluginKit 注册扩展
5. 用 `pluginkit -e use` 启用三个扩展

## 手动启用

如果扩展没有自动启用，打开：

> 系统设置 → 通用 → 登录项与扩展 → 快速查看

勾选 **LookKit 文本预览**、**LookKit 文件夹预览** 和 **LookKit 压缩包预览**。

## 验证

```sh
pluginkit -m -p com.apple.quicklook.preview | grep lookkit
qlmanage -r
qlmanage -r cache
killall Finder
```

然后在 Finder 里选中任意 `.md` 或文件夹按空格。

App 里点「生成示例文件」会在 `~/Library/Application Support/LookKit/Samples` 生成测试文件并打开 Finder。

## 说明

- 最低系统：macOS 15.6。
- 使用 ad-hoc 签名（`CODE_SIGN_IDENTITY = "-"`），适合本机开发；分发前需要换成 Developer ID 或 App Store 签名。
- Markdown 渲染器是内置的轻量实现，不依赖第三方包；生产版建议换成 markdown-it / swift-markdown + highlight.js。
- `.txt` 这类系统自带预览的格式，macOS 可能优先使用内置预览而不是第三方扩展；`.md`、源码文件和文件夹会走本扩展（Debug 构建可通过扩展容器里的 `lookkit-last-preview.txt` 确认）。
- 压缩包支持 ZIP、TAR，以及 gzip 系列：`.gz` 单文件、`.tar.gz` / `.tgz`、`.zip.gz`。gzip 通过系统自带的 zlib（`-lz`）解压，解压后自动判断内层是 TAR、ZIP 还是普通文件。
- 7Z、RAR（含 RAR5）、XZ、BZIP2、ZSTD、ISO、CPIO 通过 macOS 自带的 libarchive（与 `bsdtar` 同源）读取，不需要额外依赖。这些格式拿不到逐条压缩后大小，所以「压缩后」列显示为 `—`。
- gzip 解压上限为 256 MB，超过会提示文件过大，避免预览扩展占用过多内存。
- 加密压缩包不会解密：libarchive 读不到条目时会提示无法预览。
- 视频预览暂未做：macOS 自带 Quick Look 已经接管 AVFoundation 能解码的 MP4/MOV，第三方扩展无法抢占；MKV / WebM 等格式需要自带 FFmpeg 才能解码，体积和许可成本较高，留待后续。
- 同一 UTI 同时被多个扩展声明时（例如 Unfold 也声明了 `.md`），系统只会选一个。需要到「系统设置 → 通用 → 登录项与扩展 → 快速查看」里停用另一个。
- 许可证：MIT。
