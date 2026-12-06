# LookKit

一个最小可运行的 macOS Quick Look 聚合预览 MVP，用来验证「宿主 App + 共享框架 + 多个 appex」这套架构。

## 支持的格式

- Markdown（`.md` / `.markdown` / `.mdx`）
- 源码与纯文本（常见语言，带轻量语法高亮）
- 开发者配置（`.sql` / `.yaml` / `.yml` / `.toml` / `.ini` / `.conf` / `.properties` / `.gradle` / `.graphql` / `.env` / 文本 `.plist` 等）
- JSON（自动缩进美化 + 键 / 值 / 数字 / 字面量着色）
- 文件夹（名称 / 大小 / 修改时间列表）
- 压缩包（文件树，目录可展开，显示原始大小 / 压缩后大小 / 时间）：ZIP / TAR / GZIP / TAR.GZ / TGZ / ZIP.GZ / 7Z / RAR / XZ / BZ2 / ZSTD / ISO / CPIO
- 常见冷门视频（MKV / WebM / AVI）：内置 libavformat 转封装或转码成 MP4 后播放

## 结构

```
LookKit.app
├── Contents/MacOS/LookKit               SwiftUI 宿主 App
├── Contents/Frameworks/
│   └── LookKitPreviewKit.framework
│       └── Versions/A/Frameworks/       内嵌的 ffmpeg libav* 动态库
└── Contents/PlugIns/
    ├── MarkdownPreview.appex            Markdown / 代码 / 纯文本
    ├── FolderPreview.appex              文件夹
    ├── ArchivePreview.appex             压缩包（含 7z / RAR）
    └── VideoPreview.appex               常见视频（MKV / WebM / AVI）
```

- `PreviewKit/PreviewHostController.swift`：所有扩展共用的入口，负责 `QLPreviewingController` 与路由。
- `PreviewKit/Renderers/`：五个渲染器。
- `Extensions/*`：极瘦 appex，只声明自己允许的路由和 `QLSupportedContentTypes`。

## 构建与安装

```sh
brew install xcodegen ffmpeg  # ffmpeg 用于内嵌 libav* 动态库
./Scripts/install.sh
```

脚本会：

1. `xcodegen generate`
2. `xcodebuild` 构建 Debug
3. 把 Homebrew ffmpeg 的 libav* 动态库打包进 `LookKitPreviewKit.framework`，并把加载路径改写成 `@loader_path` 相对路径
4. 用 appex 的 entitlements 重新签名
5. 复制到 `/Applications/LookKit.app`
6. 启动一次 App，让 PluginKit 注册扩展
7. 用 `pluginkit -e use` 启用四个扩展

## 手动启用

如果扩展没有自动启用，打开：

> 系统设置 → 通用 → 登录项与扩展 → 快速查看

