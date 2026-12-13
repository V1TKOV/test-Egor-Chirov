import SwiftUI

enum StudioRoute: String, CaseIterable, Identifiable {
    case workshop, desktop, home, forest, lake, winter, draw, game, defense, remoteCar, helicopter, nightVision, youtube, spotify, controller
    var id: String { rawValue }
    var info: (String, String, String) {
        switch self {
        case .forest: return ("Лес","Туманные сосны","tree.fill")
        case .lake: return ("Озеро","Рассвет на воде","water.waves")
        case .winter: return ("Альпы","Лаго-д’Изола","mountain.2.fill")
        case .home: return ("Пространство", "Все инструменты", "viewfinder")
        case .workshop: return ("Мастерская","Сборка и детали","cube.transparent")
        case .desktop: return ("Экран ПК","По QR через Wi-Fi","desktopcomputer")
        case .draw: return ("Рисование", "Щипок в воздухе", "scribble.variable")
        case .game: return ("Песочница", "Физика предметов", "cube.transparent.fill")
        case .defense: return ("Защита комнаты", "Три волны", "shield.lefthalf.filled")
        case .remoteCar: return ("Машинка", "Пульт B", "car.side.fill")
        case .helicopter: return ("Вертолёт", "Пульт B", "airplane")
        case .nightVision: return ("LiDAR", "Карта комнаты", "sensor.tag.radiowaves.forward.fill")
        case .youtube: return ("YouTube", "Видео", "play.rectangle.fill")
        case .spotify: return ("Spotify", "Музыка", "music.note")
        case .controller: return ("Проверка пульта", "Стик и кнопки", "gamecontroller.fill")
        }
    }
}

private struct Ribbon: View {
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0/24, paused: reduce)) { clock in
            Canvas { context, size in
                let phase = reduce ? 0.0 : clock.date.timeIntervalSinceReferenceDate * 0.45
                let unit = min(size.width / 300, size.height / 190)
                context.translateBy(x: size.width * 0.56, y: size.height * 0.5)
                context.scaleBy(x: unit, y: unit)
                context.rotate(by: .degrees(-24))
                for i in 0..<115 {
                    let t = Double(i) / 114
                    var pen = context
                    let a = t * 2 * Double.pi
                    pen.translateBy(x: 103*cos(a), y: 39*sin(a)+17*sin(3*a+phase))
                    pen.rotate(by: .radians(a + 0.55*sin(phase+a*2)))
                    let r = 28+10*cos(phase+3*a)
                    let shape = Path(ellipseIn: CGRect(x:-r,y:-40,width:r*2,height:80))
                    let hue = 0.73 + 0.095*sin(a+phase)
                    pen.stroke(shape, with: .color(Color(hue:hue,saturation:0.52,brightness:1).opacity(0.82)), lineWidth:1.4)
                }
            }
        }.accessibilityHidden(true)
    }
}

struct StudioHome: View {
    @State private var library=false
    let launch: (StudioRoute, Bool) -> Void
    @AppStorage("studio.stereo") private var stereo = false
    @Environment(\.dynamicTypeSize) var type
    private let lime = Color(red:0.81,green:1,blue:0.38)
    private let panel = Color(red:0.105,green:0.105,blue:0.14)
    private func open(_ route: StudioRoute) {
        UIImpactFeedbackGenerator(style:.light).impactOccurred()
        launch(route,stereo)
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack {
                    Image(systemName:"circle.hexagongrid.fill").foregroundStyle(lime)
                    Text("HandPanel").font(.title2.bold())
                    Spacer()
                    Button { open(.controller) } label: {
                        Image(systemName:"gamecontroller.fill").frame(width:48,height:44).background(panel,in:Capsule())
                    }.accessibilityLabel("Проверка пульта")
                }
                Picker("Экран",selection:$stereo) {
                    Text("Телефон · AR").tag(false)
                    Text("Очки · VR").tag(true)
                }.pickerStyle(.segmented)
                Button { open(.home) } label: {
                    VStack(alignment:.leading,spacing:8) {
                        Ribbon().frame(height:165)
                        HStack {
                            Text("Войти в студию").font(.title2.bold())
                            Spacer()
                            Image(systemName:"arrow.up.right").font(.title3.bold())
                        }.foregroundStyle(.black).padding(16).background(lime,in:RoundedRectangle(cornerRadius:19))
                    }.padding(10).background(LinearGradient(colors:[Color(red:0.19,green:0.15,blue:0.31),panel],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:28))
                }
                group("Инструменты",[.workshop,.desktop])
                Button { library=true } label:{
                    HStack {
                        Label("Мои модели",systemImage:"folder.fill").foregroundStyle(lime)
                        Spacer()
                        Text("Импорт USDZ и OBJ").font(.footnote)
                        Image(systemName:"chevron.right")
                    }.padding().background(panel,in:RoundedRectangle(cornerRadius:18))
                }.sheet(isPresented:$library){ ModelLibrary() }
                group("Быстрый запуск",[.draw,.game,.defense,.nightVision])
                group("Окружение · LiDAR",[.forest,.lake,.winter])
                Text("Смотри вокруг с места. При приближении к препятствию вернётся камера. Стекло и предметы вне поля зрения могут остаться незамеченными.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                group("Пульт B",[.remoteCar,.helicopter])
                group("Медиа",[.youtube,.spotify])
                Text("Щипок открывает меню в комнате. Для чистого кадра нажми значок видоискателя. Двойное касание вернёт управление.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:700).padding(18).frame(maxWidth:.infinity)
        }.background(Color(red:0.04,green:0.04,blue:0.06).ignoresSafeArea())
        .buttonStyle(.plain).preferredColorScheme(.dark)
    }
    private func group(_ title:String,_ modes:[StudioRoute]) -> some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:type.isAccessibilitySize ? 1 : 2),spacing:10) {
                ForEach(modes) { mode in
                    let info=mode.info
                    Button { open(mode) } label: {
                        VStack(alignment:.leading,spacing:6) {
                            HStack {
                                Image(systemName:info.2).font(.title2).foregroundStyle(mode == .draw || mode == .spotify ? lime : Color(Orbit.lilac))
                                Spacer()
                                Image(systemName:"arrow.up.right").font(.caption).foregroundStyle(.secondary)
                            }.padding(.bottom,8)
                            Text(info.0).font(.headline).minimumScaleFactor(0.8)
                            Text(info.1).font(.caption).foregroundStyle(.secondary)
                        }.padding(14).frame(maxWidth:.infinity,minHeight:122,alignment:.topLeading).background(panel,in:RoundedRectangle(cornerRadius:22))
                    }
                }
            }
        }
    }
}
