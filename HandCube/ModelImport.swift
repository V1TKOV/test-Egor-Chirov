import Foundation
import ZIPFoundation
import UniformTypeIdentifiers

enum ImportIssue: String, LocalizedError {
    case format="Выбери один файл USDZ, OBJ или ZIP. Если окно предлагает выбрать папку, скопируй файл в «Файлах» и нажми «Вставить файл»."
    case large="До 40 МБ на файл, до 160 МБ и 1024 записей после распаковки."
    case archive="Не удалось распаковать ZIP. Проверь, что архив целый и без пароля."
    case missing="В архиве нет OBJ или USDZ. Если модель внутри другого ZIP, выбери внутренний архив."
    case unsafe="Архив содержит недопустимые пути, ссылки или повторяющиеся файлы."
    case clipboard="Скопируй один файл USDZ, OBJ или ZIP в приложении «Файлы»."
    var errorDescription:String? { rawValue }
}

enum ModelShelf {
    static let directory=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Models",isDirectory:true)
    static let formats=["usdz","obj"]
    static let types:[UTType]=[UTType.usdz,UTType(filenameExtension:"obj",conformingTo:.data),UTType.zip].compactMap { $0 }
    static func layout(for file:URL?)->URL {
        directory.appendingPathComponent((file?.lastPathComponent ?? "satellite")+".layout")
    }
    static func name(_ file:URL)->String {
        file.pathExtension=="hpmodel" ? file.deletingPathExtension().lastPathComponent : file.lastPathComponent
    }
    static var files:[URL] {
        let list=(try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
        return list.filter { formats.contains($0.pathExtension.lowercased()) || $0.pathExtension=="hpmodel" }
            .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }
    static func resolve(_ file:URL) throws -> URL {
        guard file.pathExtension=="hpmodel" else { return file }
        let path=try String(contentsOf:file.appendingPathComponent("model.txt"),encoding:.utf8)
        let target=try ModelImport.destination(path,in:file.appendingPathComponent("files"))
        guard formats.contains(target.pathExtension.lowercased()) else { throw ImportIssue.format }
        return target
    }
}

// Keep the provider's URL only during the copy. A complete, chosen package
// becomes visible in the library in one move; cancelling drops the staging folder.
final class ModelImport:Identifiable {
    let id=UUID()
    private let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    private var payload:URL { folder.appendingPathComponent("files",isDirectory:true) }
    private(set) var models=[String]()
    static let limit=40*1024*1024
    static func prepare(_ file:URL) throws -> ModelImport {
        let job=ModelImport()
        try job.read(file)
        return job
    }
    deinit { try? FileManager.default.removeItem(at:folder) }
    static func destination(_ path:String,in root:URL) throws -> URL {
        let components=path.components(separatedBy:"/")
        guard components.count<=32,!path.contains(":"),!path.contains("\\"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") }) else { throw ImportIssue.unsafe }
        let url=root.appendingPathComponent(path).standardizedFileURL
        guard url.path.hasPrefix(root.standardizedFileURL.path+"/") else { throw ImportIssue.unsafe }
        return url
    }
    private func read(_ file:URL) throws {
        let access=file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        let info=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        let ext=file.pathExtension.lowercased()
        guard info.isRegularFile==true,info.isSymbolicLink != true,ModelShelf.formats.contains(ext) || ext=="zip",
              let count=info.fileSize,count>0 else { throw ImportIssue.format }
        guard count<=Self.limit else { throw ImportIssue.large }
        try FileManager.default.createDirectory(at:payload,withIntermediateDirectories:true)
        if ext=="zip" {
            do { try unpack(file) }
            catch let issue as ImportIssue { throw issue }
            catch { throw ImportIssue.archive }
        } else {
            try FileManager.default.copyItem(at:file,to:Self.destination(file.lastPathComponent,in:payload))
            models=[file.lastPathComponent]
        }
    }
    private func unpack(_ file:URL) throws {
        let zip=try Archive(url:file,accessMode:.read)
        let allowed=Set(ModelShelf.formats+["mtl","png","jpg","jpeg","tga","tif","tiff","bmp","heic","webp","exr","hdr","ktx","ktx2"])
        let fm=FileManager.default
        var remaining=Self.limit*4
        for (i,entry) in zip.enumerated() {
            guard i<1024 else { throw ImportIssue.large }
            if entry.type == .directory { continue }
            guard entry.type == .file else { throw ImportIssue.unsafe }
            var path=entry.path.replacingOccurrences(of:"\\",with:"/")
            while path.hasPrefix("./") { path.removeFirst(2) }
            let url=try Self.destination(path,in:payload)
            if path.hasPrefix("__MACOSX/") || url.lastPathComponent.hasPrefix("._") { continue }
            let ext=url.pathExtension.lowercased()
            guard allowed.contains(ext) else { continue }
            guard entry.uncompressedSize<=UInt64(min(Self.limit,remaining)) else { throw ImportIssue.large }
            let size=Int(entry.uncompressedSize)
            guard size>0 else { continue }
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            guard !fm.fileExists(atPath:url.path) else { throw ImportIssue.unsafe }
            var data=Data()
            let crc=try zip.extract(entry) { chunk in
                guard chunk.count<=size-data.count else { throw ImportIssue.large }
                data.append(chunk)
            }
            guard data.count==size,crc==entry.checksum else { throw ImportIssue.archive }
            try data.write(to:url,options:.withoutOverwriting)
            remaining-=size
            if ModelShelf.formats.contains(ext) { models.append(path) }
        }
        guard !models.isEmpty else { throw ImportIssue.missing }
        models.sort { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    func commit(_ choice:String,library:URL=ModelShelf.directory) throws -> URL {
        guard models.contains(choice) else { throw ImportIssue.missing }
        let model=try Self.destination(choice,in:payload)
        let fm=FileManager.default
        try fm.createDirectory(at:library,withIntermediateDirectories:true)
        try choice.write(to:folder.appendingPathComponent("model.txt"),atomically:true,encoding:.utf8)
        let raw=model.deletingPathExtension().lastPathComponent.trimmingCharacters(in:CharacterSet(charactersIn:". "))
        var base=String(raw.prefix(50))
        while base.utf8.count>175 { base.removeLast() }
        if base.isEmpty { base="Model" }
        var number=1
        while true {
            let label=base+(number==1 ? "" : " (\(number))")+"."+model.pathExtension.lowercased()
            let target=library.appendingPathComponent(label+".hpmodel",isDirectory:true)
            if !fm.fileExists(atPath:target.path) && !fm.fileExists(atPath:library.appendingPathComponent(label).path) {
                try fm.moveItem(at:folder,to:target)
                return target
            }
            number+=1
        }
    }
}
