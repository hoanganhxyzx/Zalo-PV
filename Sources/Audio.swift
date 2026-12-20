import SwiftUI
import AVFoundation
import CallKit
import UniformTypeIdentifiers

enum AudioProblem:LocalizedError {
    case call, mic, unreadable, limit, space, notice
    var errorDescription:String? {
        switch self {
        case .notice: return "Chưa phát được thông báo. Kiểm tra loa và âm lượng trước khi ghi."
        case .call: return "Máy này đang có cuộc gọi. Hãy nhập bản ghi sau khi kết thúc."
        case .mic: return "Chưa dùng được mic. Kiểm tra quyền micrô trong Cài đặt và thử lại."
        case .unreadable: return "Không đọc được âm thanh. Hãy chọn tệp M4A, MP3 hoặc WAV phát được trên iPhone."
        case .limit: return "Tệp âm thanh tối đa 15 MB."
        case .space: return "Kho sắp đầy. Xuất bản sao và dọn dữ liệu trước khi ghi."
        }
    }
}
#if !PV_EXTENSION
@MainActor final class VoiceNotice:NSObject,AVSpeechSynthesizerDelegate {
    static let shared = VoiceNotice()
    let voice = AVSpeechSynthesizer()
    private var waiter:CheckedContinuation<Bool,Never>?
    private var active:ObjectIdentifier?
    func play(_ words:String) async -> Bool {
        guard waiter == nil, UIApplication.shared.applicationState == .active else {return false}
        let session = AVAudioSession.sharedInstance()
        guard session.outputVolume > 0, !CXCallObserver().calls.contains(where:{!$0.hasEnded}) else {return false}
        do {
            try session.setCategory(.playback,mode:.spokenAudio)
            try session.setActive(true)
        } catch {return false}
        let line = AVSpeechUtterance(string:words)
        line.voice = AVSpeechSynthesisVoice(language:"vi-VN")
        voice.delegate = self
        let key = ObjectIdentifier(line)
        active = key
        return await withCheckedContinuation { cont in
            waiter = cont
            voice.speak(line)
            DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
                guard self?.active == key else {return}
                self?.cancel()
            }
        }
    }
    func cancel() {
        guard let key = active else {return}
        voice.stopSpeaking(at:.immediate)
        complete(key,false)
    }
    private func complete(_ id:ObjectIdentifier,_ result:Bool) {
        guard active == id else {return}
        let task = waiter
        waiter = nil
        active = nil
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        task?.resume(returning:result)
    }
    nonisolated func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didFinish utterance:AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.complete(id,true) }
    }
    nonisolated func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didCancel utterance:AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.complete(id,false) }
    }
}

