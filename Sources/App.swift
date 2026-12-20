import SwiftUI
import UserNotifications
import LocalAuthentication

let blue = Color(red:0.09,green:0.34,blue:0.86)
let mint = Color(red:0.02,green:0.59,blue:0.48)
func money(_ value: Int64) -> String {
    value.formatted(.number.locale(Locale(identifier:"vi_VN"))) + " ₫"
}
func openZalo(_ channel: Channel) {
    let app = UIApplication.shared
    if channel == .oa { app.open(URL(string:"https://oa.zalo.me/manage/")!); return }
    app.open(URL(string:"zalo://")!) { ok in
        if !ok { app.open(URL(string:"https://zalo.me/")!) }
    }
}
@MainActor final class Store: ObservableObject {
    @Published private(set) var book = Book()
    @Published var error = ""
    @Published var notice = ""
    @Published var route: Route?
    @Published var locked = UserDefaults.standard.bool(forKey:"protect")
    @Published var readOnly = false
    private let url = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("PV/store.json")
    init() {
        // Only temporary copies created by this app live here.
        try? FileManager.default.removeItem(at: OriginalFile.folder)
        do {
            var dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            var v = URLResourceValues()
            v.isExcludedFromBackup = true
            try dir.setResourceValues(v)
            if FileManager.default.fileExists(atPath:url.path) {
                book = try Book.decode(Data(contentsOf:url))
            }
        } catch {
            self.readOnly = true
            self.error = "Không mở được sổ. Dữ liệu cũ được giữ nguyên. Hãy thử lại sau khi mở khóa máy."
        }
        #if targetEnvironment(simulator)
        if CommandLine.arguments.contains("-preview") {
            let c = Client(name:"Minh An",channel:.oa,stage:.vip,owner:"Uyên",tag:"Sỉ",reminder:Date().addingTimeInterval(3600))
            book.put(Client(name:"Linh Chi",stage:.care,owner:"Hải"))
            book.put(c)
            book.add(Message(client:c.id,text:"Mình nhận hàng chiều thứ Sáu nhé.",flag:.recalled))
            book.add(Message(client:c.id,text:"Cho mình đặt thêm ba bộ màu xanh."))
            book.orders.append(Order(client:c.id,title:"Bộ quà tháng 12",amount:1950000,state:.paid))
        }
        #endif
    }
    @discardableResult func update(_ mutate:(inout Book)->Void) -> Bool {
        guard !readOnly else { error = "Sổ đang bị khóa để bảo vệ dữ liệu."; return false }
        var candidate = book
        mutate(&candidate)
        do {
            try candidate.encoded().write(to:url,options:[.atomic,.completeFileProtection])
            book = candidate
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func schedule(_ c: Client) {
        let center = UNUserNotificationCenter.current()
        let key = c.id.uuidString
        center.removePendingNotificationRequests(withIdentifiers:[key])
        guard let t = c.reminder, t > Date() else { return }
        Task {
            do {
                guard try await center.requestAuthorization(options:[.alert,.sound]) else {
                    error = "Đã lưu lịch. Bật thông báo trong Cài đặt iPhone để nhận nhắc hẹn."; return
                }
                guard book.customer(c.id)?.reminder == t else { return }
                let n = UNMutableNotificationContent()
                n.title = "Đến lịch chăm sóc"
                n.body = "Mở sổ khách để xem chi tiết."
                n.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(1,t.timeIntervalSinceNow),repeats:false)
                try await center.add(UNNotificationRequest(identifier:key,content:n,trigger:trigger))
            } catch { self.error = error.localizedDescription }
        }
    }
    func authenticate(_ onSuccess: @escaping () -> Void) {
        let context = LAContext()
        Task {
            do {
                if try await context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"Mở sổ khách hàng") { onSuccess() }
            } catch { self.error = "Chưa xác minh được. Hãy kiểm tra mật mã hoặc Face ID của máy." }
        }
    }
}
enum Route: Identifiable {
    case client(Client), message(UUID?), order(Order), reply(Reply), backup, audio(Client)
    var id: String { switch self {
    case .client: return "client"
    case .message: return "message"
    case .order: return "order"
    case .reply: return "reply"
    case .backup: return "backup"
    case .audio: return "audio"
    } }
}
struct Alerts: ViewModifier {
    @EnvironmentObject var s: Store
    func body(content:Content) -> some View {
        content.alert("Zalo PV",isPresented:Binding(get:{!s.error.isEmpty},set:{if !$0 { s.error = "" }})) {
            Button("Đóng") { s.error = "" }
        } message:{ Text(s.error) }
    }
}
@main struct ZaloPVApp: App {
    @StateObject var s = Store()
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            ZStack {
                if s.locked {
                    VStack(spacing:18) {
                        Image(systemName:"lock.shield.fill").font(.system(size:56)).foregroundStyle(blue)
                        Text("Sổ khách đã khóa").font(.title2.bold())
                        Button("Mở khóa") { s.authenticate { s.locked = false } }.buttonStyle(.borderedProminent)
                    }
                } else {
                    Dashboard().sheet(item:$s.route) { r in
                        NavigationStack {
                            switch r {
                            case .client(let c): ClientForm(item:c)
                            case .message(let id): MessageForm(client:id)
                            case .order(let o): OrderForm(order:o)
                            case .reply(let template): ReplyForm(reply:template)
                            case .backup: BackupView()
                            case .audio(let c): AudioForm(client:c)
                            }
                        }.modifier(Alerts()).privacySensitive()
                        .blur(radius:phase == .active ? 0 : 25)
                    }.blur(radius:phase == .active ? 0 : 25)
                }
            }.modifier(Alerts()).environmentObject(s).tint(blue)
            .environment(\.locale,Locale(identifier:"vi_VN"))
            .onChange(of:phase) { p in
                if p == .background && UserDefaults.standard.bool(forKey:"protect") {
                    s.route = nil
                    s.locked = true
                }
            }
        }
    }
}
struct Dashboard: View {
    @EnvironmentObject var s: Store
    @State private var tab = 0
    var body: some View {
        TabView(selection:$tab) {
            NavigationStack { Home(tab:$tab) }.tabItem { Label("Tổng quan",systemImage:"square.grid.2x2.fill") }.tag(0)
            NavigationStack { Customers() }.tabItem { Label("Khách hàng",systemImage:"person.2.fill") }.tag(1)
            NavigationStack { Archive() }.tabItem { Label("Kho tin",systemImage:"archivebox.fill") }.tag(2)
            NavigationStack { Sales() }.tabItem { Label("Đơn hàng",systemImage:"bag.fill") }.tag(3)
            NavigationStack { ToolsView() }.tabItem { Label("Tiện ích",systemImage:"slider.horizontal.3") }.tag(4)
        }
        #if targetEnvironment(simulator)
        .onAppear { if CommandLine.arguments.contains("-archive") { tab = 2 }
            if CommandLine.arguments.contains("-audio"), let c = s.book.customers.first {
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {s.route = .audio(c)}
            } }
        #endif
    }
}
struct Person: View {
    let c: Client
    var body: some View {
        HStack(spacing:12) {
            Text(c.name.prefix(1).uppercased()).font(.title3.bold()).frame(width:44,height:44)
                .background((c.channel == .oa ? mint : blue).opacity(0.12),in:Circle())
                .foregroundColor(c.channel == .oa ? mint : blue)
            VStack(alignment:.leading,spacing:4) {
                Text(c.name).font(.headline)
                Text([c.channel.rawValue,c.owner,c.tag].filter{!$0.isEmpty}.joined(separator:" · ")).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(c.stage.rawValue).font(.caption.weight(.medium)).foregroundColor(blue)
        }.padding(.vertical,3)
    }
}
struct Home: View {
    @EnvironmentObject var s: Store
    @Binding var tab:Int
    var reminders: [Client] { s.book.customers.filter{$0.reminder != nil}.sorted{($0.reminder ?? .distantFuture)<($1.reminder ?? .distantFuture)} }
    var body: some View {
        List {
            Section {
                VStack(alignment:.leading,spacing:16) {
                    HStack { Label("Đã thu trong tháng",systemImage:"chart.line.uptrend.xyaxis").font(.subheadline); Spacer(); Image(systemName:"arrow.up.right") }
                    let period = s.book.orders.filter { Calendar.current.isDate($0.date,equalTo:Date(),toGranularity:.month) }
                    Text(money(s.book.revenue(period))).font(.system(size:34,weight:.bold,design:.rounded)).minimumScaleFactor(0.6).lineLimit(1)
                    Divider().overlay(.white.opacity(0.35))
                    HStack {
                        metric(s.book.customers.count,"Khách hàng")
                        Spacer()
                        metric(s.book.orders.filter{$0.state == .pending || $0.state == .sent}.count,"Đang xử lý")
                        Spacer()
                        metric(reminders.count,"Lịch hẹn")
                    }
                }.foregroundColor(.white).padding(20).frame(maxWidth:.infinity,alignment:.leading)
                  .background(LinearGradient(colors:[blue,Color(red:0.08,green:0.16,blue:0.55)],startPoint:.topLeading,endPoint:.bottomTrailing))
                  .contentShape(Rectangle()).onTapGesture { tab = 3 }.listRowInsets(EdgeInsets())
            }
            Section {
                HStack {
                    quick("Thêm khách","person.badge.plus",blue){ s.route = .client(Client()) }
                    quick("Lưu tin","tray.and.arrow.down.fill",mint){ s.route = .message(nil) }
                    quick("Tạo đơn","bag.badge.plus",.orange){ s.route = .order(Order(client:s.book.customers.first?.id ?? UUID())) }
                }.buttonStyle(.plain)
            }
            Section {
                NavigationLink { MediaView() } label:{
                    Label("Gửi ảnh và video gốc",systemImage:"paperplane.fill").foregroundColor(blue)
                }
            }
            Section("Lịch chăm sóc") {
                if reminders.isEmpty { Text("Thêm lịch hẹn trong hồ sơ khách hàng.").foregroundStyle(.secondary).font(.subheadline) }
                ForEach(reminders) { c in
                    NavigationLink { Profile(id:c.id) } label: {
                        VStack(alignment:.leading,spacing:5) {
                            Text(c.name).font(.headline)
                            if let t = c.reminder { Text(t.formatted(date:.abbreviated,time:.shortened)).font(.subheadline).foregroundColor(t < Date() ? .red : blue) }
                        }
                    }.swipeActions {
                        Button("Hoàn tất") {
                            var updated = c; updated.reminder = nil
                            if s.update({$0.put(updated)}) { s.schedule(updated) }
                        }.tint(mint)
                    }
                }
            }
            if s.book.customers.isEmpty {
                Section("Bắt đầu") {
                    Text("Sao chép tin bạn được phép lưu từ Zalo hoặc OA. Chọn Lưu tin rồi dán nội dung vào hồ sơ khách.").font(.subheadline)
                    Button("Lưu tin đầu tiên") { s.route = .message(nil) }
                }
            } else {
                Section("Khách gần đây") {
                    ForEach(s.book.customers.prefix(5)) { c in
                        NavigationLink { Profile(id:c.id) } label:{ Person(c:c) }
                    }
                }
            }
        }.navigationTitle("Tổng quan").toolbar {
            ToolbarItem(placement:.navigationBarTrailing) {
                Menu {
                    Button("Mở Zalo") { openZalo(.personal) }
                    Button("Mở OA Manager") { openZalo(.oa) }
                    Button("Bàn giao dữ liệu") { s.route = .backup }
                } label: { Label("Kênh",systemImage:"arrow.up.forward.app") }
            }
        }
    }
    func metric(_ value:Int,_ name:String) -> some View {
        VStack(alignment:.leading,spacing:3) { Text("\(value)").font(.title3.bold()); Text(name).font(.caption).opacity(0.9) }
    }
    func quick(_ text:String,_ icon:String,_ color:Color,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            VStack(spacing:7) {
                Image(systemName:icon).font(.title3).foregroundColor(color).frame(width:42,height:42).background(color.opacity(0.11),in:Circle())
                Text(text).font(.caption.weight(.medium))
            }.frame(maxWidth:.infinity)
        }
    }
}