勾选 **LookKit 文本预览**、**LookKit 文件夹预览**、**LookKit 压缩包预览** 和 **LookKit 视频预览**。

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
- LookKit 以 `LSUIElement` 辅助应用运行，不占 Dock；启动时窗口会主动到前台。关闭窗口后进程留在后台，可从 Finder 再次打开，或点窗口右下角「退出 LookKit」彻底退出。应用图标由 `App/Assets.xcassets/AppIcon.appiconset` 提供。
- 「登录时自动启动」开关通过 `SMAppService.mainApp` 注册 / 注销登录项，默认关闭；如果系统要求批准，会提示去「登录项与扩展」允许。
- 使用 ad-hoc 签名（`CODE_SIGN_IDENTITY = "-"`），适合本机开发；分发前需要换成 Developer ID 或 App Store 签名。
- Markdown 渲染器是内置的轻量实现，直接生成 `NSAttributedString` 交给 `NSTextView`，不依赖第三方包。**没有用 WKWebView**：Quick Look 扩展沙盒里 WebKit 的 GPU / WebContent 进程会被系统终止，页面加载后是空白。支持标题、段落、列表、任务列表、引用、代码块、表格、分割线和常见行内语法。
- JSON 预览会先校验，再按 2 空格缩进重新排版并线性着色（键、字符串、数字、`true`/`false`/`null`、标点）。格式化是一次扫描，着色也是一次扫描且不复制剩余文本，接近 1 MB 的压缩 JSON 也能在 1 秒内打开，不会因为超长单行或逐条正则匹配卡住。
- Markdown、JSON、源码和纯文本统一使用同一套容器：`textBackgroundColor` 背景、22 / 20 内边距、13 pt 字号基准、2.5 行距，以及 TextKit 2（只排版可见区域，长文本打开更快）；打开时会把光标和滚动位置复位到开头。Markdown 只在这一层之上换成富文本渲染。
- Gradle / Properties / GraphQL / `.env` / `.conf` 等没有系统 UTI 的扩展名由扩展里的 `UTImportedTypeDeclarations` 声明，统一归到 `public.source-code`；`install.sh` 会用 `lsregister` 刷新注册，否则 Quick Look 拿不到这些类型。`.csv` / `.tsv` 仍由系统自带预览接管。
- 文本 `.plist` 直接显示 XML 源码；二进制 plist 只提示暂不支持文本预览。
- `.txt` 这类系统自带预览的格式，macOS 可能优先使用内置预览而不是第三方扩展；`.md`、源码文件和文件夹会走本扩展（Debug 构建可通过扩展容器里的 `lookkit-last-preview.txt` 确认）。
- 压缩包以文件树展示，目录节点汇总子项数量与大小，可展开 / 折叠；文件较多时默认折叠，避免一次性展开卡顿。ZIP / TAR 由内置实现读取，gzip 通过系统自带的 zlib（`-lz`）解压，其余格式走 macOS 自带的 libarchive（与 `bsdtar` 同源）。libarchive 拿不到逐条压缩后大小，这类格式「压缩后」列显示为 `—`。
- gzip 解压上限为 256 MB，超过会提示文件过大，避免预览扩展占用过多内存。
- 加密压缩包不会解密：libarchive 读不到条目时会提示无法预览。
- 视频预览：macOS 自带 Quick Look 已经接管 AVFoundation 能解码的 MP4/MOV，第三方扩展无法抢占，也不应抢占；本扩展只处理常见的系统不认的格式 `.mkv` / `.webm` / `.avi`。流程分三级：
  1. **直接播放**：AVFoundation 能读的（少数 MKV 里的 H.264/AAC）直接播。
  2. **无损转封装**：用内嵌的 libavformat 把视频流直接装进 MP4（`+faststart`，最多 10 分钟），H.264 / HEVC / MPEG-4 这类 AVFoundation 能解的编码走这一级，速度快、几乎不占 CPU。
  3. **分片转码**：转封装失败或结果仍不可播时（VP9、AV1、Xvid 等），解码后重新编码为 H.264 + AAC，按 2 秒切段，**转好一段就播一段**，边转边播；优先用 VideoToolbox 硬件编码。
- 转码是有损的，只处理前 2 分钟；分片播放可以让你在 1～2 秒内开始看，而不是等整个视频转完。
- 转码阶段的进度条是按整段视频时长画的（时长用 libavformat 直接读容器，AVFoundation 对 MKV / WebM / AVI 常常给不出 duration）；这时拖动只能跳到已经转好的部分，全部分片转完后会自动换成完整时间轴，播放位置保持不变。
- Quick Look 扩展受 App Sandbox 限制，**不能 `exec` 任何外部或内置的辅助二进制**（`ffmpeg` CLI 即使拷进 appex 也返回 `isExecutableFile == false`），所以 ffmpeg 必须以动态库形式链接进共享框架；这也是 `Scripts/bundle-ffmpeg.sh` 存在的原因。
- 内嵌的 ffmpeg 动态库来自 Homebrew，本机是 ffmpeg 9.1（针对 macOS 27 构建）。工程 deployment target 是 macOS 15.6，在更低系统上运行时这些 .dylib 可能无法加载，届时需要用对应系统构建的 ffmpeg 重新打包。
- 同一 UTI 同时被多个扩展声明时（例如 Unfold 也声明了 `.md` / `.mkv`），系统只会选一个。需要到「系统设置 → 通用 → 登录项与扩展 → 快速查看」里停用另一个。
- 许可证：MIT。
