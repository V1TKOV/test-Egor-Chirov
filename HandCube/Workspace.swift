import UIKit

// Layout, drawing and ray hit testing share exactly the same list of tiles.
final class Workspace {
    typealias Control = (String,CGRect,String)
    typealias Entry = (String,String)
    var toolRows:[[Entry]]=[[("shelf","Мои модели")]]
    var toolHint="",deskHint="",deskControl=false,liveMask=true
    var toolFlags=Set<String>()
    var onChange:(()->Void)?
    private(set) var revision=0
    private(set) var page="home"
    var beamGain:CGFloat=2.4, leftRayAngle:Double=55, rightRayAngle:Double = -55
    var nightVision=false, deletingObjects=false, gridVisible=true, footTracking=false
    var deleteAllArmed=false, gravityEnabled=false, neon=false
    var objectCount=0, drawingColor=0, drawingWidth=1
    var wallLabel="К стене", gameInfo="", drawingInfo="Соедини пальцы, чтобы начать штрих"
    var defenseInfo="Осмотри свободную поверхность. Наводи кисть и удерживай щипок."
    var advanced=false
    func invalidate() { revision+=1; onChange?() }
    func activate(_ id:String) {
        guard ["workshop","desktop","home","game","draw","settings","system","defense","drive","helicopter","advanced"].contains(id) else { return }
        advanced = id == "advanced"
        page = advanced ? "settings" : id
        invalidate()
    }

    private func rows(_ zoom:CGFloat,_ gap:CGFloat) -> [[Entry]] {
        switch page {
        case "workshop": return toolRows
        case "desktop":
            return [[("scanPC","Сканировать QR"),("stopPC","Отключить")],
                    [("centerPC","Перед собой"),("smallerPC","Меньше"),("largerPC","Больше")],
                    [("controlPC","Клики щипком"),("gameHide","Скрыть меню")],
                    [("previewPC","Прямой просмотр ↔ 3D")]]
        case "home":
            return [[("game","Песочница"),("draw","Рисование"),("defense","Защита комнаты")],
                    [("remoteCar","Машинка"),("helicopter","Вертолёт"),("nightVision",nightVision ? "Камера" : "LiDAR")],
                    [("workshop","Мастерская"),("desktop","Экран ПК"),("youtube","YouTube"),("spotify","Spotify")],
                    [("forest","Лес"),("lake","Озеро"),("winter","Альпы"),("camera","Камера")]]
        case "game":
            return [[("gameSpawn","Куб"),("gameSphere","Шар"),("gameStar","Звезда")],
                    [("gameDumbbell","Гантель"),("gameRing","Кольцо"),("gameHide","Скрыть палитру")],
                    [("gravity","Гравитация"),("gameFeet","Ноги"),("gameGrid","Сетка")],
                    [("gameDeleteMode",deletingObjects ? "Отменить выбор" : "Удалить один"),("gameDeleteAll",deleteAllArmed ? "Подтвердить удаление" : "Удалить все · \(objectCount)")]]
        case "draw":
            return [[("ink0","Голубой"),("ink1","Розовый"),("ink2","Жёлтый")],
                    [("ink3","Зелёный"),("ink4","Белый"),("ink5","Сиреневый")],
                    [("brush0","6 мм"),("brush1","12 мм"),("brush2","24 мм")],
                    [("drawingUndo","Отменить"),("redo","Вернуть"),("glow","Неон")]]
        case "drive":
            return [[("driveResume","Продолжить")],[("remoteCar","Поставить перед собой")]]
        case "helicopter":
            return [[("heliFly","Летать")],[("heliLand","Посадка · C"),("heliRecall","На старт · D")],[("heliPlace","Перенести площадку")]]
        case "defense": return [[("defenseStart","Начать игру")]]
        case "settings" where advanced:
            return [[("zoomDown","Экран −"),("zoomUp","Экран +"),("gapDown","Ближе"),("gapUp","Дальше")],
                    [("leftRayLess","Левая −5°"),("leftRayMore","Левая +5°"),("rightRayLess","Правая −5°"),("rightRayMore","Правая +5°")],
                    [("beamDown","Луч −"),("beamUp","Луч +"),("beamReset","Сброс луча")],
                    [("resetOptics","Сброс экрана"),("settings","Назад")]]
        case "settings":
            return [[("color","Акцент"),("size","Размер окна")],[("cursorColor","Цвет луча"),("cursorSize","Точка")],[("advanced","Окуляры и направление лучей")],[("mask","Перекрытие · ARKit")]]
        default:
            return [[("sysBring","Перед собой"),("sysWall",wallLabel)],[("sysReposition","Закрепить заново"),("sysHide","Скрыть")],[("showcase","Чистый кадр")]]
        }
    }

