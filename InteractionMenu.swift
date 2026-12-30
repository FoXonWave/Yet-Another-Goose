import AppKit
import SwiftUI

/// Native radial interaction menu. No capture or activity is performed merely
/// by opening it; contextual actions still go through GooseActionQueue.
@MainActor final class GooseInteractionController {
    static let shared = GooseInteractionController()
    private var panel: NSPanel?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private weak var app: GooseApp?
    var visible: Bool { panel?.isVisible == true }

    static let menuSize = CGSize(width: 464, height: 370)
    static let storybookSize = CGSize(width: 508, height: 404)
    static func designSize(illustrated:Bool)->CGSize {illustrated ? storybookSize:menuSize}
    static func frame(around point: NSPoint, inside bounds: NSRect, illustrated:Bool=false) -> NSRect {
        let design=designSize(illustrated:illustrated)
        let width = min(design.width, max(0,bounds.width))
        let height = min(design.height, max(0,bounds.height))
        return NSRect(x: min(max(point.x-width/2,bounds.minX),bounds.maxX-width),
                      y: min(max(point.y-height/2,bounds.minY),bounds.maxY-height),
                      width:width,height:height)
    }

    func open(for app: GooseApp, at point: NSPoint) {
        close()
        app.releaseCursor()
        app.endDrag()
        self.app = app
        let screen = NSScreen.screens.first { $0.visibleFrame.contains(point) } ?? NSScreen.main
        guard let screen else { return }
        let bounds = screen.visibleFrame.insetBy(dx:8,dy:8)
        let illustrated=app.settingsIllustrated
        let theme=app.settingsTheme
        let frame=Self.frame(around:point,inside:bounds,illustrated:illustrated)
        guard frame.width>0,frame.height>0 else{return}
        let window = NSPanel(contentRect:frame,
                             styleMask:[.borderless,.nonactivatingPanel],
                             backing:.buffered,defer:false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+5)
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        window.acceptsMouseMovedEvents = true
        window.appearance = theme == 2 ? NSAppearance(named:.darkAqua) : theme == 1 ? NSAppearance(named:.aqua) : nil
        let view = GooseRadialView(observing:app.observing,internet:app.internetMemes,
                                   canSteal:app.prankEnabled && app.hotkey.registered,
                                   sleeping:app.isNapping,
                                   onAction:{ [weak self] action in self?.perform(action) },
                                   onClose:{ [weak self] in self?.close() },disabledFeatures:app.disabledFeatures,
                                   illustrated:illustrated,availableSize:frame.size,theme:theme)
        window.contentViewController = NSHostingController(rootView:view)
        panel = window
        window.orderFrontRegardless()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown,.keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.close(); return nil }
                return event
            }
            if event.window !== self.panel { self.close() }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    func close() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil; globalMonitor = nil
        panel?.orderOut(nil); panel = nil
        app = nil
    }

    private func perform(_ action: GooseRadialAction) {
        guard let app else { close(); return }
        close()
        switch action {
        case .chat: if app.featureEnabled(.conversations){app.openGooseChat()}
        case .task(let item):
            guard app.actionAllowed(item) else{return}
            if item.requiresObservation && !app.observing { return }
            if item.requiresInternet && !app.internetMemes { return }
            if item == .steal && (!app.prankEnabled || !app.hotkey.registered) { return }
            if item == .nap && app.isNapping { app.wakeNap() }
            else {
                if app.isNapping { app.wakeNap() }
                app.enqueue(item)
            }
        case .settings: app.openSettings()
        case .queue: app.openQueue()
        }
    }

    /// Offscreen previews use the actual right-click menu view (including
    /// its page layout, native appearance and feature gates), without events.
    static func fixturePreview(to url: URL, illustrated:Bool=true, theme:Int=1, pageName:String="main",
                               disabledFeatures:Set<GooseFeature>=[], size:CGSize?=nil) -> Bool {
        let page:RadialPage = ["meme":.meme,"gif":.gif,"joke":.joke,"advice":.advice,"more":.more][pageName] ?? .main
        let image = ImageRenderer(content:GooseRadialView(observing:true,internet:!disabledFeatures.contains(.jokes),canSteal:true,sleeping:false,onAction:{ _ in },onClose:{},
                      fixture:true,disabledFeatures:disabledFeatures,illustrated:illustrated,availableSize:size ?? designSize(illustrated:illustrated),theme:theme,fixturePage:page)
                      .environment(\.colorScheme,theme == 2 ? .dark:.light))
        image.scale=2
        guard let data=image.nsImage?.tiffRepresentation,
              let png=NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:]),png.count>3000 else{return false}
        do { try png.write(to:url);return true } catch {return false}
    }
    static func renderFixtures(directory:URL=URL(fileURLWithPath:"/tmp"))->Bool {
        var count=0
        for skin in [true,false] {
            for theme in [1,2] {
                for page in ["main","meme","more"] {
                    let filename="goose-interaction-\(skin ? "illustrated":"classic")-\(theme == 1 ? "light":"dark")-\(page).png"
                    if fixturePreview(to:directory.appendingPathComponent(filename),illustrated:skin,theme:theme,pageName:page) {count+=1}
                }
            }
        }
        let small=fixturePreview(to:directory.appendingPathComponent("goose-interaction-small.png"),illustrated:true,theme:2,disabledFeatures:[.jokes,.sounds,.cursorTheft],size:CGSize(width:340,height:260))
        print("INTERACTION_MENU_VARIANTS: \(count)/12, compact=\(small)")
        return count==12 && small
    }
    /// Pure geometry checks, no windows, capture, events or pointer changes.
    static func fixtureChecks() -> Bool {
        let bounds = CGRect(x: -1440, y: -500, width: 1000, height: 800)
        let tiny = CGRect(x:20,y:20,width:320,height:240)
        for illustrated in [true,false] {
            let a = frame(around:CGPoint(x:bounds.minX,y:bounds.minY),inside:bounds,illustrated:illustrated)
            let b = frame(around:CGPoint(x:bounds.maxX,y:bounds.maxY),inside:bounds,illustrated:illustrated)
            let c = frame(around:CGPoint(x:999,y:-999),inside:tiny,illustrated:illustrated)
            guard bounds.contains(a),bounds.contains(b),a.size==designSize(illustrated:illustrated),
                b.size==designSize(illustrated:illustrated),tiny.contains(c),c.size==tiny.size else{return false}
        }
        return true
    }
}

