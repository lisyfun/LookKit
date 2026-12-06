import Cocoa
import LookKitPreviewKit

final class PreviewViewController: PreviewHostController {
    override var scope: PreviewScope {
        PreviewScope(allowed: [.folder], fallback: .folder)
    }
}
