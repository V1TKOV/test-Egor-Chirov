import SwiftUI
import UniformTypeIdentifiers

enum ModelShelf {
    static let directory = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Models",isDirectory:true)
    static let formats = ["usdz","obj"]
    static func layout(for file:URL?)->URL {
        let name=file?.lastPathComponent ?? "satellite"
        return directory.appendingPathComponent(name+".layout")
    }
    static var files:[URL] {
        ((try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? [])
            .filter { formats.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    static func store(_ url:URL) throws {
        let scoped=url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
        let ext=url.pathExtension.lowercased()
        guard info.isRegularFile==true,info.isSymbolicLink != true,formats.contains(ext),
              let bytes=info.fileSize,bytes>0,bytes<=40*1024*1024 else { throw CocoaError(.fileReadCorruptFile) }
        let fm=FileManager.default
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let base=String(url.deletingPathExtension().lastPathComponent.prefix(50)).trimmingCharacters(in:CharacterSet(charactersIn:". "))
        var i=1
        while true {
            let name=(base.isEmpty ? "Model" : base)+(i==1 ? "" : " (\(i))")
            let target=directory.appendingPathComponent(name).appendingPathExtension(ext)
            if !fm.fileExists(atPath:target.path) {
                try fm.copyItem(at:url,to:target)
                return
            }
            i+=1
        }
    }
}

struct ModelLibrary:View {
    @Environment(\.dismiss) private var dismiss
    @State private var files=ModelShelf.files
    @State private var importing=false
    @State private var failed=false
    @State private var removal:URL?
    var body:some View {
        NavigationStack {
            List {
                Section {
                    Button { importing=true } label:{ Label("Добавить из «Файлов»",systemImage:"plus.circle.fill") }
                } footer:{
                    Text("Скачай USDZ или OBJ в Safari и добавь сюда. До 40 МБ. Для текстур выбирай USDZ. Для разборки нужны отдельные сетки в модели.")
                }
                Section("На iPhone · \(files.count)") {
                    Label("Демо · Спутник",systemImage:"cube.transparent")
                    ForEach(files,id:\.self) { url in
                        Label(url.lastPathComponent,systemImage:"cube")
                            .swipeActions { Button("Удалить",role:.destructive){ removal=url } }
                    }
                }
                Section("Как работать") {
                    Text("В «Мастерской» выбери модель. Направь указательный палец на пол или стол и подтверди щипком. На телефоне можно дважды коснуться места.")
                    Text("С LiDAR возьми модель правой рукой и вращай кисть. Для выбора деталей сначала зажми левый щипок и правой щипай детали. Отпусти левую, возьми группу правой и добавь левый захват для масштаба.")
                    Text("Четыре квадрата возвращают меню. «Сохранить» запоминает сборку, исходный файл остаётся как был. Без LiDAR используй луч и кнопки.")
                }
            }.navigationTitle("Мои модели")
            .toolbar { Button("Готово"){ dismiss() } }
            .fileImporter(isPresented:$importing,allowedContentTypes:ModelShelf.formats.compactMap{UTType(filenameExtension:$0)}) { result in
                do { try ModelShelf.store(result.get()); files=ModelShelf.files } catch { failed=true }
            }
            .alert("Не удалось обработать файл",isPresented:$failed){ Button("OK"){} }
            .confirmationDialog("Удалить копию из приложения?",isPresented:Binding(get:{removal != nil},set:{if !$0 { removal=nil }}),titleVisibility:.visible) {
                Button("Удалить",role:.destructive) {
                    if let removal { do { try FileManager.default.removeItem(at:removal);try? FileManager.default.removeItem(at:ModelShelf.layout(for:removal));files=ModelShelf.files } catch { failed=true } }
                }
            }
        }.tint(.mint)
    }
}
