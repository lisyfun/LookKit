import Foundation

/// 具体渲染器统一实现的内部协议。
protocol PreviewContentController: AnyObject {
    func prepare(url: URL) throws
}

/// 需要异步准备的渲染器（例如调用 ffmpeg 转码的视频）。
protocol DeferredPreviewContentController: AnyObject {
    func prepare(url: URL, completion: @escaping (Error?) -> Void)
}