private enum GooseRadialAction {
    case chat
    case task(GooseAction)
    case settings
    case queue
}
private enum RadialPage: String {
    case main = "Гусь"
    case meme = "Мем"
    case gif = "GIF"
    case joke = "Шутка"
    case advice = "Совет"
    case more = "Ещё"
}
private struct RadialItem: Identifiable {
    let id = UUID()
    let text: String
    let icon: String
    let enabled: Bool
    let action: () -> Void
    var ribbonTint:Color {
        if icon.contains("photo") || icon.contains("face.smiling") || icon.contains("cursor") {
            return Color(red:0.64,green:0.32,blue:0.20)
        }
        if icon.contains("play") || icon.contains("moon") || icon.contains("speaker") || icon.contains("sparkles.tv") {
            return Color(red:0.26,green:0.43,blue:0.54)
        }
        if icon.contains("gear") || icon.contains("list") {
            return Color(red:0.49,green:0.36,blue:0.23)
        }
        return Color(red:0.37,green:0.47,blue:0.22)
    }
}
@MainActor private final class RadialViewState: ObservableObject {
    @Published var page:RadialPage = .main
    @Published var shown=false
}
@MainActor private final class RadialHoverState: ObservableObject {
    @Published var hovered=false
}
private struct GooseRadialView: View {
    let observing: Bool
    let internet: Bool
    let canSteal: Bool
    let sleeping: Bool
    let onAction: (GooseRadialAction) -> Void
    let onClose: () -> Void
    var fixture=false
    var disabledFeatures:Set<GooseFeature>=[]
    var illustrated=false
    var availableSize=GooseInteractionController.menuSize
    var theme=0
    var fixturePage:RadialPage = .main
    @Environment(\.colorScheme) private var scheme
    private func enabled(_ feature:GooseFeature)->Bool {!disabledFeatures.contains(feature)}
    @StateObject private var state=RadialViewState()
    private var page:RadialPage {fixture ? fixturePage:state.page}
    private var shown:Bool {state.shown}
    private var ink:Color {
        scheme == .dark ? Color(red:0.93,green:0.94,blue:0.91):Color(red:0.23,green:0.30,blue:0.25)
    }
    private let sage = Color(red:0.41,green:0.53,blue:0.40)
    private var cream:Color {scheme == .dark ? Color(red:0.19,green:0.22,blue:0.19):Color(red:0.99,green:0.975,blue:0.935)}
    private var pale:Color {scheme == .dark ? Color(red:0.28,green:0.36,blue:0.25):Color(red:0.87,green:0.92,blue:0.84)}
    private var storyPaper:Color {GoosePalette.illustrated.sidebar}
    private var storyInk:Color {GoosePalette.illustrated.ink}

