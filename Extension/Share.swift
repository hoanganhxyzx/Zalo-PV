import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import AVFoundation

@objc(PVShareController)
final class PVShareController: UIViewController {
    private let inbox = Incoming()
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let root = Workspace(inbox:inbox) { [weak self] in
            self?.inbox.clear()
            self?.extensionContext?.completeRequest(returningItems:nil)
        }.environmentObject(Store()).environment(\.locale,Locale(identifier:"vi_VN")).tint(brand)
        let host = UIHostingController(rootView:root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent:self)
        inbox.read(items)
    }
}

struct Draft:Identifiable {
    let id = UUID()
    var text = ""
    var image:Data?
    var audio:Data?
}

@MainActor final class Incoming:ObservableObject {
    @Published var draft = Draft()
    @Published var file:OriginalFile?
    @Published var busy = false
    @Published var warning = ""
    private var closed = false
    func clear() {
        closed = true
        if let file { try? FileManager.default.removeItem(at:file.file.deletingLastPathComponent()) }
    }
    func read(_ items:[NSExtensionItem]) {
        let providers = items.flatMap { $0.attachments ?? [] }
        let caption = items.compactMap { $0.attributedContentText?.string }.joined(separator:"\n")
        draft.text = String(caption.prefix(100000))
        if let p = providers.first(where:{ p in p.registeredTypeIdentifiers.contains { id in
            guard let t = UTType(id) else {return false}
            return t.conforms(to:.image) || t.conforms(to:.movie) || t.conforms(to:.audio)
        }}), let id = p.registeredTypeIdentifiers.first(where:{ id in
            guard let t = UTType(id) else {return false}
            return t.conforms(to:.image) || t.conforms(to:.movie) || t.conforms(to:.audio)
        }), let type = UTType(id) {
            busy = true
            p.loadFileRepresentation(forTypeIdentifier:id) { [weak self] url,_ in
                do {
                    guard let url else {throw MediaFailure.invalid}
                    var name = url.lastPathComponent
                    if url.pathExtension.isEmpty, let ext = type.preferredFilenameExtension { name += "." + ext }
                    let copy = try OriginalFile.prepare(url,name:name)
                    var seed = Draft(text:String(caption.prefix(100000)))
                    var note = ""
                    if type.conforms(to:.image) {
                        let opts = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                    kCGImageSourceCreateThumbnailWithTransform:true,
                                    kCGImageSourceThumbnailMaxPixelSize:1024] as CFDictionary
                        if let src = CGImageSourceCreateWithURL(copy.file as CFURL,nil),
                           let thumb = CGImageSourceCreateThumbnailAtIndex(src,0,opts) {
                            seed.image = UIImage(cgImage:thumb).jpegData(compressionQuality:0.85)
                        } else { note = "Chưa tạo được ảnh xem trước. Bạn vẫn có thể xuất tệp." }
                    } else if type.conforms(to:.audio) {
                        if copy.count <= 15*1024*1024, (try? AVAudioPlayer(contentsOf:copy.file)) != nil {
                            seed.audio = try? Data(contentsOf:copy.file)
                        } else { note = "Chỉ lưu vào sổ được âm thanh iPhone phát được, tối đa 15 MB." }
                    } else { note = "Xuất video ra Tệp. Sổ chỉ lưu ghi chú và tên video." }
                    if seed.image == nil && seed.text.clean.isEmpty { seed.text = copy.file.lastPathComponent }
                    let ready = seed, message = note
                    Task { @MainActor [weak self] in
                        guard let self, !self.closed else {
                            try? FileManager.default.removeItem(at:copy.file.deletingLastPathComponent())
                            return
                        }
                        self.file = copy
                        self.draft = ready
                        self.warning = message
                        self.busy = false
                    }
                } catch {
                    Task { @MainActor in self?.warning = error.localizedDescription; self?.busy = false }
                }
            }
        } else if let p = providers.first(where:{$0.canLoadObject(ofClass:NSURL.self)}) {
            busy = true
            p.loadObject(ofClass:NSURL.self) { [weak self] obj,_ in
                let link = (obj as? URL).flatMap { ["http","https"].contains($0.scheme?.lowercased() ?? "") ? $0.absoluteString : nil }
                Task { @MainActor in
                    if let link {
                        if self?.draft.text.contains(link) == false {
                            self?.draft.text = [String(caption.prefix(100000)),link].filter{!$0.isEmpty}.joined(separator:"\n")
                        }
                        self?.warning = "Bạn đang chia sẻ liên kết. Để lưu ảnh hoặc video, hãy chia sẻ chính tệp đó."
                    } else { self?.warning = "Hãy chọn một ảnh, video, bản ghi hoặc đoạn văn bản." }
                    self?.busy = false
                }
            }
        } else if let p = providers.first(where:{$0.canLoadObject(ofClass:NSString.self)}) {
            busy = true
            p.loadObject(ofClass:NSString.self) { [weak self] obj,_ in
                let text = (obj as? String) ?? caption
                Task { @MainActor in
                    self?.draft.text = String(text.prefix(100000))
                    if text.count > 100000 { self?.warning = "Chỉ lấy 100.000 ký tự đầu tiên." }
                    self?.busy = false
                }
            }
        } else if caption.isEmpty {
            warning = "Chưa có nội dung phù hợp. Bạn có thể nhập tin bằng tay."
        }
    }
}

