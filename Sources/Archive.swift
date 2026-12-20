import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

struct Archive: View {
    @EnvironmentObject var s:Store
    @State var query = ""
    @State var filter = "Tất cả"
    var results:[Message] {
        s.book.messages.filter { m in
            let wanted = filter == "Thùng rác" ? m.trashed : (!m.trashed && (filter == "Tất cả" || filter == m.flag.rawValue))
            return wanted && (m.text.finds(query) || (s.book.customer(m.client)?.name ?? "").finds(query))
        }
    }
    var body: some View {
        List {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(["Tất cả"]+Flag.allCases.map(\.rawValue)+["Thùng rác"],id:\.self) { t in
                        Button(t) {filter = t}.font(.subheadline.weight(.medium)).padding(.vertical,9).padding(.horizontal,13)
                            .foregroundColor(filter == t ? .white : .primary)
                            .background(filter == t ? brand : Color(uiColor:.secondarySystemGroupedBackground),in:Capsule())
                    }
                }.buttonStyle(.plain)
            }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            Section {
                if results.isEmpty { Text("Chưa có tin phù hợp.").foregroundStyle(.secondary) }
                ForEach(results) { m in MessageRow(message:m) }
            } footer: {
                Text("Chỉ xem lại được nội dung bạn đã lưu. Dùng nút ••• để đánh dấu tin đã thu hồi hoặc đã xóa trên Zalo. Các thay đổi chỉ áp dụng trong sổ này.")
            }
        }.navigationTitle("Kho tin").searchable(text:$query,prompt:"Tên khách hoặc nội dung")
        .toolbar { Button { s.route = .message(nil) } label: { Image(systemName:"plus") } }
    }
}
struct MessageRow: View {
    @EnvironmentObject var s:Store
    @Environment(\.scenePhase) var phase
    let message: Message
    @State private var shown = false
    @State private var deleting = false
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                VStack(alignment:.leading,spacing:3) {
                    Text(s.book.customer(message.client)?.name ?? "").font(.headline)
                    Text(message.date.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(message.trashed ? "Thùng rác" : message.flag.rawValue).font(.caption.weight(.medium)).foregroundColor(message.hidden ? .orange : mint)
                Menu {
                    if !message.trashed {
                        ForEach(Flag.allCases,id:\.self) { flag in
                            Button(flag == .saved ? "Bỏ đánh dấu" : "Đánh dấu " + flag.rawValue.lowercased()) { change { $0.flag = flag } }
                        }
                        Button("Chuyển vào thùng rác",role:.destructive) { change { $0.trashed = true } }
                    } else {
                        Button("Khôi phục vào hồ sơ") { change { $0.trashed = false } }
                        Button("Xóa vĩnh viễn",role:.destructive) { deleting = true }
                    }
                } label:{ Image(systemName:"ellipsis.circle").font(.title3).padding(4) }
            }
            if !message.hidden || shown {
                if !message.text.isEmpty { Text(message.text).textSelection(.enabled) }
                if let bytes = message.audio { Playback(data:bytes) }
                if let bytes = message.image,let pic = UIImage(data:bytes) {
                    Image(uiImage:pic).resizable().scaledToFit().frame(maxHeight:320).clipShape(RoundedRectangle(cornerRadius:12))
                }
            }
            if message.hidden {
                Button { shown.toggle() } label: {
                    Label(shown ? "Ẩn nội dung" : "Hiện lại bản đã lưu",systemImage:shown ? "eye.slash" : "eye")
                }.buttonStyle(.borderless).font(.subheadline.weight(.semibold))
            }
        }.padding(.vertical,6).onDisappear { shown = false }
        .onChange(of:phase) { if $0 != .active { shown = false } }
        .confirmationDialog("Xóa bản đã lưu khỏi thiết bị?",isPresented:$deleting,titleVisibility:.visible) {
            Button("Xóa vĩnh viễn",role:.destructive) { s.update { $0.messages.removeAll{$0.id == message.id} } }
        }
    }
    func change(_ action:(inout Message)->Void) {
        shown = false
        s.update { book in
            if let i = book.messages.firstIndex(where:{$0.id == message.id}) { action(&book.messages[i]) }
        }
    }
}
struct MessageForm: View {
    @EnvironmentObject var s:Store
    @Environment(\.dismiss) var dismiss
    @State var client:UUID?
    @State var name = ""
    @State var text = ""
    @State var channel = Channel.personal
    @State var flag = Flag.saved
    @State var date = Date()
    @State var picker:PhotosPickerItem?
    @State var image:Data?
    var audio:Data? = nil
    @State var permission = false
    @State var busy = false
    @State var importing = false
    var body: some View {
        Form {
            Assignee(client:$client,name:$name,channel:$channel)
            Section {
                TextField("Dán nội dung được phép lưu",text:$text,axis:.vertical).lineLimit(4...14)
                HStack {
                    PasteButton(payloadType:String.self) { values in text += values.joined(separator:"\n") }
                    Spacer()
                    Button("Tệp TXT") { importing = true }.buttonStyle(.borderless)
                }
                if let image,let photo = UIImage(data:image) {
                    Image(uiImage:photo).resizable().scaledToFit().frame(maxHeight:155)
                    Button("Gỡ ảnh",role:.destructive){self.image = nil; picker = nil}
                } else {
                    PhotosPicker(selection:$picker,matching:.images){ Label("Thêm ảnh",systemImage:"photo") }.disabled(busy)
                }
                if let audio {
                    Playback(data:audio)
                    Toggle("Các bên đã đồng ý cho lưu bản ghi này",isOn:$permission)
                }
                if busy { ProgressView() }
            } header:{Text("Bản lưu riêng")} footer:{Text("Lưu trước khi tin bị xóa hoặc thu hồi. Ảnh được thu nhỏ để lưu trong sổ.")}
            Section {
                Picker("Trạng thái",selection:$flag) { ForEach(Flag.allCases,id:\.self) {Text($0.rawValue).tag($0)} }
                DatePicker("Nhận lúc",selection:$date,in:...Date())
            }
        }.navigationTitle("Lưu tin nhắn").navigationBarTitleDisplayMode(.inline)
        .toolbar { FormBar(enabled:!busy && (audio == nil || permission) && (client != nil || !name.clean.isEmpty) && (image != nil || !text.clean.isEmpty)) {
            let c = Client(name:name.clean,channel:channel)
            if s.update({ book in
                if client == nil { book.put(c) }
                book.add(Message(client:client ?? c.id,text:text.clean,image:image,audio:audio,date:date,flag:flag))
            }) { dismiss() }
        }}
        .fileImporter(isPresented:$importing,allowedContentTypes:[.plainText]) { result in
            do {
                let bytes = try loadFile(result.get(),limit:1048576)
                guard let content = String(data:bytes,encoding:.utf8) else {throw StoreError.malformed}
                text += content
            } catch { s.error = error.localizedDescription }
        }
        .onChange(of:picker) { item in
            guard let item else { return }
            busy = true
            Task {
                defer { busy = false }
                do {
                    guard let data = try await item.loadTransferable(type:Data.self),
                          let src = CGImageSourceCreateWithData(data as CFData,nil),
                          let cg = CGImageSourceCreateThumbnailAtIndex(src,0,[
                            kCGImageSourceCreateThumbnailFromImageAlways:true,
                            kCGImageSourceCreateThumbnailWithTransform:true,
                            kCGImageSourceThumbnailMaxPixelSize:1600] as CFDictionary),
                          let jpg = UIImage(cgImage:cg).jpegData(compressionQuality:0.82),jpg.count<=5242880
                    else {throw StoreError.malformed}
                    image = jpg
                } catch { s.error = error.localizedDescription; picker = nil }
            }
        }
    }
}
func loadFile(_ url:URL,limit:Int) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped {url.stopAccessingSecurityScopedResource()} }
    if try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0 > limit {throw StoreError.limit}
    let data = try Data(contentsOf:url)
    guard data.count <= limit else { throw StoreError.limit }
    return data
}
