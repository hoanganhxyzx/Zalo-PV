import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct ProtectedFile:FileDocument {
    static var readableContentTypes:[UTType] { [.data] }
    var data:Data
    init(data:Data){self.data = data}
    init(configuration:ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
struct BackupView:View {
    @EnvironmentObject var s:Store
    @Environment(\.dismiss) var dismiss
    @State var pass = ""
    @State var check = ""
    @State var result = ""
    @State var busy = false
    @State var exporting = false
    @State var importing = false
    @State var confirm = false
    @State var pending: Book?
    @State var output:ProtectedFile?
    var body:some View {
        Form {
            Section {
                LabeledContent("Khách hàng",value:String(s.book.customers.count))
                LabeledContent("Tin đã lưu",value:String(s.book.messages.count))
                LabeledContent("Đơn hàng",value:String(s.book.orders.count))
            } header: { Text("Dữ liệu trên iPhone") }
            Section {
                SecureField("Mật khẩu từ 10 ký tự",text:$pass)
                SecureField("Nhập lại khi xuất tệp",text:$check)
            } footer: {Text("Tệp .zpv chứa cả ảnh, ghi âm, tin đã đánh dấu và thùng rác. Mất mật khẩu sẽ không thể mở tệp.")}
            Section {
                Button("Xuất bản sao mã hóa") { exportBook() }.disabled(pass.count < 10 || pass != check || busy)
                Button("Nhập bản sao từ Tệp"){ importing = true }.disabled(pass.count < 10 || busy)
            } footer: { Text("Khi nhập, chỉ cần điền ô mật khẩu đầu tiên. Kiểm tra số lượng bản ghi trước khi thay dữ liệu hiện tại.") }
            if busy { ProgressView() }
            if !result.isEmpty { Text(result).font(.subheadline) }
        }.navigationTitle("Bàn giao").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Đóng"){dismiss()}.disabled(busy) }
        .interactiveDismissDisabled(busy)
        .fileExporter(isPresented:$exporting,document:output,contentType:.data,defaultFilename:"ZaloPV-\(Int(Date().timeIntervalSince1970)).zpv") { event in
            switch event {
            case .success: result = "Đã lưu tệp bàn giao."
            case .failure(let e): result = e.localizedDescription
            }
            output = nil
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.data]) { selection in
            do { try importBook(selection.get()) } catch { result = error.localizedDescription }
        }
        .alert("Thay toàn bộ dữ liệu?",isPresented:$confirm) {
            Button("Hủy",role:.cancel){pending = nil}
            Button("Thay dữ liệu",role:.destructive) {
                if let b = pending, s.update({$0 = b}) {
#if !PV_EXTENSION
                    UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
                    for c in b.customers where c.reminder != nil {s.schedule(c)}
#endif
                    result = "Đã nhập sổ."
                }
                pending = nil
            }
        } message: {
            if let b = pending {Text("Bản nhập có \(b.customers.count) khách, \(b.messages.count) tin, \(b.orders.count) đơn. Dữ liệu cũ sẽ mất nếu chưa xuất bản sao.")}
        }
    }
    func exportBook() {
        let snapshot = s.book, p = pass
        busy = true
        Task {
            defer {busy = false}
            do {
                let bytes = try await Task.detached { try Transfer.seal(snapshot,p) }.value
                output = ProtectedFile(data:bytes)
                exporting = true
            } catch {result = error.localizedDescription}
        }
    }
    func importBook(_ url:URL) throws {
        let data = try loadFile(url,limit:Book.limit+48), p = pass
        busy = true
        Task {
            defer {busy = false}
            do {
                pending = try await Task.detached {try Transfer.open(data,p)}.value
                confirm = true
            } catch {result = error.localizedDescription}
        }
    }
}
