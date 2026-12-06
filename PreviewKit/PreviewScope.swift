import Foundation

/// 每个 appex 只允许自己的路由集合，避免一个扩展声明所有格式。
public struct PreviewScope: Sendable {
    public let allowed: Set<PreviewRoute>
    public let fallback: PreviewRoute

    public init(allowed: Set<PreviewRoute>, fallback: PreviewRoute) {
        self.allowed = allowed
        self.fallback = fallback
    }
}
