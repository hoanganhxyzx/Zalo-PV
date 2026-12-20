import SwiftUI
import UniformTypeIdentifiers

struct AnswerCard:View {
    let reply:Reply
    var client:Client? = nil
    @State private var copied:String?
    var body:some View {
        let answer = reply.render(for:client)
        VStack(alignment:.leading,spacing:9) {
            Label(reply.title,systemImage:"sparkles").foregroundStyle(brand).font(.subheadline.bold())
            Text(answer).textSelection(.enabled)
            Button {
                UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:answer]],
                    options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(180)])
                copied = answer
            } label:{
                Label(copied == answer ? "Đã sao chép" : "Sao chép trả lời",systemImage:copied == answer ? "checkmark" : "doc.on.doc")
            }.buttonStyle(.bordered)
        }.padding(.vertical,4)
    }
}

struct QuickReply:View {
    @EnvironmentObject var s:Store
    @State var text = ""
    @State var client:UUID?
    var body:some View {
        let choices = Reply.suggestions(text,in:s.book.replies)
        Form {
            Section {
                TextField("Khách nhắn gì?",text:$text,axis:.vertical).lineLimit(2...6)
                HStack {
                    PasteButton(payloadType:String.self){ values in text = values.joined(separator:"\n") }
                    Spacer()
                    if !text.isEmpty { Button("Xóa nội dung") { text = "" }.buttonStyle(.borderless) }
                }
                Picker("Xưng hô",selection:$client) {
                    Text("Anh/chị").tag(nil as UUID?)
                    ForEach(s.book.customers) { c in Text(c.name).tag(Optional(c.id)) }
                }
            } footer:{Text("PV gợi ý trên máy từ 4.096 ký tự đầu. Bạn chọn câu, dán vào Zalo và tự bấm gửi.")}
            if !text.clean.isEmpty {
                Section("Gợi ý theo từ khóa") {
                    if choices.isEmpty { Text("Chưa có từ khóa khớp. Thêm từ khóa vào mẫu bên dưới.").foregroundStyle(.secondary) }
                    ForEach(choices) { reply in AnswerCard(reply:reply,client:client.flatMap{s.book.customer($0)}) }
                }
            }
            Section {
                NavigationLink { Replies(client:client.flatMap{s.book.customer($0)}) } label: {
                    Label("Mẫu trả lời và từ khóa",systemImage:"text.bubble")
                }
                if !s.book.replies.contains(where:{!($0.keywords ?? "").clean.isEmpty}) {
                    Button("Thêm 6 mẫu gợi ý bán hàng") { s.update { $0.replies += Reply.starter } }
                }
            }
        }.navigationTitle("Tự soạn trả lời").navigationBarTitleDisplayMode(.inline)
    }
}