    func navigate(_ next:RadialPage) {
        withAnimation(.easeInOut(duration:0.16)) { state.page = next }
    }

    func item(_ text:String,_ icon:String, enabled:Bool=true, _ action:@escaping ()->Void)->RadialItem {
        RadialItem(text:text,icon:icon,enabled:enabled,action:action)
    }

    private var mainItems:[RadialItem] {
        var items:[RadialItem]=[]
        if enabled(.conversations){items.append(item("Поговорить","bubble.left.and.bubble.right"){onAction(.chat)})}
        if enabled(.jokes) {
            items.append(item("Принеси мем","photo.on.rectangle",enabled:internet){if observing && enabled(.observation){navigate(.meme)}else{onAction(.task(.randomMeme))}})
            items.append(item("Принеси GIF","play.rectangle",enabled:internet){if observing && enabled(.observation){navigate(.gif)}else{onAction(.task(.trendingGIF))}})
            items.append(item("Шутка","face.smiling"){if observing && enabled(.observation){navigate(.joke)}else{onAction(.task(.joke))}})
            items.append(item("Совет","lightbulb"){if observing && enabled(.observation){navigate(.advice)}else{onAction(.task(.randomTip))}})
        }
        if enabled(.sounds){items.append(item("Га-га!","speaker.wave.2"){onAction(.task(.honk))})}
        items.append(item(sleeping ? "Разбудить":"Пусть поспит","moon.zzz"){onAction(.task(.nap))})
        if enabled(.cursorTheft){items.append(item("Укради курсор","cursorarrow.rays",enabled:canSteal){onAction(.task(.steal))})}
        return items
    }

    private var subItems:[RadialItem] {
        switch page {
        case .meme: return [item("По контексту","photo.on.rectangle",enabled:observing && internet){onAction(.task(.contextMeme))},item("Случайный","shuffle",enabled:internet){onAction(.task(.randomMeme))}]
        case .gif: return [item("По контексту","play.rectangle",enabled:observing && internet){onAction(.task(.contextGIF))},item("Трендовый","sparkles.tv",enabled:internet){onAction(.task(.trendingGIF))}]
        case .joke: return [item("По контексту","text.bubble",enabled:observing){onAction(.task(.comment))},item("Случайная","shuffle"){onAction(.task(.joke))}]
        case .advice: return [item("По контексту","lightbulb",enabled:observing){onAction(.task(.tip))},item("Случайный","shuffle"){onAction(.task(.randomTip))}]
        case .more:
            var items:[RadialItem]=[]
            if enabled(.jokes){items.append(item("Записка","note.text"){onAction(.task(.note))})}
            items.append(item("Очередь","list.bullet"){onAction(.queue)})
            items.append(item("Настройки","gearshape"){onAction(.settings)})
            return items
        case .main: return []
        }
    }
    var body:some View {
        GeometryReader { geo in
            let design=GooseInteractionController.designSize(illustrated:illustrated)
            let scale=min(1,min(geo.size.width/design.width,geo.size.height/design.height))
            ZStack {
                Color.black.opacity(0.001).onTapGesture(perform:onClose)
                radialContent(in:design)
                    .frame(width:design.width,height:design.height)
                    .scaleEffect(scale*((shown || fixture) ? 1:0.93))
                    .opacity((shown || fixture) ? 1:0)
                    .position(x:geo.size.width/2,y:geo.size.height/2)
            }
            .onAppear { withAnimation(.easeOut(duration:0.16)) {state.shown=true} }
        }
        .frame(width:availableSize.width,height:availableSize.height)
        .preferredColorScheme(theme == 2 ? .dark:theme == 1 ? .light:nil)
    }

