import Foundation

// One book for the app and its share / Safari extensions. The App Group is used
// when the signing kept it; otherwise each part falls back to its own sandbox.
let pvGroup = "group.com.iosvn.zalopv.business"
let pvShared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:pvGroup)
let pvDefaults: UserDefaults = pvShared != nil ? (UserDefaults(suiteName:pvGroup) ?? .standard) : .standard
let pvLegacyStore = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("PV/store.json")
let pvStore = pvShared?.appendingPathComponent("PV/store.json") ?? pvLegacyStore
import CryptoKit
import CommonCrypto

enum Channel: String, CaseIterable, Codable { case personal = "Cá nhân", oa = "Zalo OA" }
enum Stage: String, CaseIterable, Codable { case lead = "Khách mới", care = "Đang tư vấn", vip = "Thân thiết", done = "Đã chốt" }
enum StateOfOrder: String, CaseIterable, Codable { case pending = "Chờ xử lý", sent = "Đang giao", paid = "Đã thu tiền", canceled = "Đã hủy" }
enum Flag: String, CaseIterable, Codable { case saved = "Đã lưu", recalled = "Thu hồi", removed = "Đã xóa" }

struct Client: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = "", phone = ""
    var channel = Channel.personal
    var stage = Stage.lead
    var owner = "", tag = "", notes = ""
    var reminder: Date?
    var updated = Date()
}
struct Message: Identifiable, Codable, Equatable {
    var id = UUID()
    var client: UUID
    var text: String
    var image: Data?
    var audio: Data?
    var date = Date()
    var flag = Flag.saved
    var trashed = false
    var hidden: Bool { flag != .saved || trashed }
}
struct Order: Identifiable, Codable, Equatable {
    var id = UUID()
    var client: UUID
    var title = ""
    var amount: Int64 = 0
    var state = StateOfOrder.pending
    var date = Date()
}
struct Reply: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var text: String
    var keywords:String? = nil
    static var starter:[Reply] { [
        Reply(title:"Giá sản phẩm",text:"Chào {tên}, bạn gửi giúp mình ảnh hoặc mã sản phẩm để mình kiểm tra giá nhé.",keywords:"giá, bao nhiêu tiền, bao nhiêu, nhiêu tiền, bn tiền, giá bn"),
        Reply(title:"Phí vận chuyển",text:"Bạn cho mình xin phường hoặc xã và tỉnh thành nhận hàng để mình kiểm tra phí giao nhé.",keywords:"phí ship, phí giao, tiền ship, vận chuyển, ship, giao hàng"),
        Reply(title:"Tồn kho",text:"Bạn cho mình xin mẫu, màu và số lượng cần mua để mình kiểm tra hàng nhé.",keywords:"còn hàng, còn màu, còn size, còn không, hết hàng, có sẵn"),
        Reply(title:"Tra đơn",text:"Bạn gửi giúp mình mã đơn để mình kiểm tra tình trạng giao hàng nhé.",keywords:"tra đơn, đơn tới đâu, mã vận đơn, chưa nhận được, bao giờ giao, khi nào giao"),
        Reply(title:"Đổi trả",text:"Mình đã nhận được yêu cầu của bạn. Bạn gửi giúp mình mã đơn và tình trạng sản phẩm để mình kiểm tra nhé.",keywords:"đổi trả, đổi hàng, trả hàng, hoàn tiền, bị lỗi, bảo hành"),
        Reply(title:"Chào hỏi",text:"Chào {tên}, bạn đang quan tâm sản phẩm nào để mình tư vấn ạ?",keywords:"xin chào, alo, hello, shop ơi, tư vấn")
    ] }
    private static func normalize(_ value:String) -> String {
        let raw = value.folding(options:[.diacriticInsensitive,.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"vi_VN"))
            .lowercased().replacingOccurrences(of:"đ",with:"d")
        return raw.split(whereSeparator:{!$0.isLetter && !$0.isNumber}).joined(separator:" ")
    }
    static func suggestions(_ text:String, in list:[Reply]) -> [Reply] {
        let message = " " + normalize(String(text.prefix(4096))) + " "
        var ranked:[(Int,Int,Reply)] = []
        for (i,reply) in list.enumerated() {
            guard let keys = reply.keywords else {continue}
            let phrases = keys.components(separatedBy:CharacterSet(charactersIn:",;\n")).map(normalize)
            let matches = phrases.filter { !$0.isEmpty && message.contains(" "+$0+" ") }
            if let score = matches.map({$0.count}).max() { ranked.append((score,i,reply)) }
        }
        ranked.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }
        return ranked.map { $0.2 }
    }
    func render(for c: Client?) -> String { text.replacingOccurrences(of:"{tên}",with:c?.name ?? "anh/chị") }
}
extension String {
    var clean: String { trimmingCharacters(in:.whitespacesAndNewlines) }
    func finds(_ q: String) -> Bool {
        q.clean.isEmpty || range(of:q.clean, options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"vi_VN")) != nil
    }
}
enum StoreError: LocalizedError {
    case malformed, limit, password, decrypt
    var errorDescription: String? {
        switch self {
        case .malformed: return "Dữ liệu không hợp lệ hoặc thuộc phiên bản khác."
        case .limit: return "Vượt giới hạn kho 64 MB. Hãy xuất bản sao và dọn ảnh không cần thiết."
        case .password: return "Mật khẩu cần từ 10 ký tự và tối đa 1024 byte."
        case .decrypt: return "Sai mật khẩu hoặc tệp bàn giao đã bị thay đổi."
        }
    }
}
struct Book: Codable, Equatable {
    static let limit = 64 * 1024 * 1024
    var version = 1
    var customers: [Client] = []
    var messages: [Message] = []
    var orders: [Order] = []
    var replies = Reply.starter + [
        Reply(title:"Chào khách",text:"Chào {tên}, mình có thể hỗ trợ gì cho bạn hôm nay?"),
        Reply(title:"Xác nhận đơn",text:"Cảm ơn {tên} đã đặt hàng. Bạn kiểm tra giúp mình thông tin nhận hàng nhé."),
        Reply(title:"Chăm sóc sau bán",text:"Chào {tên}, bạn đã nhận được hàng chưa? Nếu cần hỗ trợ, bạn nhắn mình nhé.")
    ]
    func customer(_ id: UUID) -> Client? { customers.first { $0.id == id } }
    mutating func put(_ c: Client) {
        customers.removeAll { $0.id == c.id }
        customers.insert(c,at:0)
    }
    mutating func add(_ m: Message) {
        messages.insert(m,at:0)
        if var c = customer(m.client) { c.updated=Date(); put(c) }
    }
    mutating func remove(_ id: UUID) {
        customers.removeAll { $0.id == id }
        orders.removeAll { $0.client == id }
        messages.removeAll { $0.client == id }
    }
    func revenue(_ list: [Order]) -> Int64 { list.filter { $0.state == .paid }.reduce(0) { $0 + $1.amount } }
    func checked() throws -> Self {
        let ids = Set(customers.map(\.id))
        guard version == 1, ids.count == customers.count,
              Set(orders.map(\.id)).count == orders.count,
              Set(messages.map(\.id)).count == messages.count,
              Set(replies.map(\.id)).count == replies.count,
              orders.count <= 100000,
              customers.allSatisfy({ !$0.name.clean.isEmpty }),
              orders.allSatisfy({ ids.contains($0.client) && (1...9999999999999).contains($0.amount) && !$0.title.clean.isEmpty }),
              messages.allSatisfy({ ids.contains($0.client) && (!$0.text.clean.isEmpty || $0.image != nil) && ($0.image?.count ?? 0) <= 5*1024*1024 && ($0.audio?.count ?? 0) <= 15*1024*1024 })
        else { throw StoreError.malformed }
        return self
    }
    func encoded() throws -> Data {
        let bytes = try JSONEncoder().encode(checked())
        guard bytes.count <= Book.limit else { throw StoreError.limit }
        return bytes
    }
    static func decode(_ data: Data) throws -> Book {
        guard data.count <= limit else { throw StoreError.limit }
        return try JSONDecoder().decode(Self.self,from:data).checked()
    }
}
enum Transfer {
    static let header = Data("ZPV1".utf8)
    static func key(_ password: String, _ salt: Data) throws -> SymmetricKey {
        let bytes = Array(password.precomposedStringWithCanonicalMapping.utf8)
        guard password.count >= 10, bytes.count <= 1024 else { throw StoreError.password }
        var output = [UInt8](repeating:0,count:32)
        let saltBytes = [UInt8](salt)
        let status = bytes.withUnsafeBytes { p in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.bindMemory(to:CChar.self).baseAddress, bytes.count,
                                 saltBytes, saltBytes.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                 600000, &output, 32)
        }
        guard status == kCCSuccess else { throw StoreError.decrypt }
        return SymmetricKey(data:output)
    }
    static func seal(_ book: Book, _ password: String) throws -> Data {
        let salt = Data((0..<16).map { _ in UInt8.random(in:0...255) })
        let box = try AES.GCM.seal(book.encoded(),using:key(password,salt),authenticating:header)
        guard let combined = box.combined else { throw StoreError.decrypt }
        return header + salt + combined
    }
    static func open(_ data: Data, _ password: String) throws -> Book {
        guard data.count > 48, data.count <= Book.limit + 48, data.prefix(4) == header else { throw StoreError.malformed }
        let k = try key(password, data.subdata(in:4..<20))
        let bytes: Data
        do { bytes = try AES.GCM.open(AES.GCM.SealedBox(combined:data.dropFirst(20)),using:k,authenticating:header) }
        catch { throw StoreError.decrypt }
        return try Book.decode(bytes)
    }
}