    func controls(eyeZoom:CGFloat,separation:CGFloat,directTouch:Bool,cursorSize:CGFloat)->[Control] {
        var result:[Control]=[]
        func row(_ entries:[Entry],_ y:CGFloat,_ height:CGFloat) {
            let width=1140/CGFloat(entries.count)
            for (i,entry) in entries.enumerated() {
                result.append((entry.0,CGRect(x:38+CGFloat(i)*width,y:y,width:width-16,height:height),entry.1))
            }
        }
        let layout=rows(eyeZoom,separation)
        let step=min(155,452/CGFloat(layout.count))
        let top=page=="defense" ? CGFloat(350) : 126
        for (i,entries) in layout.enumerated() { row(entries,top+CGFloat(i)*step,step-14) }
        var dock:[Entry]=[("home","Студия"),("settings","Вид"),("system","Окно")]
        if advanced { dock.remove(at:1) }
        row(dock,594,82)
        return result
    }
    func control(at pixel:CGPoint,eyeZoom:CGFloat,separation:CGFloat,directTouch:Bool,cursorSize:CGFloat)->String? {
        controls(eyeZoom:eyeZoom,separation:separation,directTouch:directTouch,cursorSize:cursorSize).first{$0.1.contains(pixel)}?.0
    }
    private let symbols=["home":"circle.hexagongrid.fill","settings":"slider.horizontal.3","system":"macwindow","game":"cube.transparent","draw":"scribble.variable","defense":"shield.fill","remoteCar":"car.side.fill","helicopter":"airplane","nightVision":"viewfinder","youtube":"play.rectangle.fill","spotify":"music.note","gameSpawn":"cube","gameSphere":"circle.fill","gameRing":"circle","gameStar":"star.fill","gameDumbbell":"dumbbell.fill","drawingUndo":"arrow.uturn.backward","redo":"arrow.uturn.forward","glow":"sparkles","showcase":"viewfinder","sysHide":"eye.slash","sysBring":"arrow.down.forward.and.arrow.up.backward","gravity":"arrow.down","gameGrid":"grid","gameFeet":"shoeprints.fill"]
    func render(hover:String?,accent:UIColor,eyeZoom:CGFloat,separation:CGFloat,directTouch:Bool,cursorSize:CGFloat)->UIImage {
        let format=UIGraphicsImageRendererFormat()
        format.scale=1
        let titles=["workshop":"Мастерская","desktop":"Экран ПК","home":"HandPanel","game":"Песочница","settings":"Настройки","system":"Окно","draw":"Рисование","drive":"Машинка","helicopter":"Вертолёт","defense":"Защита комнаты"]
        let hints=["workshop":toolHint,"desktop":deskHint,"home":"Выбери режим лучом и сделай щипок","game":"Щипок — взять   /   Ладонь — толкнуть","draw":drawingInfo,"system":"Двойное касание экрана вернёт управление","drive":"Пульт B · стик и курки","helicopter":"Пульт B · стик и курки"]
        let metrics="Экран \(Int(100*eyeZoom))%   /   Центры \(Int(100+200*separation))%   /   Лучи \(Int(leftRayAngle))°  \(Int(rightRayAngle))°   ×\(String(format:"%.1f",Double(beamGain)))"
        let subtitle=advanced ? metrics : hints[page] ?? ""
        let items=controls(eyeZoom:eyeZoom,separation:separation,directTouch:directTouch,cursorSize:cursorSize)
        let active=["mask":liveMask,"controlPC":deskControl,"gameGrid":gridVisible,"gravity":gravityEnabled,"gameFeet":footTracking,"glow":neon,"nightVision":nightVision,"gameDeleteMode":deletingObjects]
        let inks:[UIColor]=[.systemCyan,.systemPink,.systemYellow,.systemGreen,.white,.systemPurple]
        return UIGraphicsImageRenderer(size:CGSize(width:1200,height:700),format:format).image { _ in
            Orbit.plate(CGRect(x:3,y:3,width:1194,height:694),Orbit.night,46,edge:accent.withAlphaComponent(0.45))
            Orbit.label(titles[self.page] ?? "",CGRect(x:44,y:14,width:900,height:58),48,.white,weight:.bold,left:true)
            Orbit.label(subtitle,CGRect(x:46,y:75,width:1080,height:36),26,Orbit.muted,left:true)
            Orbit.icon("circle.hexagongrid.fill",CGRect(x:1090,y:30,width:61,height:61),accent)
            if self.page=="defense" {
                let style=NSMutableParagraphStyle();style.alignment = .center
                (self.defenseInfo as NSString).draw(in:CGRect(x:66,y:122,width:1068,height:215),withAttributes:[.font:UIFont.systemFont(ofSize:29,weight:.medium),.foregroundColor:Orbit.muted,.paragraphStyle:style])
            }
            for (id,r,title) in items {
                let dock=r.minY>=590
                let selected=(self.page=="workshop" && self.toolFlags.contains(id)) || id==self.page || active[id]==true || id=="ink\(self.drawingColor)" || id=="brush\(self.drawingWidth)"
                let danger=id.hasPrefix("gameDelete")
                let tint=danger ? Orbit.rose : accent
                let fill=hover==id ? tint : (selected ? tint.withAlphaComponent(0.22) : (dock ? Orbit.night : Orbit.panel))
                let ink:UIColor=hover==id ? Orbit.night : (selected || danger ? tint : .white)
                Orbit.plate(r,fill,24,edge:selected ? tint : Orbit.tile)
                var box=r.insetBy(dx:20,dy:0)
                let mark=CGRect(x:r.minX+24,y:r.midY-20,width:40,height:40)
                if id.hasPrefix("ink"),let i=Int(id.dropFirst(3)),inks.indices.contains(i) {
                    Orbit.plate(mark,inks[i],20,edge:Orbit.night)
                } else if let symbol=self.symbols[id] {
                    Orbit.icon(symbol,mark,hover==id ? Orbit.night : (dock ? ink : Orbit.lilac))
                }
                let hasMark=self.symbols[id] != nil || id.hasPrefix("ink")
                if hasMark { box.origin.x+=62;box.size.width-=62 }
                Orbit.label(title,box,dock ? 30 : 36,ink,weight:.semibold,left:hasMark && r.width<600)
            }
        }
    }
}
