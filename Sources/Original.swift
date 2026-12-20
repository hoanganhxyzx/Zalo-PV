import Foundation
import CryptoKit
import zlib

enum MediaFailure:LocalizedError {
    case tooBig, invalid, modified
    var errorDescription:String? {
        switch self {
        case .tooBig: return "Chọn tệp có dung lượng dưới 2 GB."
        case .invalid: return "Không thể đọc tệp. Thử chọn bản gốc từ ứng dụng Tệp."
        case .modified: return "Tệp thay đổi trong lúc đọc. Hãy chọn lại."
        }
    }
}
private extension Data {
    mutating func u16(_ n:UInt16) {
        var v = n.littleEndian
        Swift.withUnsafeBytes(of:&v) { append(contentsOf:$0) }
    }
    mutating func u32(_ n:UInt32) {
        var v = n.littleEndian
        Swift.withUnsafeBytes(of:&v) { append(contentsOf:$0) }
    }
}
struct OriginalFile: Identifiable {
    let id = UUID()
    let file:URL
    let count:UInt32
    let digest:String
    let crc:UInt32
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PVSend",isDirectory:true)
    static func prepare(_ src:URL, name:String? = nil) throws -> OriginalFile {
        let access = src.startAccessingSecurityScopedResource()
        defer { if access {src.stopAccessingSecurityScopedResource()} }
        let info = try src.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        guard info.isRegularFile == true, let size = info.fileSize, size > 0 else {throw MediaFailure.invalid}
        guard size < 2000000000 else {throw MediaFailure.tooBig}
        let dir = folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var complete = false
        defer { if !complete {try? FileManager.default.removeItem(at:dir)} }
        var safe = (name ?? src.lastPathComponent).components(separatedBy:CharacterSet(charactersIn:"\\/:").union(.controlCharacters)).joined(separator:"_")
        if safe.isEmpty || safe.hasPrefix(".") || safe.utf8.count > 206 {safe = "Media." + src.pathExtension}
        let target = dir.appendingPathComponent(safe)
        guard FileManager.default.createFile(atPath:target.path,contents:nil) else {throw MediaFailure.invalid}
        let input = try FileHandle(forReadingFrom:src)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo:target)
        defer { try? output.close() }
        var hash = SHA256()
        var check: uLong = 0
        var written = 0
        while let bytes = try input.read(upToCount:1024*1024), !bytes.isEmpty {
            written += bytes.count
            guard written <= size else {throw MediaFailure.modified}
            hash.update(data:bytes)
            check = bytes.withUnsafeBytes { p in
                crc32(check,p.bindMemory(to:Bytef.self).baseAddress,uInt(bytes.count))
            }
            try output.write(contentsOf:bytes)
        }
        try output.synchronize()
        guard written == size else {throw MediaFailure.modified}
        complete = true
        return OriginalFile(file:target,count:UInt32(written),digest:hash.finalize().map{String(format:"%02x",$0)}.joined(),crc:UInt32(check))
    }

    // Single-file ZIP with method STORE. This keeps the exact media bytes and
    // lets the recipient verify the extracted file even across share targets.
    func container() throws -> URL {
        let archive = file.appendingPathExtension("zip")
        if FileManager.default.fileExists(atPath:archive.path) {return archive}
        let name = Data(file.lastPathComponent.precomposedStringWithCanonicalMapping.utf8)
        var common = Data()
        common.u16(20); common.u16(0x800); common.u16(0)
        common.u16(0); common.u16(33)
        common.u32(crc); common.u32(count); common.u32(count)
        common.u16(UInt16(name.count)); common.u16(0)
        var local = Data()
        local.u32(0x04034b50); local.append(common); local.append(name)
        var central = Data()
        central.u32(0x02014b50); central.u16(20); central.append(common)
        central.u16(0); central.u16(0); central.u16(0); central.u32(0); central.u32(0); central.append(name)
        var end = Data()
        end.u32(0x06054b50); end.u16(0); end.u16(0); end.u16(1); end.u16(1)
        end.u32(UInt32(central.count)); end.u32(UInt32(local.count)+count); end.u16(0)
        let temp = file.deletingLastPathComponent().appendingPathComponent(".handover")
        defer { try? FileManager.default.removeItem(at:temp) }
        try local.write(to:temp)
        let out = try FileHandle(forWritingTo:temp)
        defer {try? out.close()}
        try out.seekToEnd()
        let input = try FileHandle(forReadingFrom:file)
        defer {try? input.close()}
        var hash = SHA256()
        while let part = try input.read(upToCount:1024*1024), !part.isEmpty {
            hash.update(data:part)
            try out.write(contentsOf:part)
        }
        let actual = hash.finalize().map{String(format:"%02x",$0)}.joined()
        guard actual == digest else {throw MediaFailure.modified}
        try out.write(contentsOf:central)
        try out.write(contentsOf:end)
        try out.synchronize()
        try FileManager.default.moveItem(at:temp,to:archive)
        return archive
    }
}
