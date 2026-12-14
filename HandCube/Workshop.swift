import ARKit
import SceneKit
import UIKit
import simd

final class Workshop {
    var assembly:Assembly?
    var shelf=true,loading=false
    var files:[URL]=[]
    var offset=0
    var message="",feedback=""
    var job=UUID()
    var active:[Int:PinchState]=[:]
    var armed=Set<Int>()
    var owner:Int?
    // Ray controls remain available on devices without scene depth.
    var start=SIMD3<Float>.zero
    var pair:SIMD3<Float>?
    var base=[simd_float4x4]()
    var range:Float=0.8
    let grip=AssemblyGrip()
    var pending:Assembly?
    let target=SurfaceTarget()
    func cancelPlacement() {
        pending=nil;target.clear();assembly?.root.isHidden=false;release()
    }
    func release() {
        owner=nil;active.removeAll();armed.removeAll();pair=nil;base=[];grip.reset()
    }
    func sync(_ ui:Workspace) {
        ui.toolFlags=[]
        if pending != nil {
            ui.toolHint="Укажи на пол или стол и сделай щипок"
            ui.toolRows=[[("cancelPlace","Отменить установку")]]
        } else if shelf || assembly==nil {
            ui.toolHint=loading ? "Открываю модель…" : (message.isEmpty ? "Импорт на старте  ·  Мои модели" : message)
            let names=["Демо · Спутник"]+files.map{ModelShelf.name($0)}
            offset=min(offset,((names.count-1)/3)*3)
            var rows=[[Workspace.Entry]]()
            for i in offset..<min(offset+3,names.count) {
                rows.append([("asset\(i)","\(i+1)   "+String(names[i].prefix(40)))])
            }
            var nav:[Workspace.Entry]=[]
            if offset>0 { nav.append(("prevShelf","← Назад")) }
            if assembly != nil { nav.append(("resumeParts","К сборке"));nav.append(("centerPart","Ко мне")) }
            if offset+3<names.count { nav.append(("nextShelf","Далее →")) }
            if !nav.isEmpty { rows.append(nav) }
            ui.toolRows=rows
        } else if let a=assembly {
            if !ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) { ui.toolFlags=[a.tool] }
            if a.multi { ui.toolFlags.insert("multi") }
            ui.toolHint=a.label+"  ·  "+(a.tool=="pick" ? "Щипок по детали" : "Два щипка — масштаб")
            if !feedback.isEmpty { ui.toolHint=feedback }
            ui.toolRows=[
                [("pick","Выбор"),("multi","Набор"),("shift","Двигать"),("spin","Вращать")],
                [("all","Все"),("none","Снять"),("smaller","−"),("bigger","+")],
                [("choosePart","№\(a.cursor+1)  "+String((a.parts[a.cursor].name ?? "").prefix(10))),("nextPart","Далее →"),("inPart","Ближе"),("outPart","Дальше")],
                [("undoPart","Отмена"),("resetParts","Собрать"),("savePart","Сохранить"),("shelf","Модели")]]
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                ui.toolHint=feedback.isEmpty ? a.label+"  ·  Левый щипок — набор" : feedback
                ui.toolRows=[
                    [("all","Вся модель"),("none","Снять выбор"),("hideParts","Скрыть")],
                    [("choosePart","№\(a.cursor+1)  "+String((a.parts[a.cursor].name ?? "").prefix(14))),("nextPart","Следующая →")],
                    [("undoPart","Отмена"),("resetParts","Собрать"),("savePart","Сохранить")],
                    [("centerPart","Переставить"),("shelf","Модели")]]
            }
        }
        ui.invalidate()
    }
}