    private func radialContent(in size:CGSize)->some View {
        let center = CGPoint(x:size.width/2,y:size.height/2)
        let dx:CGFloat=illustrated ? 162:148
        let diagonal:CGFloat=illustrated ? 145:130
        let top:CGFloat=illustrated ? 164:148
        let sideY:CGFloat=illustrated ? 40:34
        let positions:[CGPoint] = [
            CGPoint(x:center.x,y:center.y-top),
            CGPoint(x:center.x+diagonal,y:center.y-(illustrated ? 114:100)),
            CGPoint(x:center.x+dx,y:center.y-sideY),
            CGPoint(x:center.x+dx,y:center.y+(illustrated ? 43:39)),
            CGPoint(x:center.x,y:center.y+(illustrated ? 164:149)),
            CGPoint(x:center.x-dx,y:center.y+(illustrated ? 43:39)),
            CGPoint(x:center.x-dx,y:center.y-sideY),
            CGPoint(x:center.x-diagonal,y:center.y-(illustrated ? 114:100))
        ]
        return ZStack {
            if page == .main {
                ForEach(Array(mainItems.enumerated()),id:\.offset) { index,entry in
                    capsule(entry).position(positions[min(7,Int((Double(index)*8/Double(max(1,mainItems.count))).rounded()))])
                }
                if illustrated {
                    let more=item("Ещё","ellipsis.circle"){navigate(.more)}
                    capsule(more,width:118,height:34).position(x:center.x,y:center.y+95)
                } else {
                    Button { navigate(.more) } label: {
                        Text("Ещё ···").font(.system(size:12,weight:.medium,design:.rounded))
                            .foregroundStyle(ink).padding(.horizontal,15).padding(.vertical,7)
                            .background(cream,in:Capsule())
                    }.buttonStyle(GooseScaleButtonStyle()).position(x:center.x,y:center.y+87)
                }
            } else {
                ForEach(Array(subItems.enumerated()),id:\.offset) { index,entry in
                    capsule(entry).position(x:subItems.count==3 && index==2 ? center.x:center.x+(index==0 ? -dx:dx),
                                           y:subItems.count==3 && index==2 ? center.y+(illustrated ? 110:100):center.y)
                }
            }
            centerButton.position(center)
        }
    }
    private var centerButton:some View {
        Button {if page == .main {onClose()}else{navigate(.main)}} label:{
            if illustrated {
                VStack(spacing:3) {
                    if let url=Bundle.main.url(forResource:"Goose",withExtension:"icns"),let art=NSImage(contentsOf:url) {
                        Image(nsImage:art).resizable().scaledToFit().frame(width:50,height:50)
                    } else {
                        Text("🪿").font(.system(size:34)).frame(height:48)
                    }
                    Text(page == .main ? "Закрыть":page.rawValue)
                        .font(.system(size:13,weight:.heavy,design:.serif))
                        .foregroundStyle(storyInk).lineLimit(1)
                    Image(systemName:page == .main ? "xmark":"chevron.left").font(.system(size:10,weight:.bold)).foregroundStyle(storyInk.opacity(0.78))
                }
                .frame(width:116,height:116)
                .background {
                    GoosePaper(color:storyPaper,radius:58,stitched:true)
                        .shadow(color:.black.opacity(0.22),radius:5,x:0,y:3)
                }
                .contentShape(Circle())
            } else {
                VStack(spacing:4) {
                    Text("🪿").font(.system(size:32))
                    Text(page == .main ? "Закрыть":page.rawValue).font(.system(size:12,weight:.semibold,design:.rounded))
                    Image(systemName:page == .main ? "xmark":"chevron.left").font(.system(size:10,weight:.medium))
                }.foregroundStyle(ink)
                    .frame(width:100,height:100)
                    .background(pale,in:Circle())
                    .overlay(Circle().strokeBorder(sage.opacity(0.45),lineWidth:1))
                    .shadow(color:ink.opacity(0.18),radius:10,y:3)
                    .contentShape(Circle())
            }
        }
        .buttonStyle(GooseScaleButtonStyle()).help(page == .main ? "Закрыть":"Назад")
        .accessibilityLabel(page == .main ? "Закрыть меню":"Назад в меню")
    }
    private func capsule(_ item:RadialItem,width:CGFloat?=nil,height:CGFloat?=nil)->some View {
        GooseRadialPill(item:item,ink:ink,sage:sage,cream:cream,pale:pale,illustrated:illustrated,
                      width:width ?? (illustrated ? 172:150),height:height ?? (illustrated ? 46:44))
    }
}

