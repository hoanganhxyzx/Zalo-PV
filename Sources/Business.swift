import SwiftUI
import LocalAuthentication
import UniformTypeIdentifiers

struct OrderLine: View {
    @EnvironmentObject var s:Store
    let order:Order
    var body: some View {
        Button { s.route = .order(order) } label: {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(order.title).font(.headline)
                    Text(s.book.customer(order.client)?.name ?? "").foregroundStyle(.secondary).font(.caption)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:5) {
                    Text(money(order.amount)).font(.subheadline.bold())
                    Text(order.state.rawValue).foregroundColor(order.state == .paid ? mint : brand).font(.caption)
                }
            }.padding(.vertical,4)
        }.buttonStyle(.plain)
    }
}
struct Sales: View {
    @EnvironmentObject var s:Store
    @State var monthly = true
    @State var query = ""
    var items:[Order] {
        s.book.orders.filter { o in
            let c = s.book.customer(o.client)
            return (!monthly || Calendar.current.isDate(o.date,equalTo:Date(),toGranularity:.month)) &&
                [o.title,c?.name ?? "",c?.owner ?? "",o.state.rawValue].joined(separator:" ").finds(query)
        }
    }
    var body: some View {
        List {
            Picker("Thời gian",selection:$monthly) {
                Text("Tháng này").tag(true)
                Text("Tất cả").tag(false)
            }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            Section("Doanh thu theo ngày tạo đơn") {
                Text(money(s.book.revenue(items))).font(.title.bold()).foregroundColor(brand)
                ForEach(StateOfOrder.allCases,id:\.self) { state in
                    let subset = items.filter { $0.state == state }
                    HStack { Text(state.rawValue);Spacer();Text("\(subset.count) đơn").foregroundStyle(.secondary) }
                }
            }
            Section("Danh sách đơn") {
                if items.isEmpty { Button("Tạo đơn hàng") {newOrder()} }
                ForEach(items) { o in OrderLine(order:o) }
            }
        }.navigationTitle("Đơn hàng").toolbar { Button(action:newOrder) {Image(systemName:"plus")} }
        .searchable(text:$query,prompt:"Đơn, khách hàng, nhân viên")
    }
    func newOrder() { s.route = .order(Order(client:UUID())) }
}
private func amountValue(_ text:String) -> Int64? { Int64(text.filter { $0.isASCII && $0.isNumber }) }
struct OrderForm: View {
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) var dismiss
    @State var order:Order
    @State var client:UUID?
    @State var name = ""
    @State var sum = ""
    @State var channel = Channel.personal
    @State var confirm = false
    var body: some View {
        Form {
            Assignee(client:$client,name:$name,channel:$channel)
            Section("Đơn hàng") {
                TextField("Tên đơn / mã đơn",text:$order.title)
                TextField("Tổng tiền (đồng)",text:$sum).keyboardType(.numberPad)
                if let amount = amountValue(sum) { Text(money(amount)).foregroundStyle(.secondary) }
                Picker("Trạng thái",selection:$order.state) { ForEach(StateOfOrder.allCases,id:\.self){Text($0.rawValue).tag($0)} }
                DatePicker("Ngày tạo",selection:$order.date,displayedComponents:.date)
            }
            if s.book.orders.contains(where:{$0.id == order.id}) {Button("Xóa đơn",role:.destructive){confirm = true}}
        }.onAppear {
            if s.book.customer(order.client) != nil { client = order.client }
            if order.amount>0 {sum = String(order.amount)}
        }.navigationTitle("Chi tiết đơn").navigationBarTitleDisplayMode(.inline)
        .toolbar { FormBar(enabled:!order.title.clean.isEmpty && (client != nil || !name.clean.isEmpty) && (1...9999999999999).contains(amountValue(sum) ?? 0)) {
            let c = Client(name:name.clean,channel:channel)
            order.client = client ?? c.id
            order.amount = amountValue(sum) ?? 0
            if s.update({ b in
                if client == nil { b.put(c) }
                b.orders.removeAll { $0.id == order.id }
                b.orders.insert(order,at:0)
            }) {dismiss()}
        }}.confirmationDialog("Xóa đơn này?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Xóa đơn",role:.destructive){ if s.update({ $0.orders.removeAll{$0.id == order.id} }) {dismiss()} }
        }
    }
}
struct Replies: View {
    @EnvironmentObject var s:Store
    var client:Client?
    @State var copied:UUID?
    var body: some View {
        List {
            ForEach(s.book.replies) { r in
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        Text(r.title).font(.headline)
                        Spacer()
                        Button("Sửa"){s.route = .reply(r)}
                    }
                    Text(r.render(for:client)).font(.subheadline)
                    if let keys = r.keywords, !keys.clean.isEmpty {
                        Text(keys).font(.caption).foregroundStyle(.secondary)
                    }
                    Button(copied == r.id ? "Đã sao chép" : "Sao chép lời nhắn") {
                        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:r.render(for:client)]], options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(180)])
                        copied = r.id
                    }
                }.buttonStyle(.borderless).padding(.vertical,6)
            }
