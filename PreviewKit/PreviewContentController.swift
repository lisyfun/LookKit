import Foundation

/// 具体渲染器统一实现的内部协议。
protocol PreviewContentController: AnyObject {
    func prepare(url: URL) throws
}
