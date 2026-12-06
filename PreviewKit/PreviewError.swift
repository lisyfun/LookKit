import Foundation

public enum PreviewError: LocalizedError {
    case unsupportedType(String)
    case fileTooLarge
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedType(let ext):
            return "不支持预览 .\(ext) 文件"
        case .fileTooLarge:
            return "文件太大，超过预览上限"
        case .unreadable(let path):
            return "无法读取 \(path)"
        }
    }
}