extension StudioSession {
    func workAction(_ id:String) {
        let w=workshop
        w.release();w.feedback=""
        if id=="workshop" {
            leaveDriving();handGame.clear()
            w.files=ModelShelf.files
            workspace.activate(id);showGamePalette(reposition:true)
        } else if w.loading { return }
        else if id=="cancelPlace" { w.cancelPlacement() }
        else if id=="hideParts" { menuHidden=true;panel?.isHidden=true }
        else if id=="shelf" { w.shelf=true;w.message="Открытие другой модели заменит текущую сборку" }
        else if id=="resumeParts" { w.shelf=false }
        else if id=="prevShelf" { w.offset=max(0,w.offset-3) }
        else if id=="nextShelf" { w.offset+=3 }
        else if id=="centerPart",let a=w.assembly {
            beginPlacement(a);return
        } else if id=="savePart",let a=w.assembly {
            do { try a.saveLayout();w.feedback="Сборка сохранена на iPhone" }
            catch { w.feedback="Не удалось сохранить сборку" }
        } else if (id=="inPart" || id=="outPart"),let a=w.assembly,!a.selected.isEmpty,let camera=arView.pointOfView {
            let axis=a.root.simdConvertVector(SIMD3<Float>(0,0,id=="inPart" ? 0.04 : -0.04),from:camera)
            a.checkpoint();a.transform(a.snapshot,shift:axis)
        }
        else if id.hasPrefix("asset"),let index=Int(id.dropFirst(5)),index>=0,index<=w.files.count {
            let url:URL?=index==0 ? nil : w.files[index-1]
            w.loading=true
            let job=UUID();w.job=job
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let result=Result { try Assembly.load(url) }
                DispatchQueue.main.async {
                    guard let self,w.job==job else { return }
                    w.loading=false
                    guard self.workspace.page=="workshop",self.normalTracking,self.arView.pointOfView != nil else {
                        w.message="Повтори выбор после восстановления трекинга";w.sync(self.workspace);return
                    }
                    if case let .success(a)=result {
                        self.beginPlacement(a);return
                    } else { w.message="Проверь файл · до 400 деталей и 600 тыс. вершин" }
                    w.sync(self.workspace)
                }
            }
        } else { w.assembly?.action(id) }
        w.sync(workspace)
    }

    func toolHands(_ hands:[HandPose],time:TimeInterval) {
        let w=workshop
        defer { if w.owner==nil { desk.handles.end() } }
        lastHandTime=CACurrentMediaTime();beam.isHidden=true;dot.isHidden=true
        guard normalTracking,!wasRevealed,!cleanFrame,quickMenu==nil else { w.release();return }
        if workspace.page=="workshop" {
            if w.pending != nil { updatePlacement(hands,time:time);return }
            if !w.shelf,let a=w.assembly,ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                manipulate(a,hands: hands,time:time);return
            }
        }
        if w.owner==nil && updateGamePalette(hands,time:time) { w.release();return }
        let pointers=hands.filter{$0.canPinch}
        guard let h=pointers.first(where:{$0.identity==(w.owner ?? paletteRole ?? 2)}) ?? pointers.first,
              w.owner==nil || w.owner==h.identity,
              let (o,d)=ray(at:pointerCoordinates(h).1) else { w.release();return }
        let visible=Set(pointers.map{$0.identity})
        w.armed.formIntersection(visible);w.active=w.active.filter{visible.contains($0.key)}
        var down=Set<Int>()
        for p in pointers {
            let id=p.identity
            let state=w.active[id,default:PinchState()].update(ratio:Double(p.pinchRatio),time:time)
            if state==false { w.armed.insert(id) }
            if state==true && w.armed.contains(id) { down.insert(id) }
        }
        if w.owner != nil && !down.contains(h.identity) { w.release();return }
        let begin=w.owner==nil && down.contains(h.identity)
        func cursor(_ p:SIMD3<Float>) {
            dot.simdWorldPosition=p;dot.isHidden=false
            dot.geometry?.firstMaterial?.diffuse.contents=Orbit.mint
        }
        if workspace.page=="desktop" {
            if let point=desk.handles.update(desk,origin:o,ray:d,begin:begin) {
                cursor(point-d*0.006)
            } else if !desk.handles.active,let hit=desk.hit(o,d) {
                cursor(hit.0-d*0.006)
                if begin { desk.click(hit.1) }
            }
            if begin { w.owner=h.identity }
            return
        }
        guard let a=w.assembly,!w.shelf else { return }
        let hit=a.hit(o,d)
        cursor(hit?.1 ?? o+d*w.range)
        if begin {
            w.owner=h.identity
            if a.tool=="pick" {
                if let hit { w.feedback="";a.select(hit.0);w.sync(workspace) }
                return
            }
            guard !a.selected.isEmpty else { w.release();return }
            a.checkpoint();w.base=a.snapshot
            w.range=max(0.2,simd_distance(o,a.root.simdWorldPosition))
            w.start=a.root.simdConvertPosition(o+d*w.range,from:nil)
        }
        guard w.owner != nil,a.tool != "pick",!w.base.isEmpty else { return }
        let p=a.root.simdConvertPosition(o+d*w.range,from:nil)
        if let second=pointers.first(where:{$0.identity != h.identity && down.contains($0.identity)}),
           let (o2,d2)=ray(at:pointerCoordinates(second).1) {
            let vector=a.root.simdConvertPosition(o2+d2*w.range,from:nil)-p
            guard simd_length(vector)>0.04 else { return }
            if let first=w.pair {
                let scale=simd_length(vector)/simd_length(first)
                a.transform(w.base,scale:scale)
            } else { w.pair=vector;w.base=a.snapshot }
        } else if w.pair != nil {
            w.pair=nil;w.start=p;w.base=a.snapshot
        } else {
            let delta=p-w.start
            if a.tool=="shift" { a.transform(w.base,shift:delta) }
            else {
                let yaw=simd_quatf(angle:delta.x*6,axis:[0,1,0])
                let pitch=simd_quatf(angle: -delta.y*6,axis:[1,0,0])
                a.transform(w.base,rotation:yaw*pitch)
            }
        }
    }
}