struct SaveCopy:UIViewControllerRepresentable {
    let url:URL
    func makeUIViewController(context:Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting:[url],asCopy:true)
    }
    func updateUIViewController(_ controller:UIDocumentPickerViewController,context:Context) {}
}

struct Workspace:View {
    @ObservedObject var inbox:Incoming
    @EnvironmentObject var s:Store
    let finish:()->Void
    @State private var editing:Draft?
    @State private var exporting:OriginalFile?
    var body: some View {
        VStack(spacing:0) {
            HStack {
                PVBadge()
                Spacer()
                Button("Đóng",action:finish).font(.headline)
            }.padding(.horizontal).padding(.vertical,10)
            Divider()
            if s.locked {
                Spacer()
                Button("Mở khóa sổ") { s.authenticate { s.locked = false } }
                Spacer()
            } else {
                TabView {
                    NavigationStack { receive }.tabItem { Label("Tiếp nhận",systemImage:"tray.and.arrow.down.fill") }
                    NavigationStack { Customers() }.tabItem { Label("Khách",systemImage:"person.2.fill") }
                    NavigationStack { Archive() }.tabItem { Label("Kho tin",systemImage:"archivebox.fill") }
                    NavigationStack { Sales() }.tabItem { Label("Đơn hàng",systemImage:"bag.fill") }
                }.sheet(item:$s.route) { r in
                    NavigationStack {
                        switch r {
                        case .client(let c): ClientForm(item:c)
                        case .message(let id): MessageForm(client:id)
                        case .order(let o): OrderForm(order:o)
                        case .reply(let t): ReplyForm(reply:t)
                        case .backup: BackupView()
                        case .audio: EmptyView()
                        }
                    }.modifier(Alerts())
                }
                .sheet(item:$editing) { d in
                    NavigationStack { MessageForm(client:nil,text:d.text,image:d.image,audio:d.audio) }.modifier(Alerts())
                }
                .sheet(item:$exporting) { item in SaveCopy(url:item.file) }
            }
        }.modifier(Alerts()).privacySensitive()
    }
    var receive:some View {
        List {
            Section {
                if inbox.busy { ProgressView("Đang nhận nội dung…") }
                if let pic = inbox.draft.image, let image = UIImage(data:pic) {
                    Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:175).frame(maxWidth:.infinity)
                }
                if !inbox.draft.text.isEmpty { Text(inbox.draft.text).lineLimit(6).textSelection(.enabled) }
                if let file = inbox.file {
                    Button { exporting = file } label: {
                        Label("Xuất ra Tệp · " + ByteCountFormatter.string(fromByteCount:Int64(file.count),countStyle:.file),systemImage:"square.and.arrow.down")
                    }
                    Text("Giữ nguyên dữ liệu ứng dụng gửi sang. Ảnh trong sổ được thu nhỏ.").font(.caption).foregroundStyle(.secondary)
                }
                if !inbox.warning.isEmpty { Text(inbox.warning).font(.footnote).foregroundStyle(.secondary) }
                Button { editing = inbox.draft } label: {
                    Label("Lưu vào hồ sơ",systemImage:"person.crop.circle.badge.plus").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large).disabled(inbox.busy || s.readOnly)
            } header:{ Text("Nội dung vừa chia sẻ") }
              footer:{ Text("Chỉ lưu khi bạn xác nhận. Kho tin giữ những bản bạn đã lưu trước khi bị thu hồi.") }
            Section("Trả lời khách") {
                if !inbox.busy, inbox.file == nil, let reply = Reply.suggestions(inbox.draft.text,in:s.book.replies).first {
                    AnswerCard(reply:reply)
                }
                NavigationLink { QuickReply(text:inbox.file == nil ? inbox.draft.text : "") } label:{
                    Label("Tự soạn trả lời",systemImage:"text.bubble.fill")
                }
            }
            if pvShared == nil {
                Section {
                    Text("Bản ký này chưa có App Group, nên tin lưu ở đây nằm riêng trong phần chia sẻ, chưa hiện trong app PV Sổ khách.").font(.footnote).foregroundStyle(.orange)
                }
            }
            Section("Sổ khách trên iPhone") {
                NavigationLink { Replies(client:nil) } label: { Label("Mẫu trả lời",systemImage:"text.bubble") }
                Button { s.route = .backup } label: { Label("Sao lưu và bàn giao",systemImage:"lock.doc") }
                Toggle("Khóa sổ khi mở",isOn:Binding(get:{pvDefaults.bool(forKey:"protect")},set:{ enabled in
                    s.authenticate { pvDefaults.set(enabled,forKey:"protect"); s.objectWillChange.send() }
                }))
            }
        }.navigationTitle("Tiếp nhận").navigationBarTitleDisplayMode(.inline)
    }
}
