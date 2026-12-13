import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ModelFilePicker:UIViewControllerRepresentable {
    let picked:(URL?)->Void
    func makeCoordinator()->Delegate { Delegate(picked) }
    func makeUIViewController(context:Context)->UIDocumentPickerViewController {
        let picker=UIDocumentPickerViewController(forOpeningContentTypes:ModelShelf.types,asCopy:true)
        picker.allowsMultipleSelection=false
        picker.delegate=context.coordinator
        return picker
    }
    func updateUIViewController(_ vc:UIDocumentPickerViewController,context:Context) {}
    final class Delegate:NSObject,UIDocumentPickerDelegate {
        let picked:(URL?)->Void
        init(_ picked:@escaping (URL?)->Void) { self.picked=picked }
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController) { picked(nil) }
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]) { picked(urls.first) }
    }
}

struct ModelLibrary:View {
    @Environment(\.dismiss) private var dismiss
    @State private var files=ModelShelf.files
    @State private var importing=false
    @State private var busy=false
    @State private var pending:ModelImport?
    @State private var status=""
    @State private var issue=""
    @State private var removal:URL?

    private func accept(_ result:Result<ModelImport,Error>) {
        busy=false
        switch result {
        case .failure(let error): issue=error.localizedDescription
        case .success(let job):
            if job.models.count==1,let first=job.models.first { save(job,first) }
            else { pending=job }
        }
    }
    private func save(_ job:ModelImport,_ path:String) {
        do {
            let url=try job.commit(path)
            files=ModelShelf.files
            status="Добавлено · "+ModelShelf.name(url)
            if let first=job.skipped.first {
                status+="\nПропущены ссылки или повторы (\(job.skipped.count)) · \(first.prefix(90))"
            }
        } catch { issue=error.localizedDescription }
        pending=nil
    }
    private func read(_ url:URL) {
        busy=true;status=""
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try ModelImport.prepare(url) }
            DispatchQueue.main.async { accept(result) }
        }
    }
    private func paste() {
        let providers=UIPasteboard.general.itemProviders
        guard providers.count==1,let provider=providers.first else { issue=ImportIssue.clipboard.localizedDescription;return }
        busy=true;status=""
        if let type=ModelShelf.types.first(where:{provider.hasItemConformingToTypeIdentifier($0.identifier)}) {
            provider.loadFileRepresentation(forTypeIdentifier:type.identifier) { url,error in
                // The provider removes the temporary copy on return from this block.
                let result=Result { () throws -> ModelImport in
                    guard let url else { throw error ?? ImportIssue.clipboard }
                    return try ModelImport.prepare(url)
                }
                DispatchQueue.main.async { accept(result) }
            }
        } else if let file=UIPasteboard.general.url,file.isFileURL { read(file) }
        else { busy=false;issue=ImportIssue.clipboard.localizedDescription }
    }
    var body:some View {
        NavigationStack {
            List {
                Section {
                    if busy { ProgressView("Импорт модели…") }
                    else if let job=pending {
                        Text("Выбери одну модель из ZIP").font(.headline)
                        ForEach(job.models,id:\.self) { path in
                            Button { save(job,path) } label:{ Label(path,systemImage:"cube") }
                        }
                        Button("Отмена",role:.cancel){ pending=nil }
                    } else {
                        Button { importing=true } label:{ Label("Выбрать файл",systemImage:"doc.badge.plus") }
                        Button { paste() } label:{ Label("Вставить файл",systemImage:"doc.on.clipboard") }
                        if !status.isEmpty { Label(status,systemImage:"checkmark.circle").foregroundStyle(.green) }
                    }
                } footer:{
                    Text("USDZ, OBJ или ZIP до 40 МБ. Для OBJ с материалами выбери исходный ZIP. Если выбор файла не работает, нажми «Скопировать» в «Файлах», затем «Вставить файл» здесь.")
                }
                Section("На iPhone · \(files.count)") {
                    Label("Демо · Спутник",systemImage:"cube.transparent")
                    ForEach(files,id:\.self) { url in
                        Label(ModelShelf.name(url),systemImage:"cube")
                            .swipeActions { Button("Удалить",role:.destructive){ removal=url } }
                    }
                }
                Section("Как работать") {
                    Text("В «Мастерской» выбери модель. Направь указательный палец на пол или стол и подтверди щипком. На телефоне можно дважды коснуться места.")
                    Text("С LiDAR возьми модель правой рукой и вращай кисть. Для выбора деталей сначала зажми левый щипок и правой щипай детали. Отпусти левую, возьми группу правой и добавь левый захват для масштаба.")
                    Text("Четыре квадрата возвращают меню. «Сохранить» запоминает сборку, исходный файл остаётся как был. Без LiDAR используй луч и кнопки.")
                }
            }.navigationTitle("Мои модели")
            .toolbar { Button("Готово"){ dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
            .sheet(isPresented:$importing) {
                ModelFilePicker { url in
                    importing=false
                    if let url { read(url) }
                }
            }
            .alert("Не удалось обработать файл",isPresented:Binding(get:{!issue.isEmpty},set:{if !$0 { issue="" }})) {
                Button("OK"){ issue="" }
            } message:{ Text(issue) }
            .confirmationDialog("Удалить копию из приложения?",isPresented:Binding(get:{removal != nil},set:{if !$0 { removal=nil }}),titleVisibility:.visible) {
                Button("Удалить",role:.destructive) {
                    if let removal { do { try FileManager.default.removeItem(at:removal);try? FileManager.default.removeItem(at:ModelShelf.layout(for:removal));files=ModelShelf.files } catch { issue=error.localizedDescription } }
                }
            }
        }.tint(.mint)
    }
}
