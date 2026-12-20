import SwiftUI
import UserNotifications
import LocalAuthentication

let brand = Color(uiColor:UIColor { trait in
    trait.userInterfaceStyle == .dark ? UIColor(red:1,green:0.46,blue:0.09,alpha:1) : UIColor(red:0.78,green:0.26,blue:0.015,alpha:1)
})
let sun = Color(red:1.0,green:0.43,blue:0.06)
struct PVBadge:View {
    var body:some View {
        HStack(spacing:9) {
            Image(uiImage:UIImage(named:"PVMark") ?? UIImage()).resizable().frame(width:32,height:32).clipShape(RoundedRectangle(cornerRadius:8,style:.continuous))
            Text("Zalo PV").font(.system(size:19,weight:.bold,design:.rounded))
            Text("iOSVN").font(.system(size:10,weight:.bold,design:.rounded)).tracking(0.8).foregroundStyle(brand)
                .padding(.horizontal,8).padding(.vertical,4).background(brand.opacity(0.12),in:Capsule())
        }
    }
}
struct PVBalance:View {
    var body:some View {
        ZStack {
            LinearGradient(colors:[Color(red:0.23,green:0.16,blue:0.14),Color(red:0.105,green:0.10,blue:0.115)],startPoint:.topLeading,endPoint:.bottomTrailing)
            GeometryReader { geo in
                let x = geo.size.width*0.94
                let y = geo.size.height*0.05
                Circle().fill(RadialGradient(colors:[sun.opacity(0.52),sun.opacity(0)],center:.center,startRadius:0,endRadius:150))
                    .frame(width:330,height:330).position(x:x,y:y)
                ForEach(0..<7,id:\.self) { n in
                    let d = CGFloat(104 + n*25)
                    Circle().stroke(sun.opacity(0.38-Double(n)*0.045),lineWidth:1.2).frame(width:d,height:d).position(x:x,y:y)
                }
            }
        }.clipped()
    }
}
let mint = Color(red:0.02,green:0.59,blue:0.48)
func money(_ value: Int64) -> String {
    value.formatted(.number.locale(Locale(identifier:"vi_VN"))) + " ₫"
}
#if !PV_EXTENSION
struct ZaloWebLink: View {
    var body: some View {
        Link(destination: URL(string:"https://chat.zalo.me/")!) {
            Label("Mở Zalo Web",systemImage:"globe")
        }
    }
}
func openZalo(_ channel: Channel) {
    let app = UIApplication.shared
    if channel == .oa { app.open(URL(string:"https://oa.zalo.me/manage/")!); return }
    app.open(URL(string:"iosvn-zalopv://")!) { opened in
        if !opened {
            app.open(URL(string:"zalo://")!) { ok in
                if !ok { app.open(URL(string:"https://zalo.me/")!) }
            }
        }
    }
}
#endif
@MainActor final class Store: ObservableObject {
    @Published private(set) var book = Book()
    @Published var error = ""
    @Published var notice = ""
    @Published var route: Route?
    @Published var locked = pvDefaults.bool(forKey:"protect")
    @Published var readOnly = false
    private let url = pvStore
    init() {
#if !PV_EXTENSION
        // Only temporary copies created by this app live here.
        try? FileManager.default.removeItem(at: OriginalFile.folder)
#endif
        load()
#if !PV_EXTENSION
        // store.json uses complete file protection: a launch before the iPhone
        // is unlocked cannot read it. Retry as soon as protected data returns.
        NotificationCenter.default.addObserver(forName:UIApplication.protectedDataDidBecomeAvailableNotification,
                                               object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.readOnly else { return }
                self.load()
                if !self.readOnly { self.error = "" }
            }
        }
#endif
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
    private func load() {
#if !PV_EXTENSION
        // Move a book written before the App Group existed into the shared container.
        let fm = FileManager.default
        if url != pvLegacyStore, fm.fileExists(atPath:pvLegacyStore.path), !fm.fileExists(atPath:url.path) {
            try? fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            if (try? fm.copyItem(at:pvLegacyStore,to:url)) != nil { try? fm.removeItem(at:pvLegacyStore) }
            if UserDefaults.standard.bool(forKey:"protect") { pvDefaults.set(true,forKey:"protect") }
        }
#endif
        do {
            var dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            var v = URLResourceValues()
            v.isExcludedFromBackup = true
            try dir.setResourceValues(v)
            if FileManager.default.fileExists(atPath:url.path) {
                book = try Book.decode(Data(contentsOf:url))
            }
            readOnly = false
        } catch {
            self.readOnly = true
            self.error = "Không mở được sổ. Dữ liệu cũ được giữ nguyên. Hãy thử lại sau khi mở khóa máy."
        }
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
#if !PV_EXTENSION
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
#endif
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
#if !PV_EXTENSION
@main struct ZaloPVApp: App {
    @StateObject var s = Store()
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            ZStack {
                if s.locked {
                    VStack(spacing:18) {
                        Image(systemName:"lock.shield.fill").font(.system(size:56)).foregroundStyle(brand)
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
            }.modifier(Alerts()).environmentObject(s).tint(brand)
            .environment(\.locale,Locale(identifier:"vi_VN"))
            .onChange(of:phase) { p in
                if p == .background && pvDefaults.bool(forKey:"protect") {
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
            if CommandLine.arguments.contains("-tools") { tab = 4 }
            if CommandLine.arguments.contains("-audio"), let c = s.book.customers.first {
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {s.route = .audio(c)}
            } }
        #endif
    }
}
#endif
struct Person: View {
    let c: Client
    var body: some View {
        HStack(spacing:12) {
            Text(c.name.prefix(1).uppercased()).font(.title3.bold()).frame(width:44,height:44)
                .background((c.channel == .oa ? mint : brand).opacity(0.12),in:Circle())
                .foregroundColor(c.channel == .oa ? mint : brand)
            VStack(alignment:.leading,spacing:4) {
                Text(c.name).font(.headline)
                Text([c.channel.rawValue,c.owner,c.tag].filter{!$0.isEmpty}.joined(separator:" · ")).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(c.stage.rawValue).font(.caption.weight(.medium)).foregroundColor(brand)
                .padding(.horizontal,9).padding(.vertical,5).background(brand.opacity(0.10),in:Capsule())
        }.padding(.vertical,3)
    }
}
#if !PV_EXTENSION
struct Home: View {
    @EnvironmentObject var s: Store
    @Binding var tab:Int
    var reminders: [Client] { s.book.customers.filter{$0.reminder != nil}.sorted{($0.reminder ?? .distantFuture)<($1.reminder ?? .distantFuture)} }
    var body: some View {
        List {
            Section {
                VStack(alignment:.leading,spacing:16) {
                    HStack(spacing:9) {
                        Image(systemName:"chart.line.uptrend.xyaxis").foregroundStyle(sun)
                        Text("Đã thu trong tháng").font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName:"arrow.up.right").font(.subheadline.bold()).frame(width:28,height:28).background(.white.opacity(0.15),in:Circle())
                    }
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
                  .background(PVBalance()).clipShape(RoundedRectangle(cornerRadius:20,style:.continuous)).listRowBackground(Color.clear)
                  .contentShape(Rectangle()).onTapGesture { tab = 3 }.listRowInsets(EdgeInsets())
            }
            Section {
                HStack {
                    quick("Thêm khách","person.badge.plus",brand){ s.route = .client(Client()) }
                    quick("Lưu tin","tray.and.arrow.down.fill",brand){ s.route = .message(nil) }
                    quick("Tạo đơn","bag.badge.plus",brand){ s.route = .order(Order(client:UUID())) }
                }.buttonStyle(.plain)
            }
            Section {
                NavigationLink { MediaView() } label:{
                    Label("Gửi ảnh và video gốc",systemImage:"paperplane.fill").foregroundColor(brand)
                }
            }
            Section("Lịch chăm sóc") {
                if reminders.isEmpty { Text("Thêm lịch hẹn trong hồ sơ khách hàng.").foregroundStyle(.secondary).font(.subheadline) }
                ForEach(reminders) { c in
                    NavigationLink { Profile(id:c.id) } label: {
                        VStack(alignment:.leading,spacing:5) {
                            Text(c.name).font(.headline)
                            if let t = c.reminder { Text(t.formatted(date:.abbreviated,time:.shortened)).font(.subheadline).foregroundColor(t < Date() ? .red : brand) }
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
        }.navigationTitle("Sổ khách").navigationBarTitleDisplayMode(.inline).toolbar {
            ToolbarItem(placement:.navigationBarLeading) { PVBadge() }
            ToolbarItem(placement:.navigationBarTrailing) {
                Menu {
                    Button("Mở Zalo") { openZalo(.personal) }
                    ZaloWebLink()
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
                Image(systemName:icon).font(.title3.weight(.medium)).foregroundColor(color).frame(width:46,height:46)
                    .background(color.opacity(0.11),in:RoundedRectangle(cornerRadius:15,style:.continuous))
                Text(text).font(.caption.weight(.medium))
            }.frame(maxWidth:.infinity)
        }
    }
}
#endif