@MainActor final class Recorder:NSObject,ObservableObject,AVAudioRecorderDelegate {
    @Published var started:Date?
    @Published var waiting = false
    @Published var issue = ""
    @Published var progress = ""
    private var recorder:AVAudioRecorder?
    private var temp:URL?
    private var onSave:((Data,Date)->Bool)?
    private let calls = CXCallObserver()
    private var pending: UUID?
    private var ownsSession = false
    func begin(_ done:@escaping (Data,Date)->Bool) {
        guard !waiting, started == nil else {return}
        guard !calls.calls.contains(where:{!$0.hasEnded}) else {issue = AudioProblem.call.localizedDescription;return}
        issue = ""
        waiting = true
        progress = "Đang kiểm tra micrô"
        let token = UUID()
        pending = token
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { [weak self] allowed in
            Task { @MainActor in
                guard let self, self.pending == token else {return}
                defer { self.waiting = false; self.pending = nil }
                guard allowed else {self.issue = AudioProblem.mic.localizedDescription;return}
                guard UIApplication.shared.applicationState != .background else {return}
                do {
                    guard !self.calls.calls.contains(where:{!$0.hasEnded}) else {throw AudioProblem.call}
                    self.progress = "Đang phát thông báo"
                    let announced = await VoiceNotice.shared.play("Cuộc trao đổi này sắp được ghi âm.")
                    guard self.pending == token else {return}
                    guard announced else {throw AudioProblem.notice}
                    for second in (1...3).reversed() {
                        guard self.pending == token else {return}
                        self.progress = "Bắt đầu sau \(second) giây"
                        try await Task.sleep(nanoseconds:1_000_000_000)
                    }
                    guard self.pending == token, UIApplication.shared.applicationState == .active else {return}
                    guard !self.calls.calls.contains(where:{!$0.hasEnded}) else {throw AudioProblem.call}
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("PV-"+UUID().uuidString+".m4a")
                    self.temp = url
                    try session.setCategory(.record,mode:.default)
                    try session.setActive(true)
                    self.ownsSession = true
                    let rec = try AVAudioRecorder(url:url,settings:[
                        AVFormatIDKey:Int(kAudioFormatMPEG4AAC), AVSampleRateKey:24000.0,
                        AVNumberOfChannelsKey:1,AVEncoderBitRateKey:32000])
                    rec.delegate = self
                    guard rec.record(forDuration:1800) else { throw AudioProblem.mic }
                    self.recorder = rec
                    self.onSave = done
                    self.started = Date()
                } catch {self.issue = error.localizedDescription;self.cleanup()}
            }
        }
    }
    private func cleanup() {
        if ownsSession {
            try? AVAudioSession.sharedInstance().setActive(false, options:.notifyOthersOnDeactivation)
            ownsSession = false
        }
        if let file = temp {try? FileManager.default.removeItem(at:file)}
        temp = nil; started = nil; recorder = nil; onSave = nil
    }
    func finish() {
        if waiting {VoiceNotice.shared.cancel()}
        pending = nil
        waiting = false
        guard let rec = recorder, let start = started else {return}
        rec.delegate = nil
        rec.stop()
        defer {
            cleanup()
            if UIApplication.shared.applicationState == .active && !calls.calls.contains(where:{!$0.hasEnded}) {
                Task { _ = await VoiceNotice.shared.play("Đã dừng ghi âm.") }
            }
        }
        do {
            let bytes = try Data(contentsOf:rec.url)
            guard !bytes.isEmpty, try AVAudioPlayer(data:bytes).duration>0 else {throw AudioProblem.unreadable}
            if onSave?(bytes,start) != true {issue = "Không lưu được bản ghi. Kiểm tra dung lượng sổ."}
        } catch { issue = error.localizedDescription }
    }
    nonisolated func audioRecorderDidFinishRecording(_ recorder:AVAudioRecorder,successfully flag:Bool) {
        let id = ObjectIdentifier(recorder)
        Task { @MainActor [weak self] in
            guard let self, let active = self.recorder, ObjectIdentifier(active)==id else {return}
            self.finish()
        }
    }
}
struct AudioForm:View {
    @EnvironmentObject var s:Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var phase
    @StateObject private var mic = Recorder()
    let client:Client
    @State private var agreed = false
    @State private var title = ""
    @State private var picking = false
    var busy:Bool { mic.started != nil || mic.waiting }
    var body:some View {
        Form {
            Section {
                Person(c:client)
                TextField("Chủ đề trao đổi",text:$title)
                Toggle("Các bên đã đồng ý ghi và lưu",isOn:$agreed)
            }.disabled(busy)
            Section {
                if let start = mic.started {
                    HStack {
                        Image(systemName:"record.circle.fill")
                        Text("Đang ghi micrô")
                        Spacer()
                        Text(start,style:.timer).monospacedDigit()
                    }.foregroundColor(.red).font(.headline)
                    Button {mic.finish()} label:{Label("Dừng và lưu vào hồ sơ",systemImage:"stop.circle.fill")}.foregroundColor(.red)
                } else {
                    Button { begin() } label:{Label("Bắt đầu ghi micrô",systemImage:"mic.fill")}
                        .disabled(!agreed || mic.waiting)
                    if mic.waiting {
                        HStack { ProgressView(); Text(mic.progress).font(.subheadline) }
                        Button("Hủy ghi âm",role:.destructive){mic.finish()}.buttonStyle(.borderless)
                    }
                }
            } header:{Text("Ghi âm tại chỗ")} footer:{
                Text("Máy này phát lời báo trước khi ghi. Hãy bảo đảm mọi người nghe rõ. Chỉ dùng cho cuộc gặp hoặc cuộc gọi phát loa ngoài trên máy khác. Không ghi được hai chiều cuộc gọi Zalo trên cùng iPhone. Tự dừng và lưu sau 30 phút, khi bị gián đoạn hoặc khi rời ứng dụng.")
            }
            Section {
                Button {picking = true} label:{Label("Nhập bản ghi cuộc gọi",systemImage:"waveform.badge.plus")}.disabled(!agreed || busy)
            } footer:{Text("Chọn tệp âm thanh được phép lưu, tối đa 15 MB. Bản ghi thuộc hồ sơ khách và được đưa vào bản sao mã hóa.")}
            if !mic.issue.isEmpty { Text(mic.issue).foregroundStyle(.red) }
        }.navigationTitle("Bản ghi âm").navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(busy)
        .toolbar {Button("Đóng"){dismiss()}.disabled(busy)}
        .onChange(of:phase){ if $0 == .background {mic.finish()} }
        .onDisappear {mic.finish()}
        .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)){ note in
            if let t = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, t == AVAudioSession.InterruptionType.began.rawValue { mic.finish() }
        }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.audio]) { r in
            do {
                let url = try r.get()
                let bytes = try loadFile(url,limit:15*1024*1024)
                guard try AVAudioPlayer(data:bytes).duration>0 else {throw AudioProblem.unreadable}
                if s.update({$0.add(Message(client:client.id,text:title.clean.isEmpty ? "Bản ghi cuộc gọi" : title.clean,audio:bytes))}) {dismiss()}
            } catch StoreError.limit {mic.issue = AudioProblem.limit.localizedDescription}
              catch {mic.issue = AudioProblem.unreadable.localizedDescription}
        }
    }
    func begin() {
        guard let size = try? s.book.encoded().count, size < Book.limit-12*1024*1024 else { mic.issue = AudioProblem.space.localizedDescription;return }
        let label = title.clean.isEmpty ? "Ghi âm micrô" : title.clean
        mic.begin { bytes,start in
            let saved = s.update { $0.add(Message(client:client.id,text:label,audio:bytes,date:start)) }
            if saved {dismiss()}
            return saved
        }
    }
}
#endif
struct Playback:View {
    let data:Data
    @Environment(\.scenePhase) var phase
    @State private var player:AVAudioPlayer?
    @State private var error = ""
    var body:some View {
        VStack(alignment:.leading) {
            TimelineView(.periodic(from:.now,by:0.5)) { _ in
                let playing = player?.isPlaying ?? false
                Button { play() } label: {
                    HStack {
                        Label(playing ? "Tạm dừng" : "Nghe bản ghi",systemImage:playing ? "pause.circle.fill" : "play.circle.fill")
                        if let p = player { Text("\(Int(p.currentTime)) / \(Int(p.duration)) giây").font(.caption) }
                    }
                }.buttonStyle(.borderless)
            }
            if !error.isEmpty {Text(error).font(.caption)}
        }.onDisappear {player?.stop(); player = nil}.onChange(of:phase){if $0 != .active {player?.pause()}}
    }
    func play() {
        if let p = player, p.isPlaying { p.pause();return }
        do {
            guard !CXCallObserver().calls.contains(where:{!$0.hasEnded}) else {throw AudioProblem.call}
            try AVAudioSession.sharedInstance().setCategory(.playback,mode:.default)
            if player == nil {player = try AVAudioPlayer(data:data)}
            guard player?.play() == true else {throw AudioProblem.unreadable}
            error = ""
        } catch { self.error = error.localizedDescription }
    }
}
