import Foundation

/// 一个扩展能够处理的预览类型。
public enum PreviewRoute: String, CaseIterable, Sendable {
    case markdown
    case sourceCode
    case plainText
    case folder
    case archive
    case video
}
