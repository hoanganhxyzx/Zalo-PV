import SwiftUI

struct Customers: View {
    @EnvironmentObject var s: Store
    @State var query = ""
    @State var channel:Channel?
    var matches:[Client] {
        s.book.customers.filter { c in (channel == nil || channel == c.channel) &&
            [c.name,c.phone,c.tag,c.owner,c.stage.rawValue,c.notes].joined(separator:" ").finds(query) }
    }
    var body: some View {
        List {
            Picker("Kênh",selection:$channel) {
                Text("Tất cả").tag(nil as Channel?)
                ForEach(Channel.allCases,id:\.self) { Text($0.rawValue).tag(Optional($0)) }
            }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            if matches.isEmpty { Button("Thêm khách hàng") { s.route = .client(Client(channel:channel ?? .personal)) } }
            ForEach(matches) { c in NavigationLink { Profile(id:c.id) } label: { Person(c:c) } }
        }.navigationTitle("Khách hàng").searchable(text:$query,prompt:"Tên, SĐT, nhãn, nhân viên")
        .toolbar { Button { s.route = .client(Client(channel:channel ?? .personal)) } label:{Image(systemName:"plus")} }
    }
}
struct ClientForm: View {
    @EnvironmentObject var s:Store
    @Environment(\.dismiss) var dismiss
    @State var item:Client
    @State var confirm = false
    var body: some View {
        Form {
            Section("Liên hệ") {
                TextField("Tên khách hàng",text:$item.name)
                TextField("Số điện thoại",text:$item.phone).keyboardType(.phonePad)
                channelPicker($item.channel)
            }
            Section("Chăm sóc") {
                Picker("Trạng thái",selection:$item.stage) { ForEach(Stage.allCases,id:\.self) {Text($0.rawValue).tag($0)} }
                TextField("Nhãn khách hàng",text:$item.tag)
                TextField("Nhân viên phụ trách",text:$item.owner)
                TextField("Ghi chú",text:$item.notes,axis:.vertical).lineLimit(2...8)
#if PV_EXTENSION
                if item.reminder != nil { Text("Lịch chỉ hiển thị trong sổ, không phát thông báo.").font(.caption) }
#endif
                Toggle("Nhắc hẹn",isOn:Binding(get:{item.reminder != nil},set:{item.reminder = $0 ? Date().addingTimeInterval(3600) : nil}))
                if item.reminder != nil {
                    DatePicker("Ngày hẹn",selection:Binding(get:{item.reminder ?? Date()},set:{item.reminder = $0}))
                }
            }
            if s.book.customer(item.id) != nil {
                Button("Xóa hồ sơ",role:.destructive) { confirm = true }
            }
        }.navigationTitle("Hồ sơ khách").navigationBarTitleDisplayMode(.inline)
        .toolbar { FormBar(enabled:!item.name.clean.isEmpty) {
            item.name = item.name.clean; item.updated = Date()
            if s.update({$0.put(item)}) { s.schedule(item); dismiss() }
        }}
        .confirmationDialog("Xóa vĩnh viễn khách, tin đã lưu và tất cả đơn của khách?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Xóa vĩnh viễn",role:.destructive) {
                if s.update({$0.remove(item.id)}) { item.reminder = nil; s.schedule(item); dismiss() }
            }
        }
    }
}
func channelPicker(_ value:Binding<Channel>) -> some View {
    Picker("Kênh",selection:value) { ForEach(Channel.allCases,id:\.self) {Text($0.rawValue).tag($0)} }
}
struct FormBar: ToolbarContent {
    @Environment(\.dismiss) var dismiss
    var enabled:Bool
    var save:()->Void
    var body: some ToolbarContent {
        ToolbarItem(placement:.cancellationAction) { Button("Hủy"){dismiss()} }
        ToolbarItem(placement:.confirmationAction) { Button("Lưu",action:save).disabled(!enabled) }
    }
}
struct Profile: View {
    @EnvironmentObject var s:Store
    @Environment(\.dismiss) var dismiss
    let id:UUID
    var body: some View {
        List {
            if let c = s.book.customer(id) {
                Section {
                    Person(c:c)
                    if !c.phone.isEmpty { Text(c.phone).textSelection(.enabled) }
                    if !c.notes.isEmpty { Text(c.notes) }
                    if let d = c.reminder { Label(d.formatted(date:.abbreviated,time:.shortened),systemImage:"bell") }
#if !PV_EXTENSION
                    Button("Mở \(c.channel == .oa ? "OA Manager" : "Zalo")") { openZalo(c.channel) }
#endif
                    NavigationLink("Mẫu trả lời") { Replies(client:c) }
#if !PV_EXTENSION
                    Button { s.route = .audio(c) } label: {Label("Ghi âm và nhập bản ghi",systemImage:"waveform.circle.fill")}
#endif
                }
                Section("Đơn hàng") {
                    Button("Tạo đơn") { s.route = .order(Order(client:id)) }
                    ForEach(s.book.orders.filter{$0.client == id}) { order in OrderLine(order:order) }
                }
                Section("Tin đã lưu") {
                    Button("Lưu tin vào hồ sơ") { s.route = .message(id) }
                    ForEach(s.book.messages.filter{$0.client == id && !$0.trashed}) { m in MessageRow(message:m) }
                }
            } else { Text("Hồ sơ đã được xóa.") }
        }.navigationTitle("Chi tiết").toolbar {
            if let c = s.book.customer(id) { Button("Sửa"){s.route = .client(c)} }
        }.onChange(of:s.book.customers.count) { _ in if s.book.customer(id) == nil { dismiss() } }
    }
}
struct Assignee: View {
    @EnvironmentObject var s:Store
    @Binding var client:UUID?
    @Binding var name:String
    @Binding var channel:Channel
    var body: some View {
        Section("Hồ sơ") {
            Picker("Khách",selection:$client) {
                Text("Khách mới").tag(nil as UUID?)
                ForEach(s.book.customers) { c in Text(c.name+" · "+c.channel.rawValue+" "+c.phone).tag(Optional(c.id)) }
            }
            if client == nil { TextField("Tên khách",text:$name); channelPicker($channel) }
        }
    }
}
