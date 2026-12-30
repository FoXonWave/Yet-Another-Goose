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
    static func frame(around point: NSPoint, inside bounds: NSRect) -> NSRect {
        let width = min(menuSize.width, bounds.width)
        let height = min(menuSize.height, bounds.height)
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
        let window = NSPanel(contentRect: Self.frame(around:point,inside:bounds),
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
        window.appearance = NSAppearance(named:.aqua)
        let view = GooseRadialView(observing:app.observing,internet:app.internetMemes,
                                   canSteal:app.prankEnabled && app.hotkey.registered,
                                   sleeping:app.isNapping,
                                   onAction:{ [weak self] action in self?.perform(action) },
                                   onClose:{ [weak self] in self?.close() },disabledFeatures:app.disabledFeatures)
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

    /// Offscreen preview for visual regression checks; no live menu or input.
    static func fixturePreview(to url: URL) -> Bool {
        let image = ImageRenderer(content:GooseRadialView(observing:true,internet:true,canSteal:true,sleeping:false,onAction:{ _ in },onClose:{},fixture:true))
        image.scale=2
        guard let data=image.nsImage?.tiffRepresentation,
              let png=NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:]) else{return false}
        do { try png.write(to:url);return true } catch {return false}
    }

    /// Pure geometry check, no windows, capture, events or pointer changes.
    static func fixtureChecks() -> Bool {
        let bounds = CGRect(x: -1440, y: -500, width: 1000, height: 800)
        let a = frame(around: CGPoint(x:-1440,y:-500),inside:bounds)
        let b = frame(around: CGPoint(x:-440,y:300),inside:bounds)
        return bounds.contains(a) && bounds.contains(b) && a.size == menuSize && b.size == menuSize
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
    private func enabled(_ feature:GooseFeature)->Bool {!disabledFeatures.contains(feature)}
    @ObservedObject private var state=RadialViewState()
    private var page:RadialPage {state.page}
    private var shown:Bool {state.shown}
    private let ink = Color(red:0.23,green:0.30,blue:0.25)
    private let sage = Color(red:0.41,green:0.53,blue:0.40)
    private let cream = Color(red:0.99,green:0.975,blue:0.935)
    private let pale = Color(red:0.87,green:0.92,blue:0.84)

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
            let center = CGPoint(x:geo.size.width/2,y:geo.size.height/2)
            let positions:[CGPoint] = [
                CGPoint(x:center.x,y:center.y-148),
                CGPoint(x:center.x+130,y:center.y-100),
                CGPoint(x:center.x+148,y:center.y-34),
                CGPoint(x:center.x+148,y:center.y+39),
                CGPoint(x:center.x,y:center.y+149),
                CGPoint(x:center.x-148,y:center.y+39),
                CGPoint(x:center.x-148,y:center.y-34),
                CGPoint(x:center.x-130,y:center.y-100)
            ]
            ZStack {
                // Invisible background deliberately dismisses if the user
                // clicks between pills rather than stealing pointer events.
                Color.black.opacity(0.001).onTapGesture(perform:onClose)
                if page == .main {
                    ForEach(Array(mainItems.enumerated()),id:\.offset) { index,entry in
                        capsule(entry).position(positions[min(7,Int((Double(index)*8/Double(max(1,mainItems.count))).rounded()))])
                    }
                    Button { navigate(.more) } label: {
                        Text("Ещё ···").font(.system(size:12,weight:.medium,design:.rounded))
                            .foregroundStyle(ink).padding(.horizontal,15).padding(.vertical,7)
                            .background(cream,in:Capsule())
                    }.buttonStyle(.plain).position(x:center.x,y:center.y+87)
                } else {
                    ForEach(Array(subItems.enumerated()),id:\.offset) { index,entry in
                        capsule(entry).position(x: subItems.count==3 && index==2 ? center.x : center.x+(index==0 ? -148:148),y: subItems.count==3 && index==2 ? center.y+100:center.y)
                    }
                }
                Button { if page == .main {onClose()} else {navigate(.main)} } label: {
                    VStack(spacing:4) {
                        Text("🪿").font(.system(size:32))
                        Text(page == .main ? "Закрыть":page.rawValue).font(.system(size:12,weight:.semibold,design:.rounded))
                        Image(systemName:page == .main ? "xmark":"chevron.left").font(.system(size:10,weight:.medium))
                    }.foregroundStyle(ink)
                        .frame(width:100,height:100)
                        .background(pale,in:Circle())
                        .overlay(Circle().strokeBorder(sage.opacity(0.45),lineWidth:1))
                        .shadow(color:ink.opacity(0.18),radius:10,y:3)
                }.buttonStyle(.plain).position(center).help(page == .main ? "Закрыть":"Назад")
            }
            .scaleEffect((shown || fixture) ? 1:0.93)
            .opacity((shown || fixture) ? 1:0)
            .onAppear { withAnimation(.easeOut(duration:0.16)) {state.shown=true} }
        }
        .frame(width:GooseInteractionController.menuSize.width,height:GooseInteractionController.menuSize.height)
    }
    private func capsule(_ item:RadialItem)->some View {
        GooseRadialPill(item:item,ink:ink,sage:sage,cream:cream,pale:pale)
    }
}
private struct GooseRadialPill: View {
    let item:RadialItem
    let ink:Color
    let sage:Color
    let cream:Color
    let pale:Color
    @ObservedObject private var hover=RadialHoverState()
    private var hovered:Bool {hover.hovered}
    var body:some View {
        Button(action:item.action) {
            HStack(spacing:7) {
                Image(systemName:item.icon).font(.system(size:13,weight:.medium)).frame(width:17)
                Text(item.text).font(.system(size:12,weight:.semibold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.82)
                Spacer(minLength:0)
            }
            .padding(.horizontal,10)
            .frame(width:150,height:44)
            .foregroundStyle(ink)
            .background(hovered && item.enabled ? pale:cream,in:Capsule())
            .overlay(Capsule().strokeBorder(sage.opacity(hovered ? 0.75:0.20),lineWidth:1))
            .shadow(color:ink.opacity(0.13),radius:6,y:2)
        }
        .buttonStyle(.plain)
        .disabled(!item.enabled)
        .opacity(item.enabled ? 1:0.45)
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
