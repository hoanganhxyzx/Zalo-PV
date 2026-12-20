import Foundation
@main struct Check {
    static func main() throws {
        let c = Client(name:"Ngọc Anh")
        var b = Book()
        b.put(c)
        b.add(Message(client:c.id,text:"Đơn áo xanh"))
        b.messages[0].audio = Data([0,1,2,3,4])
        let original = b.messages[0]
        for flag in [Flag.recalled,.removed] {
            b.messages[0].flag = flag
            assert(b.messages[0].hidden && b.messages[0].text == original.text)
        }
        b.messages[0].trashed = true
        b.messages[0].trashed = false
        assert(b.messages[0].flag == .removed)
        assert(c.name.finds("ngoc"))
        b.orders = [Order(client:c.id,title:"Áo",amount:130000,state:.paid),Order(client:c.id,title:"Mũ",amount:50000,state:.canceled)]
        assert(b.revenue(b.orders)==130000)
        let p = "kiểm thử bàn giao 2026"
        var data = try Transfer.seal(b,p)
        assert(data.range(of:Data(c.name.utf8)) == nil)
        assert((try? Transfer.open(data,p)) == b)
        assert((try? Transfer.open(data,"sai mật khẩu")) == nil)
        data[data.count-1] ^= 1
        assert((try? Transfer.open(data,p)) == nil)
        assert((try? Transfer.open(Data(),p)) == nil)
        b.remove(c.id)
        assert(b.orders.isEmpty && b.messages.isEmpty && b.customers.isEmpty)
        b.add(original)
        assert((try? b.encoded()) == nil)
        let img = URL(fileURLWithPath:"Icon.png")
        let item = try OriginalFile.prepare(img,name:"Ảnh thử.png")
        let zip = try item.container()
        try FileManager.default.copyItem(at:zip,to:URL(fileURLWithPath:"build/fixture.zip"))
        try FileManager.default.removeItem(at:item.file.deletingLastPathComponent())
        print("PASS storage, archive, deleted records, revenue, search, encrypted handover and invalid input")
    }
}
