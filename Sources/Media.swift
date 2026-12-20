import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ShareItem:Identifiable { let id = UUID(); let url:URL }
struct SendSheet:UIViewControllerRepresentable {
    let file:URL
    func makeUIViewController(context:Context)->UIActivityViewController {
        UIActivityViewController(activityItems:[file],applicationActivities:nil)
    }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}
struct MediaPicker:UIViewControllerRepresentable {
    let chosen:(NSItemProvider?)->Void
    class Receiver:NSObject,PHPickerViewControllerDelegate {
        let chosen:(NSItemProvider?)->Void
        init(_ f:@escaping (NSItemProvider?)->Void){chosen = f}
        func picker(_ picker:PHPickerViewController,didFinishPicking results:[PHPickerResult]) {
            chosen(results.first?.itemProvider)
        }
    }
    func makeCoordinator()->Receiver { Receiver(chosen) }
    func makeUIViewController(context:Context)->PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .any(of:[.images,.videos])
        config.preferredAssetRepresentationMode = .current
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration:config)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller:PHPickerViewController,context:Context){}
}

struct MediaView:View {
    @State var current: OriginalFile?
    @State var sharing: ShareItem?
    @State var selectPhotos = false
    @State var selectFile = false
    @State var busy = false
    @State var status = ""
    var body:some View {
        List {
            Section {
                Button { selectPhotos = true } label: {Label("Chọn ảnh hoặc video",systemImage:"photo.on.rectangle")}
                Button { selectFile = true } label: {Label("Chọn từ Tệp",systemImage:"folder")}
            } header:{ Text("Nguồn gửi") } footer:{
                Text("Ảnh dùng phiên bản iOS cung cấp. Để giữ đúng tệp gốc, chọn từ Tệp. Chỉ gửi nội dung bạn được phép chia sẻ.")
            }.disabled(busy)
            if busy { ProgressView("Đang chuẩn bị tệp…") }
            if let item = current {
                Section("Tệp đã chọn") {
                    Text(item.file.lastPathComponent).font(.headline)
                    Text(ByteCountFormatter.string(fromByteCount:Int64(item.count),countStyle:.file))
                    Text("SHA-256").font(.caption.bold())
                    Text(item.digest).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                    Button("Sao chép mã kiểm tra") { UIPasteboard.general.string = item.digest }
                }
                Section {
                    Button { sendZIP(item) } label: {Label("Gửi ZIP giữ nguyên tệp",systemImage:"archivebox.fill").font(.headline)}
                    Button { sharing = ShareItem(url:item.file) } label: {Label("Chia sẻ trực tiếp",systemImage:"square.and.arrow.up")}
                    Button("Xóa bản tạm",role:.destructive) {
                        do {try FileManager.default.removeItem(at:item.file.deletingLastPathComponent());current = nil;status = ""}
                        catch {status = error.localizedDescription}
                    }
                } footer:{
                    Text("Chọn Zalo trong bảng chia sẻ hoặc lưu ZIP vào Tệp rồi gửi dưới dạng tài liệu. Khi chia sẻ trực tiếp, ứng dụng nhận có thể nén ảnh. Tệp gốc có thể chứa vị trí chụp.")
                }.disabled(busy)
            }
            if !status.isEmpty { Text(status).font(.footnote) }
            Section("Ảnh, video và Story") {
                Text("Với nội dung được phép tải trên Zalo, hãy lưu vào Ảnh hoặc Tệp trước. Zalo PV giữ nguyên dữ liệu đã nhận, kể cả khi nguồn đã bị nén. Tệp dưới 2 GB.").font(.subheadline)
#if !PV_EXTENSION
                Button("Mở Zalo"){openZalo(.personal)}
#endif
            }
        }.navigationTitle("Gửi tệp gốc").navigationBarTitleDisplayMode(.inline)
        .sheet(item:$sharing){ item in SendSheet(file:item.url) }
        .sheet(isPresented:$selectPhotos) {
            MediaPicker { provider in
                selectPhotos = false
                guard let provider else {return}
                guard let type = provider.registeredTypeIdentifiers.compactMap({UTType($0)}).first(where:{$0.conforms(to:.image) || $0.conforms(to:.movie)}) else {status = "Định dạng không hỗ trợ.";return}
                busy = true; status = ""
                let proposed = provider.suggestedName
                provider.loadFileRepresentation(forTypeIdentifier:type.identifier) { url,err in
                    do {
                        guard let url else {throw err ?? MediaFailure.invalid}
                        var name = proposed ?? url.lastPathComponent
                        if (name as NSString).pathExtension.isEmpty {name += "."+(type.preferredFilenameExtension ?? url.pathExtension)}
                        let file = try OriginalFile.prepare(url,name:name)
                        DispatchQueue.main.async { current = file; busy = false }
                    } catch { DispatchQueue.main.async {status = error.localizedDescription;busy = false} }
                }
            }
        }
        .fileImporter(isPresented:$selectFile,allowedContentTypes:[.image,.movie]) { selection in
            busy = true; status = ""
            Task {
                defer {busy = false}
                do {
                    let url = try selection.get()
                    current = try await Task.detached {try OriginalFile.prepare(url)}.value
                } catch {status = error.localizedDescription}
            }
        }
    }
    func sendZIP(_ item:OriginalFile) {
        busy = true;status = ""
        Task {
            defer {busy = false}
            do {
                let zip = try await Task.detached {try item.container()}.value
                sharing = ShareItem(url:zip)
            } catch { status = error.localizedDescription }
        }
    }
}
