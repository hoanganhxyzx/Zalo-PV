import Foundation

@objc(PVBlocker)
final class PVBlocker:NSObject,NSExtensionRequestHandling {
    func beginRequest(with context:NSExtensionContext) {
        guard let url = Bundle.main.url(forResource:"rules",withExtension:"json"),
              let provider = NSItemProvider(contentsOf:url) else {
            context.cancelRequest(withError:CocoaError(.fileReadNoSuchFile))
            return
        }
        let item = NSExtensionItem()
        item.attachments = [provider]
        context.completeRequest(returningItems:[item])
    }
}