private struct GooseRadialPill: View {
    let item:RadialItem
    let ink:Color
    let sage:Color
    let cream:Color
    let pale:Color
    let illustrated:Bool
    let width:CGFloat
    let height:CGFloat
    @StateObject private var hover=RadialHoverState()
    private var hovered:Bool {hover.hovered}
    var body:some View {
        Button(action:item.action) {
            if illustrated {
                HStack(spacing:6) {
                    GooseStoryIcon(symbol:item.icon,size:15,ribbon:true).frame(width:20)
                    Text(item.text).font(.system(size:12,weight:.bold,design:.rounded))
                        .lineLimit(1).minimumScaleFactor(0.80)
                        .shadow(color:.black.opacity(0.25),radius:0.7,x:0,y:1)
                    if width>130 {Spacer(minLength:0)}
                }
                .foregroundStyle(Color(red:1,green:0.97,blue:0.87))
                .padding(.horizontal,17)
                .frame(width:width,height:height)
                .background {
                    GooseRibbonSurface(tint:hovered && item.enabled ? item.ribbonTint.mix(with:.white,by:0.13):item.ribbonTint,navigation:true)
                }
                .contentShape(RoundedRectangle(cornerRadius:9))
            } else {
                HStack(spacing:7) {
                    Image(systemName:item.icon).font(.system(size:13,weight:.medium)).frame(width:17)
                    Text(item.text).font(.system(size:12,weight:.semibold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.82)
                    Spacer(minLength:0)
                }
                .padding(.horizontal,10)
                .frame(width:width,height:height)
                .foregroundStyle(ink)
                .background(hovered && item.enabled ? pale:cream,in:Capsule())
                .overlay(Capsule().strokeBorder(sage.opacity(hovered ? 0.75:0.20),lineWidth:1))
                .shadow(color:.black.opacity(0.13),radius:6,y:2)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(GooseScaleButtonStyle())
        .disabled(!item.enabled)
        .scaleEffect(hovered && item.enabled ? 1.035:1)
        .animation(.easeOut(duration:0.12),value:hovered)
        .onHover {hover.hovered=$0}
        .accessibilityLabel(item.text)
        .help(item.enabled ? item.text:"Недоступно при текущих настройках")
    }
}

@MainActor extension GooseApp {
    func openInteractionMenu(at point:NSPoint) { GooseInteractionController.shared.open(for:self,at:point) }
    func closeInteractionMenu() { GooseInteractionController.shared.close() }
    var interactionMenuVisible:Bool { GooseInteractionController.shared.visible }
}
