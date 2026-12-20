import SwiftUI
import WebKit

@main struct Preview:App {
    @StateObject private var inbox = Incoming()
    @StateObject private var store = Store()
    var body:some Scene {
        WindowGroup {
            Workspace(inbox:inbox,finish:{})
                .environmentObject(store).environment(\.locale,Locale(identifier:"vi_VN")).tint(brand)
                .task {
                    let item = NSExtensionItem()
                    item.attachments = [NSItemProvider(object:"Shop ơi, mẫu này còn màu xanh không ạ?" as NSString)]
                    inbox.read([item])
                    do {
                        let url = Bundle.main.url(forResource:"rules",withExtension:"json")!
                        let rules = try String(contentsOf:url,encoding:.utf8)
                        _ = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"PV",encodedContentRuleList:rules)
                        for _ in 0..<100 where inbox.busy { try await Task.sleep(nanoseconds:50000000) }
                        guard inbox.draft.text.contains("màu xanh") else { fatalError("Share text failed") }
                        try Data("PASS".utf8).write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("verified"))
                    } catch { fatalError(error.localizedDescription) }
                }
        }
    }
}