#if !PV_EXTENSION
            if let c = client { Button("Mở kênh của khách"){openZalo(c.channel)} }
#endif
        }.navigationTitle("Mẫu trả lời").toolbar { Button { s.route = .reply(Reply(title:"",text:"")) } label:{Image(systemName:"plus")} }
    }
}
struct ReplyForm: View {
    @EnvironmentObject var s:Store
    @Environment(\.dismiss) var dismiss
    @State var reply:Reply
    @State var confirm = false
    var body: some View {
        Form {
            Section { TextField("Tên mẫu",text:$reply.title); TextField("Nội dung",text:$reply.text,axis:.vertical).lineLimit(4...12) }
            footer: {Text("Viết {tên} ở vị trí muốn chèn tên khách.")}
            Section {
                TextField("Ví dụ giá, bao nhiêu, báo giá",text:Binding(get:{reply.keywords ?? ""},set:{reply.keywords = $0}),axis:.vertical)
            } header:{Text("Từ khóa gợi ý")} footer:{Text("Ngăn cách các cụm bằng dấu phẩy. Bỏ trống để chỉ dùng thủ công.")}
            if s.book.replies.contains(where:{$0.id == reply.id}) {Button("Xóa mẫu",role:.destructive) {confirm = true}}
        }.navigationTitle("Soạn mẫu").toolbar {FormBar(enabled:!reply.title.clean.isEmpty && !reply.text.clean.isEmpty) {
            if s.update({ b in b.replies.removeAll{$0.id == reply.id}; b.replies.insert(reply,at:0) }) {dismiss()}
        }}.confirmationDialog("Xóa mẫu?",isPresented:$confirm) {
            Button("Xóa mẫu",role:.destructive) { if s.update({$0.replies.removeAll{$0.id == reply.id}}) {dismiss()} }
        }
    }
}
#if !PV_EXTENSION
struct ToolsView: View {
    @EnvironmentObject var s:Store
    @AppStorage("protect",store:pvDefaults) var protect = false
    var body: some View {
        List {
            Section("Công cụ") {
                NavigationLink { QuickReply() } label:{ Label("Tự soạn trả lời",systemImage:"text.bubble.fill") }
                NavigationLink { MediaView() } label:{ Label("Gửi tệp gốc",systemImage:"paperplane.fill") }
                NavigationLink { Replies() } label:{Label("Mẫu trả lời",systemImage:"text.bubble")}
                Button {s.route = .backup} label:{ Label("Sao lưu và bàn giao",systemImage:"lock.doc") }
                Toggle(isOn:Binding(get:{protect},set:{ newValue in s.authenticate {protect = newValue} })) {
                    Label("Khóa khi rời ứng dụng",systemImage:"lock.shield")
                }
            }
            Section {
                Button {openZalo(.personal)} label: {Label("Mở Zalo",systemImage:"message")}
                ZaloWebLink()
                Button {openZalo(.oa)} label: {Label("Mở OA Manager",systemImage:"briefcase")}
            } header: { Text("Kênh liên hệ") } footer: {
                Text("Zalo Web mở trang chat.zalo.me. Nếu có mã QR, dùng điện thoại chính quét và kiểm tra yêu cầu trước khi xác nhận. Sổ khách không nhận mã đăng nhập.")
            }
            Section("Cách dùng") {
                Text("Sao chép nội dung được phép lưu, vào Kho tin, bấm + và dán. Nếu tin gốc bị thu hồi hoặc xóa, mở ••• để đánh dấu rồi chọn Hiện lại bản đã lưu.")
                Text("Để bàn giao công việc, xuất tệp mã hóa trước khi gỡ ứng dụng hoặc đổi điện thoại. Gửi mật khẩu qua kênh riêng.")
            }.font(.subheadline)
            Section {
                Text("iOSVN · PV Sổ khách " + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")).font(.headline)
                Text("Dữ liệu lưu trên iPhone. Ứng dụng không đăng nhập, đọc thông báo, tự đồng bộ tin hoặc theo dõi thao tác thu hồi trong Zalo.").foregroundStyle(.secondary).font(.footnote)
            }
        }.navigationTitle("Tiện ích")
    }
}
#endif
