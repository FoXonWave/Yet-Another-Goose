import AppKit
import SwiftUI
import CoreGraphics
import Combine

// A dedicated native settings window. The existing app setters remain the
// source of truth, including confirmation, cancellation and UserDefaults.
@MainActor private struct GooseSettingsState: Equatable {
    var follows: Bool
    var grabs: Bool
    var canGrab: Bool
    var mud: Bool
    var honk: Bool
    var voice: Bool
    var soundVolume: Double
    var honkVolume: Double
    var speechVolume: Double
    var gooseName:String
    var gooseNameInput:String
    var features:Set<GooseFeature>
    var gooseShadowQuality:Int
    var gooseShadowStrength:Double
    var customBody:GooseCustomBody
    var lastLivingBodyStyle:Int
    func featureEnabled(_ feature:GooseFeature)->Bool {!features.contains(feature)}
    var gooseOutline: Int
    var gooseOutlineColor:UInt32
    var gooseAntialias: Int
    var gooseRenderResolution: Int
    var gooseColorIndex: Int
    var rubberSize: Int
    var rubberColorIndex: Int
    var rubberCustomColor:UInt32
    var rubberPattern:Int
    var rubberPatternColors:[UInt32]
    var selectedHat: Int
    var coinBalance: Int
    var statistics:GooseStatisticsSnapshot
    var ownedHatIDs: [Int]
    var hatAcquisitionDates:[Int:Date]
    var lastGachaHat:Int?
    var trialHat: Int?
    var trialSeconds: Int
    var settingsTheme: Int
    var settingsIllustrated: Bool
    var sarcasmLevel: Int
    var activityLevel: Int
    var attentionLevel: Int
    var frequencyMode: Int
    var contentPriorities: [Int]
    var randomRemarks: Bool
    var automaticMemes: Bool
    var automaticAdvice: Bool
    var automaticGIF: Bool
    var internet: Bool
    var observing: Bool
    var observationPermissionPending: Bool
    var screenPermission: Bool
    var layer: Int
    var bodyStyle: Int
    var textFrequency: Int
    var memeFrequency: Int
    var adviceFrequency: Int
    var gifFrequency: Int
    var effectiveTextFrequency: Int
    var effectiveMemeFrequency: Int
    var effectiveGIFFrequency: Int
    var effectiveAdviceFrequency: Int
    var jokeMode: Int
    var memeMode: Int
    var gifMode: Int
    var adviceMode: Int
    var intelligence: String
    var russianAI: Bool
    var role: String
    var status: String
    var queueCount: Int
    var queued: [GooseQueuePreview]
    var history: [GooseHistoryPreview]
    var scope: Int

    init(_ app: GooseApp) {
        follows = app.follow; grabs = app.prankEnabled; canGrab = app.hotkey.registered
        mud = app.mudEnabled; honk = app.honkEnabled; voice = app.sound; soundVolume = app.soundVolume
        honkVolume = app.honkVolume; speechVolume = app.speechVolume
        gooseName=app.gooseName;gooseNameInput=app.gooseNameInput;features=app.disabledFeatures
        gooseShadowQuality=app.gooseShadowQuality;gooseShadowStrength=app.gooseShadowStrength
        customBody=app.customBody;lastLivingBodyStyle=app.lastLivingBodyStyle
        gooseOutline=app.gooseOutline;gooseOutlineColor=app.gooseOutlineColor;gooseAntialias=app.gooseAntialias;gooseRenderResolution=app.gooseRenderResolution
        gooseColorIndex = app.gooseColorIndex; rubberSize=app.rubberSize; rubberColorIndex=app.rubberColorIndex; rubberCustomColor=app.rubberCustomColor; rubberPattern=app.rubberPattern.rawValue; rubberPatternColors=app.effectiveRubberPatternColors; selectedHat=app.selectedHat.rawValue
        statistics=app.statisticsSnapshot;coinBalance=app.coinBalance;ownedHatIDs=app.ownedHatIDs;hatAcquisitionDates=app.coinWallet.hatAcquisitionDates;lastGachaHat=app.lastGachaHat?.rawValue;trialHat=app.trialHat?.rawValue;trialSeconds=app.trialSeconds
        settingsTheme = app.settingsTheme
        settingsIllustrated = app.settingsIllustrated
        sarcasmLevel = app.sarcasmLevel; randomRemarks = app.randomRemarksEnabled
        activityLevel = app.activityLevel; attentionLevel = app.attentionLevel; frequencyMode = app.frequencyMode; contentPriorities = app.contentPriorities
        automaticMemes = app.autoMemesEnabled; automaticGIF = app.autoGIFEnabled; automaticAdvice = app.autoAdviceEnabled; internet = app.internetMemes
        observing = app.observing; observationPermissionPending = app.observationPermissionPending
        screenPermission = CGPreflightScreenCaptureAccess()
        layer = app.layerMode; bodyStyle = app.bodyStyle.rawValue
        textFrequency = app.textFrequency.rawValue; memeFrequency = app.memeFrequency.rawValue
        adviceFrequency = app.adviceFrequency.rawValue; gifFrequency = app.gifFrequency.rawValue
        effectiveTextFrequency = app.effectiveTextFrequency.rawValue; effectiveMemeFrequency = app.effectiveMemeFrequency.rawValue
        effectiveGIFFrequency = app.effectiveGIFFrequency.rawValue; effectiveAdviceFrequency = app.effectiveAdviceFrequency.rawValue
        jokeMode = app.jokeContentMode; memeMode = app.memeContentMode; gifMode = app.gifContentMode; adviceMode = app.adviceContentMode
        intelligence = GooseBrain.availabilityText()
        russianAI = GooseBrain.supportsRussian()
        role = app.gooseRole
        status = app.lastStatus
        queueCount = app.pendingActionsCount
        queued = app.queuePreview; history = app.historyPreview
        scope = app.observationScope
    }

    var aiAvailable: Bool { intelligence == "Apple Intelligence: доступна" }

    var observationStatus: GooseObservationStatus {
        GooseObservationStatus(allowed: screenPermission, enabled: observing)
    }

    var chosenAIAvailable: Bool { aiAvailable }
    var chosenAILabel: String { "Apple Intelligence" }
    var chosenAIHint: String { aiAvailable ? "Локальные беседы и контекст" : "Работают обычные шутки" }

}

@MainActor private final class GooseSettingsModel: ObservableObject {
    private weak var app: GooseApp?
    @Published private(set) var state: GooseSettingsState
    @Published var tab: GooseSettingsTab = .behaviour {
        didSet {if oldValue == .conversations && tab != .conversations {cancelArchiveTurn()}}
    }
    @Published var observationNavigationRequest: UUID?
    @Published var logSection: Int = 0
    @Published var funSection: Int = 0
    @Published var shopFilter: Int = 0
    @Published var shopSort: GooseHatSort = .catalogue
    @Published var wardrobeSort:GooseWardrobeSort = .catalogue {
        didSet {app?.prefs.set(wardrobeSort.rawValue,forKey:"gooseWardrobeSort")}
    }
    @Published var shopPreviewMode: Int = 0 {
        didSet {app?.prefs.set(shopPreviewMode==1 ? 1:0,forKey:"gooseShopPreviewMode")}
    }
    @Published var showGacha=false
    @Published var selectedConversationID: UUID? {
        didSet {
            guard selectedConversationID != oldValue else{return}
            cancelArchiveTurn()
            archiveChat=selectedConversationID.map{GooseChatModel(app:app,archive:conversationStore,fixtureLocal:archiveFixture,resume:$0)}
        }
    }
    @Published private(set) var archiveChat: GooseChatModel?
    private let suppliedConversationStore: GooseConversationStore?
    var conversationStore: GooseConversationStore {suppliedConversationStore ?? .shared}
    private let archiveFixture:Bool
    let gachaFixture:Bool
    @Published private(set) var roleDraft: String

    init(_ app: GooseApp, conversationStore: GooseConversationStore?=nil, archiveFixture:Bool=false,gachaFixture:Bool=false) {
        self.app = app; self.state = GooseSettingsState(app)
        self.shopPreviewMode=app.prefs.integer(forKey:"gooseShopPreviewMode")==1 ? 1:0
        self.wardrobeSort=GooseWardrobeSort(rawValue:app.prefs.integer(forKey:"gooseWardrobeSort")) ?? .catalogue
        self.roleDraft = app.gooseRole
        self.suppliedConversationStore=conversationStore
        self.archiveFixture=archiveFixture
        self.gachaFixture=gachaFixture
    }

    func applyStatisticsFixture(_ sample:GooseStatisticsSnapshot) { state.statistics=sample }

    func cancelArchiveTurn() {
        if archiveChat?.sending == true {archiveChat?.cancelTurn()}
    }

    func refresh() {
        guard let app else { return }
        let current = GooseSettingsState(app)
        // The timer must never overwrite an unsaved edit in the multiline field.
        if current.role != state.role && roleDraft == state.role { roleDraft = current.role }
        if current != state { state = current }
        if !tabVisible(tab) {tab = .general}
        if !state.featureEnabled(.hats) || !state.featureEnabled(.gacha) {showGacha=false}
    }
    func tabVisible(_ item:GooseSettingsTab)->Bool {
        switch item {
        case .shop:return state.featureEnabled(.hats)
        case .fun:return state.featureEnabled(.jokes)
        case .audio:return state.featureEnabled(.sounds)
        case .conversations:return state.featureEnabled(.conversations)
        case .intelligence:return state.featureEnabled(.observation) || state.featureEnabled(.jokes) || state.featureEnabled(.conversations)
        default:return true
        }
    }

    func navigateToObservation() {
        tab = .intelligence
        observationNavigationRequest = UUID()
    }

    var roleDirty: Bool { roleDraft != state.role }

    var roleBinding: Binding<String> {
        Binding(get: { self.roleDraft }, set: { self.roleDraft = String($0.prefix(1500)) })
    }

    func saveRole() {
        guard let app, roleDirty else { return }
        app.setGooseRole(roleDraft)
        // Adopt the persisted/normalized value only after explicit save.
        roleDraft = app.gooseRole
        refresh()
    }

    func discardRoleEdits() {
        refresh()
        roleDraft = state.role
    }

    func toggle(_ path: KeyPath<GooseSettingsState, Bool>, _ action: @escaping (GooseApp) -> Void) -> Binding<Bool> {
        Binding(get: { self.state[keyPath: path] }, set: { desired in
            self.refresh()
            guard let app = self.app, self.state[keyPath: path] != desired else { return }
            action(app); self.refresh()
        })
    }

    func pick(_ path: KeyPath<GooseSettingsState, Int>, _ action: @escaping (GooseApp, NSMenuItem) -> Void) -> Binding<Int> {
        Binding(get: { self.state[keyPath: path] }, set: { desired in
            self.refresh()
            guard let app = self.app, self.state[keyPath: path] != desired else { return }
            let sender = NSMenuItem(); sender.tag = desired
            action(app, sender); self.refresh()
        })
    }

    func spinGacha()->GooseGachaReceipt? {
        guard let app else{return nil}
        let receipt=gachaFixture ? app.coinWallet.spin(rarityRoll:0.999,hatRoll:0):app.spinGacha();refresh();return receipt
    }
    func perform(_ action: (GooseApp) -> Void) {
        guard let app else { return }
        action(app); refresh()
    }

    func clearHistory() {
        guard let app, !state.history.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Очистить историю?"
        alert.informativeText = "Записи этого сеанса, включая общие темы и запросы поиска, будут удалены."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Очистить")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        app.clearActionHistory(); refresh()
    }
}

private enum GooseSettingsTab: String, CaseIterable, Identifiable {
    case general, behaviour, appearance, shop, sounds, audio, fun, intelligence, activity, statistics, conversations, about
    var id: Self { self }
    var title: String {
        switch self {
        case .general:return "Общие"
        case .behaviour: return "Поведение"
        case .appearance: return "Внешность"
        case .shop: return "Магазин"
        case .fun: return "Шутки и мемы"
        case .sounds: return "Характер"
        case .audio: return "Звуки"
        case .intelligence: return "Интеллект"
        case .activity: return "Очередь и история"
        case .statistics:return "Статистика"
        case .conversations: return "Беседы"
        case .about: return "О приложении"
        }
    }
    var icon: String {
        switch self {
        case .general:return "gearshape.fill"
        case .behaviour: return "pawprint.fill"
        case .appearance: return "paintpalette.fill"
        case .shop: return "bag.fill"
        case .fun: return "quote.bubble.fill"
        case .sounds: return "face.smiling.inverse"
        case .audio: return "waveform"
        case .intelligence: return "sparkles"
        case .activity: return "list.bullet.clipboard"
        case .statistics:return "chart.bar.xaxis"
        case .conversations: return "bubble.left.and.bubble.right.fill"
        case .about: return "info.circle"
        }
    }
    var subtitle: String {
        switch self {
        case .general:return "Имя, возможности, графика и оформление."
        case .behaviour: return "Где гуляет гусь, как проказничает и отдыхает."
        case .appearance: return "Вид, окрас, телосложение и гардероб."
        case .shop: return "Примеряй новые шапки и пополняй гусиный гардероб."
        case .fun: return "Выбери, сколько приятного хаоса впускать в свой день."
        case .sounds: return "Активность, внимательность и чувство юмора твоего гуся."
        case .audio: return "Настрой кряканье, озвучивание и общую громкость."
        case .intelligence: return "Локальный интеллект, роль гуся и область наблюдения."
        case .activity: return "Что запланировал гусь и чем он уже успел заняться."
        case .statistics:return "Маленькие и большие достижения твоего соседа."
        case .conversations: return "Твои переписки с гусём, сохранённые на этом Mac."
        case .about: return "Yet Another Goose · Версия \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")"
        }
    }
}

struct GoosePalette {
    // Dynamic system-resolving colors keep both explicit themes and
    // system appearance changes readable without rebuilding the window.
    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    private static func adaptiveNSColor(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name:nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? rgb(dark) : rgb(light)
        }
    }
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor:adaptiveNSColor(light,dark))
    }
    // Exactly the same color drives AppKit's titlebar fallback and SwiftUI's
    // page canvas so there is no neutral system strip in either appearance.
    static func windowCanvas(illustrated:Bool)->NSColor {
        illustrated ? adaptiveNSColor(0xFBF0D8,0x28251E) : adaptiveNSColor(0xFAF7F1,0x20251F)
    }
    let canvas: Color
    let sidebar: Color
    let card: Color
    let stroke: Color
    let ink: Color
    let muted: Color
    let sage: Color
    let lightSage: Color
    let pale: Color
    let orange: Color
    let orangeWash: Color
    let coinInk: Color
    let coinWash: Color
    let coinStroke: Color
    let selectionInk: Color
    static let classic = GoosePalette(
        canvas: Color(nsColor:windowCanvas(illustrated:false)),
        sidebar: adaptive(0xE7EEE0, 0x292F27),
        card: adaptive(0xFFFDF8, 0x30382D),
        stroke: adaptive(0xE2E3D7, 0x475343),
        ink: adaptive(0x2E3B29, 0xE7EDE2),
        muted: adaptive(0x616F59, 0xA9B6A3),
        sage: adaptive(0x466541, 0xB8DDB0),
        lightSage: adaptive(0xD5E3C8, 0x455B41),
        pale: adaptive(0xEFF2E7, 0x252D23),
        orange: adaptive(0x985018, 0xF3AE6E),
        orangeWash: adaptive(0xFCECD3, 0x4B3625),
        coinInk: adaptive(0x815319, 0xFFE1A0),
        coinWash: adaptive(0xFFF1CC, 0x4D3D24),
        coinStroke: adaptive(0xEBD7A2, 0x6F5834),
        selectionInk: adaptive(0xFFFFFF, 0x202D1C)
    )
    static let illustrated = GoosePalette(
        canvas: Color(nsColor:windowCanvas(illustrated:true)),
        sidebar: adaptive(0xF5E5C6, 0x342E23),
        card: adaptive(0xFFF4DC, 0x3B3226),
        stroke: adaptive(0xCDB184, 0x7B6546),
        ink: adaptive(0x4D3020, 0xF6E5CB),
        muted: adaptive(0x76553E, 0xC7B79E),
        sage: adaptive(0x587337, 0xB6CF8A),
        lightSage: adaptive(0xDCE2B4, 0x485738),
        pale: adaptive(0xF8E9CC, 0x30291F),
        orange: adaptive(0xA25834, 0xEFB28A),
        orangeWash: adaptive(0xF6DBC0, 0x503B2A),
        coinInk: adaptive(0x84511B, 0xFFE0A0),
        coinWash: adaptive(0xF8E6AF, 0x4C3B22),
        coinStroke: adaptive(0xCBA568, 0x8B6B42),
        selectionInk: adaptive(0xFFF9E4, 0x25321A)
    )
}
/// Custom controls respond with a small springless press-scale. Unlike
/// PlainButtonStyle, pressed content never becomes translucent. Disabled
/// controls retain a separate, steady appearance.
struct GooseScaleButtonStyle:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    init() {}
    static func scale(pressed:Bool,reduceMotion:Bool)->CGFloat {
        pressed && !reduceMotion ? 0.96:1
    }
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .opacity(enabled ? 1:0.45)
            .scaleEffect(Self.scale(pressed:configuration.isPressed,reduceMotion:reducedMotion))
            .animation(reducedMotion ? nil:.easeOut(duration:0.12),value:configuration.isPressed)
    }
}
/// The document fades only at its top; the narrow sidebar additionally
/// fades its bottom edge when there are more navigation items below.
private final class GooseScrollFadeState:ObservableObject {
    @Published var amounts:CGSize = .zero
}
private struct GooseTopScrollFade:ViewModifier {
    var fadesBottom=false
    @StateObject private var state=GooseScrollFadeState()
    private var amounts:CGSize {state.amounts}
    static let height:CGFloat=22
    static func progress(offset:CGFloat)->CGFloat {max(0,min(1,offset/height))}
    static func edges(offset:CGFloat,topInset:CGFloat,bottomInset:CGFloat,contentHeight:CGFloat,viewportHeight:CGFloat,bottom:Bool)->CGSize {
        CGSize(width:progress(offset:offset+topInset),
               height:bottom ? progress(offset:contentHeight+bottomInset-offset-viewportHeight):0)
    }
    func body(content:Content)->some View {
        content
            .onScrollGeometryChange(for:CGSize.self) {geometry in
                Self.edges(offset:geometry.contentOffset.y,topInset:geometry.contentInsets.top,
                    bottomInset:geometry.contentInsets.bottom,contentHeight:geometry.contentSize.height,
                    viewportHeight:geometry.containerSize.height,bottom:fadesBottom)
            } action:{_,new in state.amounts=new}
            .mask {
                VStack(spacing:0) {
                    LinearGradient(colors:[.black.opacity(1-amounts.width),.black],startPoint:.top,endPoint:.bottom)
                        .frame(height:Self.height)
                    Rectangle().fill(.black)
                    if fadesBottom {
                        LinearGradient(colors:[.black,.black.opacity(1-amounts.height)],startPoint:.top,endPoint:.bottom)
                            .frame(height:Self.height)
                    }
                }
            }
    }
}
private enum GooseSettingsLayout {
    static let contentInset:CGFloat=27
}
private struct GooseIllustratedKey: EnvironmentKey {
    static let defaultValue=false
}
private extension EnvironmentValues {
    var gooseIllustrated: Bool {
        get { self[GooseIllustratedKey.self] }
        set { self[GooseIllustratedKey.self]=newValue }
    }
}

/// Vector-only paper decorations. No interactive layer or external image assets.
/// Their geometry stays sharp at different display scales and is theme-aware.
struct GoosePaper: View {
    let color:Color
    var radius:CGFloat=18
    var stitched=false
    @Environment(\.colorScheme) private var scheme
    init(color:Color,radius:CGFloat=18,stitched:Bool=false) {
        self.color=color;self.radius=radius;self.stitched=stitched
    }
    var body:some View {
        let shape=RoundedRectangle(cornerRadius:radius)
        ZStack {
            shape.fill(color)
            shape.fill(LinearGradient(colors:[.white.opacity(scheme == .dark ? 0.025:0.22),.clear,.brown.opacity(scheme == .dark ? 0.10:0.055)],startPoint:.topLeading,endPoint:.bottomTrailing))
            Canvas {context,size in
                guard size.width>0,size.height>0 else{return}
                var seed:UInt64=0x75b3a19e
                func random()->CGFloat {seed=seed &* 6364136223846793005 &+ 1;return CGFloat((seed >> 40)&0xffffff)/CGFloat(0xffffff)}
                let count=min(4800,Int(size.width*size.height/65))
                var specks=Path(),flecks=Path()
                for index in 0..<count {
                    let x=random()*size.width,y=random()*size.height,r=0.25+random()*0.55
                    let rect=CGRect(x:x,y:y,width:r*2,height:r*1.35)
                    if index%3==0 {flecks.addEllipse(in:rect)} else {specks.addEllipse(in:rect)}
                }
                context.fill(specks,with:.color(.brown.opacity(scheme == .dark ? 0.13:0.083)))
                context.fill(flecks,with:.color(.white.opacity(scheme == .dark ? 0.08:0.29)))
            }.clipShape(shape)
            if stitched {
                shape.strokeBorder(Color(red:0.68,green:0.49,blue:0.26).opacity(scheme == .dark ? 0.62:0.67),lineWidth:1)
                RoundedRectangle(cornerRadius:max(0,radius-4)).strokeBorder(Color(red:0.74,green:0.56,blue:0.32).opacity(scheme == .dark ? 0.45:0.50),style:StrokeStyle(lineWidth:0.8,dash:[4,3])).padding(4)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
/// Rounded, folded ribbon ends, sitting behind a softly raised central band.
private struct GooseRibbonTail: Shape {
    func path(in r:CGRect)->Path {
        let w=r.width,h=r.height
        var p=Path()
        p.move(to:CGPoint(x:w*0.15,y:1))
        p.addQuadCurve(to:CGPoint(x:2,y:h*0.19),control:CGPoint(x:0,y:0))
        p.addLine(to:CGPoint(x:w*0.35,y:h*0.48))
        p.addQuadCurve(to:CGPoint(x:w*0.35,y:h*0.58),control:CGPoint(x:w*0.42,y:h*0.52))
        p.addLine(to:CGPoint(x:2,y:h-4))
        p.addQuadCurve(to:CGPoint(x:w*0.16,y:h-1),control:CGPoint(x:0,y:h))
        p.addQuadCurve(to:CGPoint(x:w-1,y:h-2),control:CGPoint(x:w*0.62,y:h-1))
        p.addLine(to:CGPoint(x:w-1,y:2));p.closeSubpath()
        return p
    }
}
struct GooseRibbonSurface:View {
    let tint:Color
    var navigation=false
    private var tailWidth:CGFloat {navigation ? 21:18}
    private var fold:CGFloat {navigation ? 9:8}
    private var edge:Color {.black.opacity(0.35)}
    var body:some View {
        ZStack {
            HStack(spacing:0) {
                tail
                Spacer(minLength:0)
                tail.scaleEffect(x:-1,y:1)
            }.padding(.vertical,3)
            // The dark folds meet the lighter upper face rather than showing
            // an outline through the fabric. The two tails are real layers.
            HStack {
                foldShade
                Spacer(minLength:0)
                foldShade.scaleEffect(x:-1,y:1)
            }.padding(.horizontal,fold).padding(.bottom,1)
            RoundedRectangle(cornerRadius:navigation ? 9:7)
                .fill(LinearGradient(stops:[
                    .init(color:tint.mix(with:.white,by:0.22),location:0),
                    .init(color:tint.mix(with:.white,by:0.08),location:0.20),
                    .init(color:tint,location:0.58),
                    .init(color:tint.mix(with:.black,by:0.16),location:1)
                ],startPoint:.top,endPoint:.bottom))
                .overlay {
                    RoundedRectangle(cornerRadius:navigation ? 9:7).strokeBorder(edge,lineWidth:0.9)
                }
                .overlay {
                    RoundedRectangle(cornerRadius:navigation ? 7:5)
                        .strokeBorder(LinearGradient(colors:[.white.opacity(0.46),.white.opacity(0.12),.black.opacity(0.12)],startPoint:.top,endPoint:.bottom),lineWidth:1)
                        .padding(1.7)
                }
                .padding(.horizontal,fold)
                .padding(.vertical,0.5)
                .shadow(color:.black.opacity(0.22),radius:1.6,x:0,y:1.5)
        }
        .shadow(color:.black.opacity(0.16),radius:1.8,x:0,y:2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    private var tail:some View {
        GooseRibbonTail()
            .fill(LinearGradient(colors:[tint.mix(with:.white,by:0.1),tint.mix(with:.black,by:0.27)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(GooseRibbonTail().stroke(edge,style:StrokeStyle(lineWidth:0.8,lineJoin:.round)))
            .frame(width:tailWidth)
    }
    private var foldShade:some View {
        Path {p in
            p.move(to:.zero);p.addLine(to:CGPoint(x:fold+4,y:2));p.addLine(to:CGPoint(x:fold+4,y:19));p.addLine(to:CGPoint(x:0,y:23));p.closeSubpath()
        }.fill(tint.mix(with:.black,by:0.34)).frame(width:fold+4,height:23)
    }
}
/// Small enamel-like glyphs: shaded faces, warm sculpted edges and a light
/// bevel. Native symbols remain semantic; the decorative layers are hidden.
struct GooseStoryIcon:View {
    let symbol:String
    var size:CGFloat=18
    var selected=false
    var ribbon=false

    private var colors:(Color,Color,Color) {
        if selected || ribbon {return (Color(red:1,green:0.99,blue:0.82),Color(red:0.92,green:0.77,blue:0.42),Color(red:0.28,green:0.29,blue:0.10))}
        if symbol.contains("bubble") || symbol.contains("leaf") || symbol.contains("paw") {
            return (Color(red:0.96,green:0.88,blue:0.50),Color(red:0.64,green:0.48,blue:0.19),Color(red:0.41,green:0.26,blue:0.11))
        }
        if symbol.contains("bag") || symbol.contains("waveform") || symbol.contains("gear") {
            return (Color(red:1,green:0.88,blue:0.54),Color(red:0.83,green:0.48,blue:0.13),Color(red:0.43,green:0.24,blue:0.09))
        }
        return (Color(red:1,green:0.92,blue:0.66),Color(red:0.8,green:0.61,blue:0.24),Color(red:0.42,green:0.29,blue:0.11))
    }
    private var glyph:some View {
        Image(systemName:symbol).symbolRenderingMode(.monochrome)
            .font(.system(size:size,weight:.semibold))
    }
    var body:some View {
        let (light,base,edge)=colors
        ZStack {
            // Precise, even outline, also around holes in gear/face glyphs.
            ForEach(0..<8,id:\.self) { i in
                let angle=Double(i)*Double.pi/4
                glyph.foregroundStyle(edge)
                    .offset(x:CGFloat(cos(angle))*0.65,y:CGFloat(sin(angle))*0.65+0.45)
            }
            glyph.foregroundStyle(edge).offset(y:1.2).shadow(color:.black.opacity(0.20),radius:1,x:0,y:1)
            glyph.foregroundStyle(LinearGradient(stops:[
                .init(color:light,location:0),
                .init(color:light.mix(with:base,by:0.28),location:0.34),
                .init(color:base,location:0.65),
                .init(color:base.mix(with:edge,by:0.23),location:1)
            ],startPoint:.topLeading,endPoint:.bottomTrailing))
            glyph.foregroundStyle(.white.opacity(0.38)).offset(x:-0.35,y:-0.6)
                .mask { glyph.foregroundStyle(.white) }
                .mask { LinearGradient(colors:[.white,.clear,.clear],startPoint:.top,endPoint:.bottom) }
        }.frame(width:size+4,height:size+4)
            .accessibilityHidden(true)
    }
}
private struct GooseRibbon: View {
    let text:String
    var tint:Color=Color(red:0.35,green:0.45,blue:0.20)
    var icon:String?=nil
    var body:some View {
        HStack(spacing:7) {
            if let icon {GooseStoryIcon(symbol:icon,size:12,ribbon:true)}
            Text(text).font(.system(size:12,weight:.bold,design:.rounded)).tracking(0.55)
                .lineLimit(1).minimumScaleFactor(0.74)
                .shadow(color:.black.opacity(0.30),radius:0.5,x:0,y:0.8)
        }
        .foregroundStyle(Color(red:1,green:0.97,blue:0.87))
        .padding(.horizontal,19).padding(.vertical,5)
        .background {GooseRibbonSurface(tint:tint)}
    }
}
/// Stable pseudo-random botanicals based on the section title. An ordinary
/// refresh never changes the decoration, focus or layout.
private struct GooseSprig:View {
    var flipped=false
    var variant:Int=0
    // Fresh arrangement on each launch, stable for every card during the
    // session (a settings timer tick never rerolls the ornament).
    private static let decorationSeed=UInt64.random(in:1...UInt64.max)
    static func variant(for title:String)->Int {
        let hash=title.utf8.reduce(decorationSeed){($0 ^ UInt64($1)) &* 16777619}
        return Int((hash ^ (hash >> 32)) % 5)
    }
    static func variantFixture()->Bool {
        let names=(0..<100).map{"section-\($0)"}
        let first=names.map(variant(for:))
        return first==names.map(variant(for:)) && Set(first)==Set(0..<5)
    }
    var body:some View {
        Canvas {ctx,size in
            let w=size.width,h=size.height
            let edge=Color(red:0.35,green:0.43,blue:0.17)
            let stemColor=Color(red:0.43,green:0.49,blue:0.22)
            func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:w*x,y:h*y)}
            func ellipse(_ center:CGPoint,_ radius:CGFloat)->Path {Path(ellipseIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2))}
            func leaf(base:CGPoint,tip:CGPoint,tint:Color,thickness:CGFloat) {
                let mid=CGPoint(x:(base.x+tip.x)/2,y:(base.y+tip.y)/2)
                let dx=tip.x-base.x,dy=tip.y-base.y,length=max(1,hypot(dx,dy))
                let nx = -dy/length*thickness,ny=dx/length*thickness
                var p=Path()
                p.move(to:base);p.addQuadCurve(to:tip,control:CGPoint(x:mid.x+nx,y:mid.y+ny))
                p.addQuadCurve(to:base,control:CGPoint(x:mid.x-nx,y:mid.y-ny));p.closeSubpath()
                ctx.fill(p,with:.linearGradient(Gradient(colors:[tint.mix(with:.white,by:0.26),tint,tint.mix(with:edge,by:0.37)]),startPoint:CGPoint(x:mid.x+nx,y:mid.y+ny),endPoint:CGPoint(x:mid.x-nx,y:mid.y-ny)))
                ctx.stroke(p,with:.color(edge.opacity(0.92)),style:StrokeStyle(lineWidth:0.65,lineJoin:.round))
                var vein=Path();vein.move(to:base);vein.addLine(to:CGPoint(x:base.x+dx*0.79,y:base.y+dy*0.79))
                ctx.stroke(vein,with:.color(edge.opacity(0.53)),lineWidth:0.42)
            }
            func branch(_ start:CGPoint,_ end:CGPoint,_ control:CGPoint,count:Int,spread:CGFloat,leafTint:Color) {
                var stem=Path();stem.move(to:start);stem.addQuadCurve(to:end,control:control)
                ctx.stroke(stem,with:.color(stemColor),style:StrokeStyle(lineWidth:1.1,lineCap:.round))
                for i in 0..<count {
                    let t=CGFloat(i+1)/CGFloat(count+1),q=1-t
                    let b=CGPoint(x:q*q*start.x+2*q*t*control.x+t*t*end.x,y:q*q*start.y+2*q*t*control.y+t*t*end.y)
                    let dx=2*q*(control.x-start.x)+2*t*(end.x-control.x),dy=2*q*(control.y-start.y)+2*t*(end.y-control.y)
                    let len=max(1,hypot(dx,dy)),side:CGFloat=i%2==0 ? -1:1
                    let scale=spread*(1-0.27*t)
                    let tip=CGPoint(x:b.x+(dx/len*0.72-dy/len*side)*scale,y:b.y+(dy/len*0.72+dx/len*side)*scale)
                    leaf(base:b,tip:tip,tint:leafTint.mix(with:.yellow,by:Double(i%3)*0.035),thickness:scale*0.35)
                }
                let dx=end.x-control.x,dy=end.y-control.y,len=max(1,hypot(dx,dy))
                leaf(base:end,tip:CGPoint(x:end.x+dx/len*spread*0.49,y:end.y+dy/len*spread*0.49),tint:leafTint,thickness:spread*0.25)
            }
            func flower(_ c:CGPoint,_ r:CGFloat,_ tone:Color) {
                for i in 0..<5 {
                    let a=Double(i)*Double.pi*2/5
                    let petal=CGPoint(x:c.x+CGFloat(cos(a))*r,y:c.y+CGFloat(sin(a))*r)
                    let p=ellipse(petal,r*0.74)
                    ctx.fill(p,with:.linearGradient(Gradient(colors:[tone.mix(with:.white,by:0.45),tone]),startPoint:CGPoint(x:petal.x,y:petal.y-r),endPoint:CGPoint(x:petal.x,y:petal.y+r)))
                    ctx.stroke(p,with:.color(tone.mix(with:.brown,by:0.38)),lineWidth:0.42)
                }
                ctx.fill(ellipse(c,r*0.56),with:.color(Color(red:0.91,green:0.68,blue:0.25)))
                ctx.stroke(ellipse(c,r*0.56),with:.color(.brown.opacity(0.75)),lineWidth:0.45)
            }
            let green=Color(red:0.58,green:0.66,blue:0.28)
            let olive=Color(red:0.67,green:0.67,blue:0.30)
            let unit=min(w,h)
            switch variant%5 {
            case 1:
                branch(point(0.10,0.83),point(0.77,0.18),point(0.58,0.76),count:4,spread:unit*0.22,leafTint:olive)
                flower(point(0.47,0.28),unit*0.10,Color(red:0.92,green:0.68,blue:0.46))
                flower(point(0.79,0.51),unit*0.075,Color(red:0.95,green:0.83,blue:0.57))
            case 2:
                branch(point(0.12,0.83),point(0.78,0.18),point(0.44,0.59),count:7,spread:unit*0.20,leafTint:Color(red:0.69,green:0.55,blue:0.24))
                for c in [point(0.67,0.51),point(0.76,0.61),point(0.83,0.42)] {
                    let p=ellipse(c,unit*0.086)
                    ctx.fill(p,with:.linearGradient(Gradient(colors:[Color(red:0.92,green:0.58,blue:0.30),Color(red:0.61,green:0.24,blue:0.17)]),startPoint:CGPoint(x:c.x-2,y:c.y-2),endPoint:CGPoint(x:c.x+2,y:c.y+2)))
                    ctx.stroke(p,with:.color(.brown.opacity(0.90)),lineWidth:0.5)
                }
            case 3:
                branch(point(0.13,0.86),point(0.55,0.15),point(0.26,0.48),count:5,spread:unit*0.24,leafTint:green)
                branch(point(0.15,0.82),point(0.87,0.47),point(0.52,0.83),count:4,spread:unit*0.20,leafTint:olive)
            case 4:
                branch(point(0.12,0.83),point(0.82,0.24),point(0.50,0.76),count:8,spread:unit*0.18,leafTint:green)
                flower(point(0.45,0.26),unit*0.07,Color(red:0.95,green:0.83,blue:0.40))
            default:
                branch(point(0.10,0.85),point(0.80,0.17),point(0.56,0.77),count:6,spread:unit*0.28,leafTint:green)
            }
        }.scaleEffect(x:flipped ? -1:1,y:1)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
private func gooseRibbonTint(_ title:String)->Color {
    if title.contains("РАЗМЕР") || title.contains("РЕНДЕР") || title.contains("ЗВУК") || title.contains("НАБЛЮДЕНИ") || title.contains("ИНТЕЛЛЕКТ") {
        return Color(red:0.26,green:0.43,blue:0.54)
    }
    if title.contains("ГАРДЕРОБ") || title.contains("КУРСОР") || title.contains("ШУТ") || title.contains("ЧАСТОТА") || title.contains("УЗОР") {
        return Color(red:0.67,green:0.34,blue:0.21)
    }
    return Color(red:0.37,green:0.47,blue:0.22)
}

/// Screen permission and the current observation switch are distinct.
private enum GooseObservationStatus: Equatable {
    case noPermission, ready, active

    init(allowed: Bool, enabled: Bool) {
        self = !allowed ? .noPermission : (enabled ? .active : .ready)
    }

    var color: Color {
        switch self {
        case .noPermission: return Color(red: 0.79, green: 0.22, blue: 0.22)
        case .ready: return Color(red: 0.85, green: 0.60, blue: 0.13)
        case .active: return Color(red: 0.28, green: 0.68, blue: 0.33)
        }
    }

    var label: String {
        switch self {
        case .noPermission: return "Нет разрешения"
        case .ready: return "Наблюдение выключено"
        case .active: return "Наблюдение включено"
        }
    }

    var detail: String {
        switch self {
        case .noPermission: return "Запись экрана не разрешена в macOS."
        case .ready: return "Разрешение записи экрана выдано, но гусь не наблюдает."
        case .active: return "Разрешение записи экрана выдано, гусь наблюдает."
        }
    }
}

private struct GooseSettingRow<Control: View>: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    let title: String
    let detail: String
    @ViewBuilder let control: Control

    init(_ title: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.title = title; self.detail = detail; self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.system(size: 12)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.vertical, 12)
    }
}

private struct GooseSettingsCard<Content: View>: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    let title: String?
    let icon: String?
    @ViewBuilder let content: Content
    init(_ title: String? = nil, icon: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.icon = icon; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                if illustrated {
                    HStack {
                        GooseRibbon(text:title,tint:gooseRibbonTint(title),icon:icon)
                        Spacer(minLength:2)
                        GooseSprig(flipped:true,variant:GooseSprig.variant(for:title)).frame(width:48,height:30)
                    }.padding(.top,1).padding(.bottom,9)
                } else {
                HStack(spacing: 9) {
                    if let icon {
                        Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.sage)
                    }
                    Text(title).font(.system(size: 11, weight: .bold)).tracking(0.7)
                        .foregroundStyle(palette.sage)
                }
                .padding(.top, 2).padding(.bottom, 7)
                }
            }
            content
        }
        .padding(.horizontal, 18).padding(.vertical, illustrated ? 11:13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if illustrated {GoosePaper(color:palette.card,radius:16,stitched:true).shadow(color:.brown.opacity(0.13),radius:2,x:0,y:2)}
            else {RoundedRectangle(cornerRadius:19).fill(palette.card)}
        }

    }
}

private struct GooseSeparator: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    var body: some View {
        if illustrated {
            GeometryReader {proxy in
                Path {p in p.move(to:.zero);p.addLine(to:CGPoint(x:proxy.size.width,y:0))}
                    .stroke(palette.stroke,style:StrokeStyle(lineWidth:0.8,dash:[5,3]))
            }.frame(height:1)
        } else {Rectangle().fill(palette.stroke).frame(height:1)}
    }
}

private struct GooseChoice: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    struct Option {
        let id: Int
        let title: String
        let icon: String?
        init(_ id: Int, _ title: String, icon: String? = nil) { self.id = id; self.title = title; self.icon = icon }
    }
    let options: [Option]
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 5) {
            ForEach(options, id: \.id) { option in
                let active = selection == option.id
                Button {
                    selection = option.id
                } label: {
                    HStack(spacing: 5) {
                        if let icon = option.icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                        Text(option.title).font(.system(size: 12, weight: active ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.78)
                    }
                    .foregroundStyle(active ? palette.selectionInk : palette.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 5)
                    .background(active ? palette.sage : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(GooseScaleButtonStyle())
                .accessibilityAddTraits(active ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(palette.pale, in: RoundedRectangle(cornerRadius: 12))

    }
}

private struct GooseLevelSlider: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    let title: String
    let ticks: [String]
    let detail: [String]
    @Binding var selection: Int

    private var selected: Int { min(max(selection, 0), ticks.count - 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 5)
                Text(ticks[selected]).font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(palette.sage)
            }
            Text(detail[selected]).font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Slider(value: Binding(get: { Double(selected) }, set: { selection = Int($0.rounded()) }),
                   in: 0...Double(ticks.count - 1), step: 1)
                .tint(palette.sage)
                .accessibilityLabel(title)
                .accessibilityValue(ticks[selected] + ", " + detail[selected])
            HStack(spacing: 1) {
                ForEach(ticks.indices, id: \.self) { index in
                    Button {
                        selection = index
                    } label: {
                        Text(ticks[index]).font(.system(size: 10, weight: selected == index ? .bold : .medium))
                            .foregroundStyle(selected == index ? palette.sage : palette.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(selected == index ? palette.lightSage : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(GooseScaleButtonStyle())
                    .accessibilityAddTraits(selected == index ? [.isSelected] : [])
                }
            }
        }
        .padding(.vertical, 12)
    }
}

@MainActor private struct GooseSettingsView: View {
    @ObservedObject var model: GooseSettingsModel
    private var illustrated:Bool {model.state.settingsIllustrated}
    private var palette:GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    @ObservedObject private var providerStore = GooseProviderStore.shared
    @ObservedObject private var providerUI = GooseProviderSettingsModel.shared
    private var tab: GooseSettingsTab { model.tab }
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if tab == .conversations,model.selectedConversationID != nil {
                        GooseConversationsView(model:model)
                            .padding(.horizontal,GooseSettingsLayout.contentInset).padding(.top,6).padding(.bottom,20)
                            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                    } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 13) {
                                switch tab {
                                case .general: general
                                case .behaviour: behaviour
                                case .appearance: appearance
                                case .shop: shop
                                case .fun: fun
                                case .sounds: sounds
                                case .audio: audio
                                case .intelligence: intelligence
                                case .activity: activity
                                case .statistics: statisticsScreen
                                case .conversations: GooseConversationsView(model: model)
                                case .about: about
                                }
                            }
                            .padding(.horizontal, GooseSettingsLayout.contentInset).padding(.top, 6).padding(.bottom, 24)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .modifier(GooseTopScrollFade())
                        .id(tab.rawValue + (tab == .conversations ? (model.selectedConversationID?.uuidString ?? "list") : ""))
                        .scrollIndicators(.visible)
                        .task(id: model.observationNavigationRequest) {
                            guard tab == .intelligence, let request = model.observationNavigationRequest else { return }
                            // Let the tab's new scroll content finish its first layout.
                            try? await Task.sleep(for: .milliseconds(120))
                            guard !Task.isCancelled, tab == .intelligence,
                                  model.observationNavigationRequest == request else { return }
                            proxy.scrollTo("observation-settings", anchor: .top)
                            model.observationNavigationRequest = nil
                        }
                    }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if illustrated {GoosePaper(color:palette.canvas,radius:0)}
                    else {palette.canvas}
                }
            }
            footer
        }
        .frame(minWidth: 758, idealWidth: 1185, minHeight: 580, idealHeight: 930)
        .background {
            if illustrated {GoosePaper(color:palette.canvas,radius:0)}
            else {palette.canvas}
        }
        .overlay {
            if illustrated {RoundedRectangle(cornerRadius:14).strokeBorder(palette.stroke.opacity(0.8),lineWidth:1).padding(5).allowsHitTesting(false).accessibilityHidden(true)}
        }
        .tint(palette.sage)
        .foregroundStyle(palette.ink)
        .environment(\.gooseIllustrated,illustrated)
        .preferredColorScheme(model.state.settingsTheme == 1 ? .light : model.state.settingsTheme == 2 ? .dark : nil)
        .disabled(model.showGacha)
        .accessibilityHidden(model.showGacha)
        .overlay {
            if model.showGacha {
                GooseGachaView(balance:model.state.coinBalance,owned:model.state.ownedHatIDs,lastHat:model.state.lastGachaHat.flatMap{GooseHat(rawValue:$0)},
                    onRoll:{model.spinGacha()},onEquip:{hat in model.perform{$0.setGooseHat(hat.rawValue)}},onClose:{withAnimation(.easeOut(duration:0.20)){model.showGacha=false}},autoFixtureSpin:model.gachaFixture)
                    .transition(.opacity)
            }
        }
        .onReceive(timer) { _ in
            if GooseSettingsController.shared.isVisible { model.refresh() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .center, spacing: illustrated ? 3:5) {
                Button {
                    model.perform { $0.settingsQuack() }
                } label: {
                    ZStack {
                        if illustrated {
                            HStack(spacing:44) {GooseSprig().frame(width:29,height:36);GooseSprig(flipped:true).frame(width:29,height:36)}
                            Circle().fill(palette.pale).overlay(Circle().strokeBorder(palette.stroke,lineWidth:1)).frame(width:64,height:64)
                            Circle().strokeBorder(palette.stroke.opacity(0.6),lineWidth:0.8).frame(width:57,height:57)
                        } else {
                            Circle().fill(palette.lightSage).frame(width: 60, height: 60)
                            Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1).frame(width:52,height:52)
                        }
                        if let path = Bundle.main.url(forResource: "Goose", withExtension: "icns"),
                           let image = NSImage(contentsOf: path) {
                            Image(nsImage: image).resizable().scaledToFit().frame(width: 56, height: 56)
                        } else {
                            Text("🪿").font(.system(size: 40))
                        }
                    }
                    .contentShape(Circle())
                    .accessibilityHidden(true)
                }
                .buttonStyle(GooseScaleButtonStyle())
                .help("Нажми на гуся — он крякнет")
                .accessibilityLabel("Крякнуть гусём")
                Text("Yet Another Goose")
                    .font(.system(size:15,weight:.heavy,design:illustrated ? .serif:.rounded)).foregroundStyle(palette.ink)
                Text("Маленький сосед ✦")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                if illustrated {GooseRibbon(text:model.state.gooseName).frame(maxWidth:170)}
                else {Text(model.state.gooseName).font(.system(size:14,weight:.bold,design:.rounded)).foregroundStyle(palette.sage).lineLimit(1)}
            }
            .frame(maxWidth: .infinity)
            if model.state.featureEnabled(.hats) {
            Button {
                withAnimation(.easeInOut(duration:0.15)){model.tab = .shop}
            } label:{
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:8) {
                        coinIcon(size:25)
                        VStack(alignment:.leading,spacing:1) {
                            Text(model.state.coinBalance.formatted()).font(.system(size:16,weight:.heavy,design:.rounded)).monospacedDigit()
                            Text("QuackCoin · из \(GooseWallet.balanceLimit.formatted())").font(.system(size:10,weight:.medium)).lineLimit(1).minimumScaleFactor(0.78)
                        }
                        Spacer(minLength:3)
                        Image(systemName:"chevron.right").font(.system(size:9,weight:.semibold))
                    }
                    coinCapacityBar(height:4)
                }
                .foregroundStyle(palette.coinInk)
                .padding(.horizontal,10).padding(.vertical,8)
                .frame(maxWidth:.infinity,alignment:.leading)
                .background(palette.coinWash,in:RoundedRectangle(cornerRadius:11))
                .overlay{if illustrated {RoundedRectangle(cornerRadius:11).strokeBorder(palette.coinStroke,lineWidth:1)}}

            }.buttonStyle(GooseScaleButtonStyle())
             .accessibilityLabel("Баланс: \(model.state.coinBalance) QuackCoin")
             .accessibilityHint("Открыть магазин")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: illustrated ? 2:4) {
                    Text("НАСТРОЙКИ").font(.system(size: 10, weight: .bold)).tracking(1)
                        .foregroundStyle(palette.muted).padding(.leading, 9).padding(.bottom, 3)
                    ForEach(GooseSettingsTab.allCases.filter{model.tabVisible($0)}) { item in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { model.tab = item }
                        } label: {
                            HStack(spacing: 10) {
                                if illustrated {
                                    GooseStoryIcon(symbol:item.icon,size:17,selected:tab==item).frame(width:23)
                                } else {
                                    Image(systemName:item.icon).font(.system(size:13,weight:.semibold)).frame(width:20)
                                }
                                Text(item == .activity ? "Очередь и лог" : item.title).font(.system(size: 12, weight: tab == item ? .semibold : .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if item == .intelligence {
                                    Circle().fill(model.state.observationStatus.color)
                                        .frame(width: 9, height: 9)
                                        .overlay(Circle().strokeBorder(tab == item ? Color.white : Color.white.opacity(0.8), lineWidth: 1))
                                        .help(model.state.observationStatus.detail)
                                        .accessibilityLabel(model.state.observationStatus.label)
                                }
                            }
                            .foregroundStyle(tab == item ? (illustrated ? Color(red:1,green:0.97,blue:0.86):palette.selectionInk) : palette.ink)
                            .padding(.horizontal, illustrated ? 14:11).padding(.vertical, illustrated ? (tab == item ? 6:3):6)
                            .background {
                                if illustrated && tab == item {
                                    GooseRibbonSurface(tint:Color(red:0.36,green:0.48,blue:0.24),navigation:true)
                                        .padding(.horizontal,2).padding(.vertical,-1)
                                } else {RoundedRectangle(cornerRadius:11).fill(tab == item ? palette.sage:Color.clear)}
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(GooseScaleButtonStyle())
                        .accessibilityAddTraits(tab == item ? [.isSelected] : [])
                    }
                }
            }
            .modifier(GooseTopScrollFade(fadesBottom:true))
            .scrollBounceBehavior(.basedOnSize)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Circle().fill(providerBadgeColor).frame(width: 7, height: 7)
                    Text(providerStore.selectedProfile.name)
                        .font(.system(size: 11, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(providerBadgeHint)
                    .font(.system(size: 10)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Button {
                    model.perform { $0.checkUpdatesNow() }
                } label: {
                    Label("Проверить обновления", systemImage: "arrow.clockwise.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.sage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GooseScaleButtonStyle())
                Text("Версия "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"))
                    .font(.system(size:10,weight:.medium))
                    .foregroundStyle(palette.muted)
                    .monospacedDigit()
                HStack(spacing: 3) {
                    Text("Crafted by")
                        .foregroundStyle(palette.muted)
                    Link("FoXonWave", destination: URL(string: "https://foxonwave.dev")!)
                        .foregroundStyle(palette.sage)
                        .help("Открыть foxonwave.dev")
                        .accessibilityLabel("FoXonWave — открыть сайт автора")
                }
                .font(.system(size: 10, weight: .medium))
            }
        }
        .padding(.horizontal, 14).padding(.top, 18).padding(.bottom, 9)
        .frame(width:illustrated ? 216:203)
        .background {
            if illustrated {GoosePaper(color:palette.sidebar,radius:18,stitched:true)}
            else {UnevenRoundedRectangle(topLeadingRadius:0,bottomLeadingRadius:0,bottomTrailingRadius:21,topTrailingRadius:21).fill(palette.sidebar)}
        }
        .padding(.leading,illustrated ? GooseSettingsLayout.contentInset:0)
        // The real settings window uses a transparent full-size title bar.
        // Leave the native traffic lights in the canvas, above the green panel.
        .padding(.top,30)
        .padding(.bottom,26)
    }

    private var providerBadgeColor: Color {
        let selected = providerStore.selectedProfile
        switch selected.kind {
        case .apple: return model.state.aiAvailable ? palette.sage : palette.orange
        case .chatgpt: return providerUI.authConnected ? palette.sage : palette.orange
        case .compatible:
            return providerUI.testedProfileID == selected.id ? palette.sage : palette.muted
        }
    }

    private var providerBadgeHint: String {
        let selected = providerStore.selectedProfile
        switch selected.kind {
        case .apple: return model.state.chosenAIHint
        case .chatgpt: return providerUI.authConnected ? "Беседы через ChatGPT" : "Требуется вход в ChatGPT"
        case .compatible:
            return selected.isRemote ? "Беседы через удалённый API" : "Беседы через локальный сервер"
        }
    }

    private func resourceLink(_ title:String,detail:String,icon:String,url:String,primary:Bool=false)->some View {
        Link(destination:URL(string:url)!) {
            HStack(spacing:11) {
                ZStack {
                    RoundedRectangle(cornerRadius:10).fill(primary ? palette.lightSage : palette.coinWash)
                    if illustrated {GooseStoryIcon(symbol:icon,size:22)}
                    else {Image(systemName:icon).font(.system(size:20,weight:.semibold)).foregroundStyle(palette.sage)}
                }.frame(width:44,height:44)
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.system(size:13,weight:.semibold)).foregroundStyle(palette.ink).lineLimit(1).minimumScaleFactor(0.82)
                    Text(detail).font(.system(size:11,weight:.medium)).foregroundStyle(palette.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength:2)
                Image(systemName:"arrow.up.right").font(.system(size:10,weight:.semibold))
                    .foregroundStyle(palette.sage)
            }
            .padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .background(primary ? palette.lightSage.opacity(0.40):palette.pale,in:RoundedRectangle(cornerRadius:12))
            .overlay {if illustrated {RoundedRectangle(cornerRadius:12).strokeBorder(palette.stroke.opacity(0.66),lineWidth:0.8)}}
            .contentShape(RoundedRectangle(cornerRadius:12))
        }
        .buttonStyle(GooseScaleButtonStyle())
        .accessibilityLabel(title+", "+detail)
        .accessibilityHint("Открыть в браузере")
    }

    @ViewBuilder private var about: some View {
        GooseSettingsCard("АВТОР", icon:"person.crop.circle") {
            VStack(alignment:.leading,spacing:12) {
                Text("Vlad Gorokhov · FoXonWave")
                    .font(.system(size:21,weight:.semibold,design:illustrated ? .serif:.rounded))
                    .foregroundStyle(palette.ink)
                Text("Больше десяти лет профессионально занимаюсь разработкой программного обеспечения. В свободное время создаю небольшие проекты из любопытства и ради удовольствия. Хочется, чтобы они приносили радость не только мне, но и другим. Yet Another Goose — один из таких проектов.")
                    .font(.system(size:13)).foregroundStyle(palette.ink)
                    .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                GooseSeparator()
                Text("Где меня найти").font(.system(size:13,weight:.semibold)).foregroundStyle(palette.muted)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:180),spacing:10)],spacing:10) {
                    resourceLink("Сайт",detail:"foxonwave.dev",icon:"globe",url:"https://foxonwave.dev/")
                    resourceLink("GitHub",detail:"FoXonWave",icon:"chevron.left.forwardslash.chevron.right",url:"https://github.com/FoXonWave")
                    resourceLink("Telegram",detail:"@foxonwave",icon:"paperplane.fill",url:"https://t.me/foxonwave")
                    resourceLink("X",detail:"@foxonwave",icon:"at",url:"https://x.com/foxonwave")
                }
            }.padding(.vertical,4)
        }
        GooseSettingsCard("ПОДДЕРЖКА",icon:"heart") {
            VStack(alignment:.leading,spacing:12) {
                Text("Спасибо, что поселили гуся на своём Mac! Если он поднимает вам настроение, вы можете поддержать разработку или предложить идею на GitHub.")
                    .font(.system(size:13)).foregroundStyle(palette.ink)
                    .fixedSize(horizontal:false,vertical:true)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:260),spacing:10)],spacing:10) {
                    resourceLink("Поддержать проект",detail:"foxonwave.dev",icon:"heart.fill",url:"https://foxonwave.dev/#support",primary:true)
                    resourceLink("Предложить идею",detail:"GitHub Issues",icon:"lightbulb.fill",url:"https://github.com/FoXonWave/Yet-Another-Goose/issues")
                }
            }.padding(.vertical,4)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing:8) {
                if illustrated {GooseSprig().frame(width:31,height:32)}
                Text(tab.title).font(.system(size:illustrated ? 32:28,weight:illustrated ? .heavy:.bold,design:illustrated ? .serif:.rounded))
                    .foregroundStyle(palette.ink)
                if illustrated {GooseSprig(flipped:true).frame(width:35,height:29)}
            }
            Text(tab.subtitle).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, illustrated ? 33:48).padding(.horizontal, 28).padding(.bottom, illustrated ? 12:18)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.sage)
            Text(tab == .intelligence && model.roleDirty ? "Роль ещё не сохранена" : "Изменения сохраняются автоматически").font(.system(size: 11, weight: .medium))
            Spacer()
            Button {
                model.logSection = 0
                withAnimation(.easeInOut(duration: 0.15)) { model.tab = .activity }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet.rectangle").font(.system(size: 10, weight: .semibold))
                    Text("В очереди: \(model.state.queueCount)").font(.system(size: 11, weight: .semibold))
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(palette.sage)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(palette.lightSage.opacity(0.72), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(GooseScaleButtonStyle())
            .accessibilityHint("Открыть список действий")
            Spacer(minLength: 5)
            Button {
                model.perform { $0.quit() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "power").font(.system(size: 11, weight: .semibold))
                    Text("Выйти из приложения").font(.system(size: 11, weight: .semibold))
                    Text("⌘G").font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(palette.orange)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(palette.orangeWash, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(GooseScaleButtonStyle())
            .accessibilityLabel("Выйти из приложения")
            .accessibilityHint("Полностью закрыть гуся")
        }
        .foregroundStyle(palette.muted)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(palette.pale)
        .overlay(alignment: .top) { GooseSeparator() }
    }

    private var behaviour: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ПРОГУЛКИ", icon: "leaf.fill") {
                Text("Где живёт гусь").font(.system(size: 14, weight: .semibold))
                GooseChoice(options: [
                    .init(0, "Поверх", icon: "square.on.square"),
                    .init(1, "Под окнами", icon: "macwindow"),
                    .init(2, "Авто", icon: "sparkles")
                ], selection: model.pick(\.layer) { $0.changeLayer($1) })
                .padding(.top, 8)
                Text(model.state.layer == 0 ? "Всегда поверх приложений." : model.state.layer == 1 ? "Гуляет за окнами приложений." : "Иногда прячется, иногда выходит погулять.")
                    .font(.system(size: 12)).foregroundStyle(palette.muted)
                    .padding(.top, 5).padding(.bottom, 4)
            }
            GooseSettingsCard("КУРСОР", icon: "cursorarrow.motionlines") {
                toggle("Преследовать курсор", "Гусь отправляется за указателем по экрану.", model.toggle(\.follows) { $0.toggleFollow() })
                GooseSeparator()
                if model.state.featureEnabled(.cursorTheft){
                toggle("Проказничать с мышью", model.state.canGrab ? "Иногда хватает курсор и немного его тащит." : "Недоступно: не удалось зарегистрировать ⌘G.", model.toggle(\.grabs) { $0.togglePrank() })
                    .disabled(!model.state.canGrab && !model.state.grabs)
                }
            }
            GooseSettingsCard("ОТДЫХ", icon: "moon.stars.fill") {
                GooseSettingRow("Отдых", "Гусь время от времени спит и просыпается самостоятельно.") {
                    Image(systemName: "moon.stars.fill").font(.system(size: 20))
                        .foregroundStyle(palette.sage)
                }
            }
        }
    }

    private var plumageOptions: [(name: String, color: Color)] {
        let rubber=model.state.bodyStyle==GooseBodyStyle.rubber.rawValue
        var options=zip(rubber ? Goose3DView.rubberNames:Goose3DView.plumageNames,rubber ? Goose3DView.rubberColors:Goose3DView.plumageColors).map { name,hex in
            (name,Self.rgbColor(hex))
        }
        if rubber {options.append(("Свой цвет",Self.rgbColor(model.state.rubberCustomColor)))}
        return options
    }
    private static func rgbColor(_ hex:UInt32)->Color {
        Color(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
    }
    private static func rgbHex(_ color:Color)->UInt32? {
        guard let c=NSColor(color).usingColorSpace(.sRGB) else{return nil}
        let r=UInt32((max(0,min(1,c.redComponent))*255).rounded()),g=UInt32((max(0,min(1,c.greenComponent))*255).rounded()),b=UInt32((max(0,min(1,c.blueComponent))*255).rounded())
        return r<<16 | g<<8 | b
    }
    private func rubberColorPicker(_ title:String,hex:UInt32,apply:@escaping(UInt32)->Void)->some View {
        ColorPicker(title,selection:Binding(get:{Self.rgbColor(hex)},set:{newValue in
            if let value=Self.rgbHex(newValue){apply(value)}
        }),supportsOpacity:false)
        .font(.system(size:12,weight:.medium)).foregroundStyle(palette.ink)
    }
    private var rubberPatternCard:some View {
        GooseSettingsCard("УЗОР",icon:"circle.grid.3x3.fill") {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:98),spacing:8)],spacing:8) {
                ForEach(RubberPattern.allCases,id:\.rawValue){pattern in
                    let active=model.state.rubberPattern==pattern.rawValue
                    Button {model.perform{$0.setRubberPattern(pattern.rawValue)}} label:{
                        VStack(spacing:6){
                            ZStack(alignment:.bottomTrailing) {
                                if let url=Bundle.main.url(forResource:"RubberPattern-\(pattern.rawValue)",withExtension:"png"),let art=NSImage(contentsOf:url){
                                    Image(nsImage:art).resizable().scaledToFit().frame(width:84,height:64)
                                }else{
                                    Image(systemName:patternSymbol(pattern)).font(.system(size:25)).frame(width:84,height:64)
                                }
                                if active {Image(systemName:"checkmark.circle.fill").foregroundStyle(palette.sage).font(.system(size:17))}
                            }
                            Text(pattern.title).font(.system(size:11,weight:active ? .semibold:.medium)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(palette.ink)
                        }
                        .frame(maxWidth:.infinity).padding(.vertical,10)
                        .background(active ? palette.lightSage:palette.pale,in:RoundedRectangle(cornerRadius:11))
                        .overlay{RoundedRectangle(cornerRadius:11).strokeBorder(active ? palette.sage:(illustrated ? palette.stroke.opacity(0.75):Color.clear),lineWidth:active ? 1.5:(illustrated ? 0.8:0))}
                    }.buttonStyle(GooseScaleButtonStyle()).accessibilityLabel(pattern.title).accessibilityAddTraits(active ? [.isSelected]:[])
                }
            }
            if let pattern=RubberPattern(rawValue:model.state.rubberPattern),pattern.colorCount>0 {
                Divider().padding(.vertical,6)
                ForEach(0..<pattern.colorCount,id:\.self){index in
                    rubberColorPicker(pattern.colorCount==1 ? "Цвет узора":"Цвет узора \(index+1)",hex:model.state.rubberPatternColors.indices.contains(index) ? model.state.rubberPatternColors[index] : RubberAppearance.defaultPattern[index]) {value in
                        model.perform{$0.setRubberPatternColor(index,value)}
                    }
                }
            }
        }
    }
    private func patternSymbol(_ pattern:RubberPattern)->String {
        switch pattern {
        case .none:return "circle.fill"
        case .dots:return "circle.grid.3x3.fill"
        case .stripes:return "line.3.horizontal"
        case .hearts:return "heart.fill"
        case .waves:return "water.waves"
        case .camo:return "viewfinder"
        case .siamese:return "circle.lefthalf.filled"
        case .gradient:return "circle.dotted"
        case .stars:return "star.fill"
        case .speckles:return "sparkles"
        }
    }
    private func plumageImage(_ index:Int)->NSImage? {
        Bundle.main.url(forResource:"Plumage-\(index)",withExtension:"png").flatMap{NSImage(contentsOf:$0)}
    }

    private func bodyStyleImage(_ style:GooseBodyStyle)->NSImage? {
        Bundle.main.url(forResource:"BodyStyle-\(style.rawValue)",withExtension:"png").flatMap{NSImage(contentsOf:$0)}
    }
    private func bodyStyleCard(_ style:GooseBodyStyle)->some View {
        let selected=model.state.bodyStyle==style.rawValue
        return Button {
            model.perform{ $0.setBodyStyle(style.rawValue) }
        } label: {
            VStack(spacing:6){
                ZStack(alignment:.bottomTrailing){
                    if let icon=bodyStyleImage(style){Image(nsImage:icon).resizable().scaledToFit().frame(width:illustrated ? 79:98,height:illustrated ? 60:72)}
                    else if style == .custom {Image(systemName:"slider.horizontal.3").font(.system(size:32,weight:.medium)).foregroundStyle(palette.sage).frame(width:illustrated ? 79:98,height:illustrated ? 60:72)}
                    else {Text("🪿").font(.system(size:30*style.factor)).frame(width:illustrated ? 79:98,height:illustrated ? 60:72)}
                    if selected {Image(systemName:"checkmark.circle.fill").foregroundStyle(palette.sage).font(.system(size:17))}
                }
                Text(style.title).font(.system(size:11,weight:selected ? .semibold:.medium)).lineLimit(2).multilineTextAlignment(.center).frame(minHeight:illustrated ? 25:28).foregroundStyle(palette.ink)
            }
            .frame(maxWidth:.infinity).padding(.vertical,illustrated ? 7:9)
            .background(selected ? palette.lightSage:palette.pale,in:RoundedRectangle(cornerRadius:11))
            .overlay{RoundedRectangle(cornerRadius:11).strokeBorder(selected ? palette.sage:(illustrated ? palette.stroke.opacity(0.75):Color.clear),lineWidth:selected ? 1.5:(illustrated ? 0.8:0))}
        }.buttonStyle(GooseScaleButtonStyle()).accessibilityLabel(style.title).accessibilityAddTraits(selected ? [.isSelected]:[])
    }
    @ViewBuilder private func coinIcon(size:CGFloat)->some View {
        if let url=Bundle.main.url(forResource:"QuackCoin",withExtension:"png"),let art=NSImage(contentsOf:url) {
            Image(nsImage:art).resizable().scaledToFit().frame(width:size,height:size)
                .accessibilityHidden(true)
        } else {
            ZStack {
                Circle().fill(Color(red:1,green:0.79,blue:0.33))
                Circle().strokeBorder(Color(red:0.74,green:0.46,blue:0.13),lineWidth:max(1,size/12))
                Image(systemName:"pawprint.fill").font(.system(size:size*0.43,weight:.bold))
                    .foregroundStyle(Color(red:0.52,green:0.31,blue:0.07))
            }.frame(width:size,height:size).accessibilityHidden(true)
        }
    }
    private func owns(_ hat:GooseHat)->Bool {
        hat.price==0 || model.state.ownedHatIDs.contains(hat.rawValue)
    }
    private func shopImage(_ hat:GooseHat,size:CGFloat=100,hatOnly:Bool=false)->some View {
        Group {
            if hatOnly && hat == .none {
                Image(systemName:"nosign").font(.system(size:35,weight:.light)).foregroundStyle(palette.muted)
            } else if let url=Bundle.main.url(forResource:"\(hatOnly ? "GachaHat":"Hat")-\(hat.rawValue)",withExtension:"png"),let art=NSImage(contentsOf:url) {
                Image(nsImage:art).resizable().scaledToFit()
            } else if hatOnly {
                Image(systemName:"theatermasks").font(.system(size:34)).foregroundStyle(palette.muted)
            } else if let art=plumageImage(0) {
                Image(nsImage:art).resizable().scaledToFit()
            } else {
                Text("🪿").font(.system(size:42))
            }
        }.frame(width:size,height:size*0.84).accessibilityHidden(true)
    }
    private var trialNotice:some View {
        Group {
            if let raw=model.state.trialHat,let hat=GooseHat(rawValue:raw) {
                HStack(spacing:10) {
                    Image(systemName:"timer").font(.system(size:17,weight:.semibold)).foregroundStyle(palette.orange)
                    VStack(alignment:.leading,spacing:3) {
                        Text("Примерка: "+hat.title).font(.system(size:12,weight:.semibold))
                        Text("Через \(max(0,model.state.trialSeconds)) сек. вернётся прежний наряд.")
                            .font(.system(size:11)).foregroundStyle(palette.muted).monospacedDigit()
                    }
                    Spacer(minLength:3)
                    Button("Завершить"){model.perform{$0.cancelHatTrial()}}
                        .buttonStyle(.borderless).foregroundStyle(palette.orange).font(.system(size:12,weight:.semibold))
                }.padding(11).frame(maxWidth:.infinity,alignment:.leading)
                .background(palette.orangeWash,in:RoundedRectangle(cornerRadius:10))
            }
        }
    }
    private func rarityBackground(_ hat:GooseHat,active:Bool)->some ShapeStyle {
        if hat == .none {return AnyShapeStyle(palette.pale)}
        return AnyShapeStyle(hat.rarity.tint.opacity(active ? 0.22:0.13))
    }
    private func rarityBorder(_ hat:GooseHat,active:Bool)->Color {
        if hat == .none {return active ? palette.sage:palette.stroke}
        return hat.rarity == .common ? palette.stroke:hat.rarity.tint.opacity(active ? 1:0.73)
    }
    fileprivate var wardrobe:some View {
        GooseSettingsCard("ГАРДЕРОБ",icon:"theatermasks.fill") {
            HStack(spacing:10) {
                let equipped=GooseHat(rawValue:model.state.selectedHat) ?? .none
                shopImage(equipped,size:83)
                VStack(alignment:.leading,spacing:4) {
                    Text("Сейчас выбран наряд").font(.system(size:11)).foregroundStyle(palette.muted)
                    Text(equipped.title).font(.system(size:14,weight:.semibold))
                    Text("В гардеробе: \(GooseHat.allCases.filter{owns($0) && $0 != .none}.count) из \(GooseHat.allCases.count-1)")
                        .font(.system(size:11)).foregroundStyle(palette.sage)
                }
                Spacer(minLength:4)
                Button {
                    model.shopFilter=0
                    withAnimation(.easeInOut(duration:0.15)){model.tab = .shop}
                } label:{
                    Label("В магазин",systemImage:"bag.fill").font(.system(size:12,weight:.semibold))
                        .foregroundStyle(palette.selectionInk).padding(.horizontal,12).padding(.vertical,9)
                        .background(palette.sage,in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(GooseScaleButtonStyle())
            }.padding(.vertical,5)
            trialNotice
            HStack(spacing:8) {
                Spacer(minLength:5)
                Label("Сортировка",systemImage:"arrow.up.arrow.down").font(.system(size:12,weight:.medium)).foregroundStyle(palette.muted)
                Picker("Сортировка гардероба",selection:$model.wardrobeSort) {
                    ForEach(GooseWardrobeSort.allCases){mode in Text(mode.title).tag(mode)}
                }.labelsHidden().pickerStyle(.menu).fixedSize().accessibilityLabel("Сортировка гардероба")
            }.padding(.vertical,6)
            LazyVGrid(columns:[GridItem(.adaptive(minimum:122),spacing:8)],spacing:8) {
                ForEach(model.wardrobeSort.sorted(GooseHat.allCases.filter{owns($0)},dates:model.state.hatAcquisitionDates),id:\.rawValue){hat in
                    let active=model.state.selectedHat==hat.rawValue
                    Button {model.perform{$0.setGooseHat(hat.rawValue)}} label:{
                        VStack(spacing:4) {
                            ZStack(alignment:.bottomTrailing) {
                                shopImage(hat,size:90)
                                if active{Image(systemName:"checkmark.circle.fill").foregroundStyle(palette.sage).font(.system(size:18))
                                    .background(Circle().fill(palette.card))}
                            }
                            Text(hat.title).font(.system(size:11,weight:active ? .semibold:.medium))
                                .lineLimit(2).multilineTextAlignment(.center).frame(minHeight:28)
                            if hat != .none {
                                Text(hat.rarity.title).font(.system(size:9)).foregroundStyle(palette.muted)
                                Text(wardrobeDateLabel(hat)).font(.system(size:10,weight:.medium))
                                    .foregroundStyle(palette.muted).lineLimit(1).minimumScaleFactor(0.82)
                                    .accessibilityLabel("Получена: "+wardrobeDateLabel(hat))
                            } else {
                                Text(" ").font(.system(size:9))
                                Text(" ").font(.system(size:10))
                            }
                        }.foregroundStyle(palette.ink)
                        .frame(maxWidth:.infinity).padding(.vertical,7)
                        .background(rarityBackground(hat,active:active),in:RoundedRectangle(cornerRadius:11))
                        .overlay{RoundedRectangle(cornerRadius:11).strokeBorder(rarityBorder(hat,active:active),lineWidth:active ? 2:1)}
                    }.buttonStyle(GooseScaleButtonStyle()).accessibilityAddTraits(active ? [.isSelected]:[])
                }
            }.padding(.top,7)
        }
    }
    private func wardrobeDateLabel(_ hat:GooseHat)->String {
        if hat == .santa {return "Стартовый подарок"}
        guard let date=model.state.hatAcquisitionDates[hat.rawValue] else{return "Дата неизвестна"}
        return date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier:"ru_RU")))
    }
    private var visibleShopHats:[GooseHat] {
        let hats: [GooseHat]
        switch model.shopFilter {
        case 1:hats=GooseHat.allCases.filter{owns($0)}
        case 2:hats=GooseHat.allCases.filter{!owns($0) && $0.price<=model.state.coinBalance}
        case 3:hats=GooseHat.allCases.filter{$0.isTF2}
        default:hats=GooseHat.allCases
        }
        return model.shopSort.sorted(hats)
    }
    private var shop:some View {
        VStack(alignment:.leading,spacing:13) {
            VStack(alignment:.leading,spacing:13) {
            HStack(spacing:15) {
                coinIcon(size:55)
                VStack(alignment:.leading,spacing:4) {
                    Text("Твой кошелёк").font(.system(size:12,weight:.medium))
                    HStack(alignment:.firstTextBaseline,spacing:6) {
                        Text(model.state.coinBalance.formatted()).font(.system(size:32,weight:.heavy,design:.rounded)).monospacedDigit()
                        Text("QuackCoin").font(.system(size:13,weight:.semibold))
                    }
                    Text("Виртуальные монеты для гусиного гардероба, без реальных денег.")
                        .font(.system(size:11)).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
            }
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Text("\(model.state.coinBalance.formatted()) / \(GooseWallet.balanceLimit.formatted())").monospacedDigit()
                    Spacer()
                    Text(model.state.coinBalance>=GooseWallet.balanceLimit ? "Кошелёк полон" : "До лимита: \(max(0,GooseWallet.balanceLimit-model.state.coinBalance).formatted())")
                        .fontWeight(.semibold)
                }.font(.system(size:11))
                coinCapacityBar(height:8)
            }
            Divider().overlay(palette.coinStroke)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:92),spacing:8),count:3),spacing:8) {
                earningCard("+1 / 5 мин","Пока гусь открыт",icon:"clock")
                earningCard("+\(GooseWallet.cursorReward)","Кража курсора",icon:"cursorarrow")
                earningCard("+\(GooseWallet.contentReward)","Показ контента",icon:"sparkles")
                    .help("Мем, GIF, шутка, совет или заметка")
            }
            Text(model.state.coinBalance>=GooseWallet.balanceLimit ? "Кошелёк полон. Потрать монеты, чтобы снова их получать." : "По твоей команде — треть награды.")
                .font(.system(size:11)).fixedSize(horizontal:false,vertical:true)
            }
            .foregroundStyle(palette.coinInk)
             .padding(18).frame(maxWidth:.infinity,alignment:.leading)
             .background(palette.coinWash,in:RoundedRectangle(cornerRadius:17))

            if model.state.featureEnabled(.gacha) {
            Button {withAnimation(.easeIn(duration:0.20)){model.showGacha=true}} label:{
                HStack(spacing:13){
                    GooseGachaMachineIcon()
                    VStack(alignment:.leading,spacing:4){
                        Text("Кряк-автомат").font(.system(size:17,weight:.heavy,design:.rounded)).foregroundStyle(palette.ink)
                        Text("Испытай удачу и открой случайную шапку.").font(.system(size:12)).foregroundStyle(palette.muted)
                    }
                    Spacer()
                    HStack(spacing:4){coinIcon(size:22);Text(GooseGacha.cost.formatted()).font(.system(size:16,weight:.heavy,design:.rounded)).foregroundStyle(palette.coinInk)}
                    Image(systemName:"chevron.right").foregroundStyle(palette.sage)
                }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
                    .background(palette.card,in:RoundedRectangle(cornerRadius:16))
                    .overlay{RoundedRectangle(cornerRadius:16).strokeBorder(palette.coinStroke,lineWidth:1.5)}
            }.buttonStyle(GooseScaleButtonStyle()).accessibilityLabel("Открыть кряк-автомат")
            }
            trialNotice
            GooseSettingsCard("ШАПКИ",icon:"theatermasks.fill") {
                HStack(alignment:.firstTextBaseline) {
                    Text("Лавка гусиных нарядов").font(.system(size:17,weight:.semibold,design:.rounded))
                    Spacer(minLength:3)
                    Text("\(GooseHat.allCases.filter{owns($0) && $0 != .none}.count) / \(GooseHat.allCases.count-1) в гардеробе")
                        .font(.system(size:11,weight:.medium)).foregroundStyle(palette.sage)
                }
                Text("Любую закрытую шапку можно бесплатно примерить на 30 секунд. Покупка навсегда добавит её в гардероб.")
                    .font(.system(size:12)).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                    .padding(.top,4).padding(.bottom,10)
                GooseChoice(options:[.init(0,"Все",icon:"square.grid.2x2"),.init(1,"Мои",icon:"checkmark.circle"),.init(2,"По карману",icon:"wallet.bifold"),.init(3,"TF2",icon:"gamecontroller")],
                            selection:$model.shopFilter)
                    .padding(.bottom,7)
                HStack(spacing:8) {
                    GooseChoice(options:[.init(0,"На гусе"),.init(1,"Только шапка")],selection:$model.shopPreviewMode)
                        .frame(width:220)
                        .accessibilityLabel("Предпросмотр шапок")
                    Spacer(minLength:8)
                    Label("Сортировка", systemImage:"arrow.up.arrow.down").font(.system(size:12,weight:.medium)).foregroundStyle(palette.muted)
                        .fixedSize()
                    Picker("Сортировка",selection:$model.shopSort) {
                        ForEach(GooseHatSort.allCases){mode in Text(mode.title).tag(mode)}
                    }.labelsHidden().pickerStyle(.menu).fixedSize()
                    .accessibilityLabel("Сортировка шапок")
                }.padding(.bottom,10)
                if visibleShopHats.isEmpty {
                    VStack(spacing:8) {
                        coinIcon(size:32)
                        Text("Пока нет доступных новых нарядов").font(.system(size:14,weight:.semibold))
                        Text("Примеряй любые шапки во вкладке «Все».").font(.system(size:12)).foregroundStyle(palette.muted)
                    }.frame(maxWidth:.infinity).padding(.vertical,26)
                } else {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:139),spacing:9)],spacing:9) {
                        ForEach(visibleShopHats,id:\.rawValue){hat in shopCard(hat)}
                    }
                }
            }
        }
    }
    private func coinCapacityBar(height:CGFloat)->some View {
        let progress=min(1,max(0,Double(model.state.coinBalance)/Double(GooseWallet.balanceLimit)))
        return GeometryReader { geometry in
            ZStack(alignment:.leading) {
                Capsule().fill(palette.coinStroke.opacity(0.55))
                Capsule().fill(palette.coinInk).frame(width:geometry.size.width*CGFloat(progress))
            }.animation(.easeInOut(duration:0.25),value:progress)
        }.frame(height:height)
         .accessibilityLabel("Заполнение кошелька")
         .accessibilityValue("\(model.state.coinBalance) из \(GooseWallet.balanceLimit)")
    }
    private func earningCard(_ amount:String,_ title:String,icon:String)->some View {
        VStack(alignment:.leading,spacing:3) {
            Label(amount,systemImage:icon)
                .font(.system(size:13,weight:.bold,design:.rounded)).lineLimit(1)
            Text(title).font(.system(size:10,weight:.medium)).lineLimit(2)
                .frame(minHeight:25,alignment:.top)
        }.padding(.horizontal,9).padding(.vertical,7)
         .frame(maxWidth:.infinity,alignment:.leading)
         .background(palette.card.opacity(0.45),in:RoundedRectangle(cornerRadius:8))
    }
    private func shopCard(_ hat:GooseHat)->some View {
        let owned=owns(hat)
        let equipped=owned && model.state.selectedHat==hat.rawValue
        let trial=model.state.trialHat==hat.rawValue
        let affordable=hat.price<=model.state.coinBalance
        return VStack(spacing:6) {
            ZStack(alignment:.topTrailing) {
                shopImage(hat,size:102,hatOnly:model.shopPreviewMode==1)
                    .frame(maxWidth:.infinity)
                if equipped || trial || owned {
                    Image(systemName:trial ? "timer":equipped ? "checkmark.circle.fill":"checkmark.seal")
                        .font(.system(size:16,weight:.semibold))
                        .foregroundStyle(trial ? palette.orange:palette.sage)
                        .background(Circle().fill(palette.card))
                        .padding(3)
                } else {
                    Image(systemName:"lock.fill").font(.system(size:10,weight:.semibold))
                        .foregroundStyle(palette.muted)
                        .padding(6).background(palette.card,in:Circle())
                }
            }
            Text(hat.title).font(.system(size:12,weight:.semibold))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                .frame(height:30)
            HStack(spacing:4){
                Circle().fill(hat.rarity.tint).frame(width:8,height:8).overlay{Circle().strokeBorder(palette.stroke,lineWidth:0.7)}
                Text(hat.rarity.title).font(.system(size:10,weight:.medium)).foregroundStyle(palette.muted)
            }
            HStack(spacing:4) {
                if trial {
                    Text("Примерка · \(max(0,model.state.trialSeconds)) с").foregroundStyle(palette.orange).monospacedDigit()
                }else if equipped {
                    Text("Выбрана").foregroundStyle(palette.sage)
                }else if owned {
                    Text(hat.price==0 ? "Бесплатно":"Куплено").foregroundStyle(palette.sage)
                }else {
                    coinIcon(size:17)
                    Text(hat.price.formatted()).foregroundStyle(palette.coinInk).monospacedDigit()
                }
            }.font(.system(size:11,weight:.semibold)).frame(height:19)
            if owned {
                shopAction(equipped ? "Выбрана":hat == .none ? "Снять":"Надеть",icon:equipped ? "checkmark":"checkmark.circle",primary:!equipped) {
                    model.perform{$0.setGooseHat(hat.rawValue)}
                }.disabled(equipped).opacity(equipped ? 0.72:1)
                // Preserve consistent row height while distinguishing inventory.
                Text(hat.price==0 ? "Всегда доступна":"В твоём гардеробе").font(.system(size:10))
                    .foregroundStyle(palette.muted).frame(height:26)
            } else {
                shopAction(affordable ? "Купить":hat.price>GooseWallet.balanceLimit ? "Только в автомате":"Не хватает "+String(max(0,hat.price-model.state.coinBalance)),icon:affordable ? "bag.fill":"lock",primary:true) {
                    model.perform{$0.buyGooseHat(hat.rawValue)}
                }.disabled(!affordable)
                 .opacity(affordable ? 1:0.5)
                 .help(affordable ? "Купить за \(hat.price) QuackCoin":hat.price>GooseWallet.balanceLimit ? "Цена превышает лимит кошелька. Эту шапку можно получить в кряк-автомате.":"Не хватает \(max(0,hat.price-model.state.coinBalance)) QuackCoin")
                shopAction(trial ? "Завершить":"Примерить",icon:trial ? "xmark":"timer",primary:false) {
                    model.perform{app in
                        if trial {app.cancelHatTrial()}else{app.tryGooseHat(hat.rawValue)}
                    }
                }
            }
        }.padding(9).frame(maxWidth:.infinity)
         .background(rarityBackground(hat,active:equipped || trial),in:RoundedRectangle(cornerRadius:12))
         .overlay{RoundedRectangle(cornerRadius:12).strokeBorder(rarityBorder(hat,active:equipped || trial),lineWidth:equipped || trial ? 2:1)}
         .accessibilityElement(children:.contain)
         .accessibilityLabel(hat.title)
    }
    private func shopAction(_ title:String,icon:String,primary:Bool,action:@escaping()->Void)->some View {
        Button(action:action) {
            Label(title,systemImage:icon)
                .font(.system(size:11,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth:.infinity).frame(height:25)
                .foregroundStyle(primary ? palette.selectionInk:palette.sage)
                .background(primary ? palette.sage:palette.card,in:RoundedRectangle(cornerRadius:7))

        }.buttonStyle(GooseScaleButtonStyle())
    }
    @ViewBuilder private func appearanceColorChoices(rubber:Bool)->some View {
        Text(rubber ? "Выбери цвет своей уточки. Жёлтый — классика.":"Выбери новый наряд для гуся. Белый — классика.")
            .font(.system(size: 12)).foregroundStyle(palette.muted)
            .padding(.top, 4).padding(.bottom, illustrated ? 7:12)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: illustrated && !rubber ? 102:98), spacing: 8)], spacing: 8) {
            ForEach(plumageOptions.indices, id: \.self) { index in
                let item = plumageOptions[index]
                let custom=rubber && index==Goose3DView.rubberColors.count
                let active = (rubber ? model.state.rubberColorIndex:model.state.gooseColorIndex) == index
                Button {
                    model.perform { if rubber {$0.setRubberColor(index)} else {$0.setGooseColor(index)} }
                } label: {
                    VStack(spacing: 7) {
                        ZStack(alignment: .bottomTrailing) {
                            if let modelImage=rubber ? Bundle.main.url(forResource:"RubberColor-\(index)",withExtension:"png").flatMap({NSImage(contentsOf:$0)}):plumageImage(index){
                                Image(nsImage:modelImage).resizable().scaledToFit().frame(width:84,height:64)
                            }else if custom{
                                let rainbow=LinearGradient(colors:[.red,.orange,.yellow,.green,.cyan,.blue,.purple],startPoint:.leading,endPoint:.trailing)
                                if let art=bodyStyleImage(.rubber) {
                                    rainbow.mask{Image(nsImage:art).resizable().scaledToFit()}.frame(width:84,height:64)
                                } else {
                                    Image(systemName:"paintpalette.fill").font(.system(size:36)).foregroundStyle(rainbow).frame(width:84,height:64)
                                }
                            }else{
                                Circle().fill(item.color).frame(width:42,height:42)
                                    .overlay{Circle().strokeBorder(palette.stroke,lineWidth:1.5)}
                                    .frame(width:84,height:64)
                            }
                            if active {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(palette.sage)
                                    .background(Circle().fill(palette.card))
                            }
                        }
                        Text(item.name).font(.system(size: 11, weight: active ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.74)
                            .foregroundStyle(palette.ink)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(active ? palette.lightSage : palette.pale, in: RoundedRectangle(cornerRadius: 11))
                    .overlay { RoundedRectangle(cornerRadius: 11)
                        .strokeBorder(active ? palette.sage:(illustrated ? palette.stroke.opacity(0.75):Color.clear),lineWidth:active ? 1.5:(illustrated ? 0.8:0)) }
                }
                .buttonStyle(GooseScaleButtonStyle())
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(active ? [.isSelected] : [])
            }
        }
        .padding(.bottom, 6)
        if rubber && model.state.rubberColorIndex==Goose3DView.rubberColors.count {
            rubberColorPicker("Цвет уточки",hex:model.state.rubberCustomColor){value in model.perform{$0.setRubberCustomColor(value)}}
        }
    }

    private var appearance: some View {
        let rubber=model.state.bodyStyle==GooseBodyStyle.rubber.rawValue
        return VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ВИД И ОКРАС", icon: "paintpalette.fill") {
                HStack(spacing:8) {
                    speciesCard(rubber:false)
                    speciesCard(rubber:true)
                }.padding(.vertical,7)
                if !rubber {
                    Divider().padding(.vertical,5)
                    Text("Цвет перьев").font(.system(size: 14, weight: .semibold))
                    appearanceColorChoices(rubber:false)
                }
            }
            if rubber {
                GooseSettingsCard("ЦВЕТ УТОЧКИ",icon:"paintpalette.fill") {
                    appearanceColorChoices(rubber:true)
                }
            }
            if rubber {
                rubberPatternCard
                GooseSettingsCard("РАЗМЕР УТОЧКИ",icon:"arrow.up.left.and.arrow.down.right") {
                    rubberSizeSlider
                }
            }
            if !rubber {
                GooseSettingsCard("РАЗМЕР И ТЕЛОСЛОЖЕНИЕ", icon: "arrow.up.left.and.arrow.down.right") {
                    Text("От маленького утёнка до солидного крякенделя")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Меняются рост, голова, шея и объём тела, а не только масштаб.")
                        .font(.system(size: 12)).foregroundStyle(palette.muted).padding(.bottom,8)
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:illustrated ? 88:110),spacing:8)],spacing:8) {
                        ForEach(GooseBodyStyle.livingPresets,id:\.rawValue) { style in
                            bodyStyleCard(style)
                        }
                    }
                    if model.state.bodyStyle==GooseBodyStyle.custom.rawValue {
                        Divider().padding(.vertical,8)
                        customBodySliders
                    }
                }
                GooseSettingsCard("ГРЯЗНЫЕ СЛЕДЫ", icon: "pawprint.fill") {
                    toggle("Грязные следы", "Время от времени оставлять отпечатки лапок.", model.toggle(\.mud) { $0.toggleMud() })
                }
            }
            if model.state.featureEnabled(.hats) {wardrobe}
        }
    }

    private func speciesCard(rubber:Bool)->some View {
        let selected=(model.state.bodyStyle==GooseBodyStyle.rubber.rawValue)==rubber
        let style:GooseBodyStyle=rubber ? .rubber : (GooseBodyStyle(rawValue:model.state.lastLivingBodyStyle) ?? .adult)
        return Button {
            if !selected {model.perform{$0.setBodyStyle(style.rawValue)}}
        } label: {
            HStack(spacing:10) {
                if let art=bodyStyleImage(style) {
                    Image(nsImage:art).resizable().scaledToFit().frame(width:76,height:65)
                } else {
                    Text(rubber ? "🐤":"🪿").font(.system(size:37)).frame(width:76,height:65)
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(rubber ? "Уточка для ванны":"Пернатый сосед").font(.system(size:14,weight:.semibold)).foregroundStyle(palette.ink)
                    Text(rubber ? "Плавает по экрану":"Ходит, бегает и шалит").font(.system(size:11)).foregroundStyle(palette.muted)
                }
                Spacer(minLength:0)
                if selected {Image(systemName:"checkmark.circle.fill").font(.system(size:17)).foregroundStyle(palette.sage)}
            }
            .padding(9).frame(maxWidth:.infinity,alignment:.leading)
            .background(selected ? palette.lightSage:palette.pale,in:RoundedRectangle(cornerRadius:11))
            .overlay{RoundedRectangle(cornerRadius:11).strokeBorder(selected ? palette.sage:(illustrated ? palette.stroke.opacity(0.75):Color.clear),lineWidth:selected ? 1.5:(illustrated ? 0.8:0))}
        }.buttonStyle(GooseScaleButtonStyle()).accessibilityAddTraits(selected ? [.isSelected]:[])
    }

    private var rubberSizeSlider:some View {
        let selection=GooseRubberSize.clamp(model.state.rubberSize)
        let names=GooseRubberSize.names
        return VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("Размер").font(.system(size:14,weight:.semibold))
                Spacer()
                Text(names[selection]).font(.system(size:13,weight:.heavy,design:.rounded)).foregroundStyle(palette.sage)
            }
            Slider(value:Binding(get:{Double(GooseRubberSize.clamp(model.state.rubberSize))},set:{value in
                model.perform{$0.setRubberSize(Int(value.rounded()))}
            }),in:0...9,step:1)
                .tint(palette.sage).accessibilityLabel("Размер уточки").accessibilityValue(names[selection])
            HStack {
                Text(names[0]);Spacer();Text("Уровень \(selection+1) / 10").monospacedDigit();Spacer();Text(names[9])
            }.font(.system(size:10,weight:.medium)).foregroundStyle(palette.muted)
            Text("Размер запоминается отдельно от пернатого гуся.").font(.system(size:12)).foregroundStyle(palette.muted)
        }.padding(.vertical,5)
    }

    private var customBodySliders:some View {
        VStack(alignment:.leading,spacing:4) {
            Text("Свой кряк").font(.system(size:14,weight:.semibold))
            Text("Создай своего соседа — от крошечного утёнка до огромного мудреца с бородой.")
                .font(.system(size:12)).foregroundStyle(palette.muted)
            customBodySlider("Размер",keyPath:\.size,names:["Крошечный","Миниатюрный","Малыш","Невысокий","Средний","Крупный","Большой","Огромный","Исполин","Гигант"])
            GooseSeparator()
            customBodySlider("Возраст",keyPath:\.age,names:["Утёнок","Птенчик","Подрастающий","Юный","Взрослый","Зрелый","Опытный","Старший","Старейшина","Мудрец"])
            GooseSeparator()
            customBodySlider("Упитанность",keyPath:\.plumpness,names:["Совсем тощий","Тощий","Худощавый","Стройный","Обычный","Упитанный","Кругленький","Пухлый","Очень пухлый","Жирный"])
            GooseSeparator()
            customBodySlider("Длина шеи",keyPath:\.neck,names:["Совсем короткая","Короткая","Маленькая","Невысокая","Средняя","Чуть длиннее","Длинная","Очень длинная","Изящная","Лебединая"])
        }
        .padding(.bottom,4)
    }

    private func customBodySlider(_ title:String,keyPath:WritableKeyPath<GooseCustomBody,Int>,names:[String])->some View {
        let selection=min(9,max(0,model.state.customBody[keyPath:keyPath]))
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(title).font(.system(size:13,weight:.semibold))
                Spacer()
                Text(names[selection]).font(.system(size:13,weight:.heavy,design:.rounded)).foregroundStyle(palette.sage)
            }
            Slider(value:Binding(get:{Double(min(9,max(0,model.state.customBody[keyPath:keyPath])))},set:{value in
                var updated=model.state.customBody
                updated[keyPath:keyPath]=Int(value.rounded())
                model.perform{$0.setCustomBody(updated)}
            }),in:0...9,step:1)
                .tint(palette.sage).accessibilityLabel(title).accessibilityValue(names[selection])
            HStack {
                Text(names[0]);Spacer();Text("Уровень \(selection+1) / 10").monospacedDigit();Spacer();Text(names[9])
            }.font(.system(size:10,weight:.medium)).foregroundStyle(palette.muted)
        }.padding(.vertical,8)
    }

    private func renderSlider(_ title:String,value:String,range:ClosedRange<Double>,step:Double,current:Int,set:@escaping(Int)->Void)->some View {
        VStack(alignment:.leading,spacing:5) {
            HStack {Text(title).font(.system(size:13,weight:.medium));Spacer();Text(value).font(.system(size:12,weight:.semibold,design:.monospaced)).foregroundStyle(palette.sage)}
            Slider(value:Binding(get:{Double(current)},set:{set(Int($0.rounded()))}),in:range,step:step)
                .tint(palette.sage).accessibilityLabel(title)
        }
    }

    private var general:some View {
        VStack(alignment:.leading,spacing:13) {
            GooseSettingsCard("ТЕМА НАСТРОЕК",icon:"circle.lefthalf.filled") {
                GooseChoice(options:[.init(0,"Устройство",icon:"display"),.init(1,"Светлая",icon:"sun.max"),.init(2,"Тёмная",icon:"moon")],
                    selection:Binding(get:{model.state.settingsTheme},set:{value in model.perform{$0.setSettingsTheme(value)};GooseSettingsController.shared.applyTheme(value)})).padding(.vertical,8)
                Text("«Устройство» автоматически следует оформлению macOS.").font(.system(size:11)).foregroundStyle(palette.muted)
                GooseSeparator().padding(.vertical,8)
                Text("Стиль интерфейса").font(.system(size:13,weight:.semibold))
                GooseChoice(options:[.init(1,"Иллюстрированный",icon:"leaf.fill"),.init(0,"Классический",icon:"macwindow")],
                    selection:Binding(get:{model.state.settingsIllustrated ? 1:0},set:{value in model.perform{$0.setSettingsIllustrated(value==1)};GooseSettingsController.shared.applyTheme(model.state.settingsTheme)})).padding(.vertical,6)
                Text("Меняется только оформление. Все настройки, беседы и коллекции остаются на месте.")
                    .font(.system(size:11)).foregroundStyle(palette.muted)
            }
            GooseSettingsCard("ЗНАКОМСТВО",icon:"hand.wave.fill") {
                HStack {
                    Text("Имя утки").font(.system(size:13,weight:.semibold))
                    Spacer()
                    TextField("Кряк",text:Binding(get:{model.state.gooseNameInput},set:{value in model.perform{$0.setGooseName(value)}}))
                        .textFieldStyle(.roundedBorder).frame(maxWidth:220)
                }
                Divider().padding(.vertical,6)
                HStack(alignment:.center) {
                    VStack(alignment:.leading,spacing:4){
                        Text("Мастер первой настройки").font(.system(size:14,weight:.semibold))
                        Text("Снова познакомься с маленьким соседом и выбери, как ему жить рядом.").font(.system(size:12)).foregroundStyle(palette.muted)
                    }
                    Spacer()
                    Button("Запустить мастер") {model.perform{GooseOnboardingController.shared.open(for:$0)}}
                        .buttonStyle(.borderedProminent)
                }.padding(.vertical,4)
            }
            GooseSettingsCard("ВОЗМОЖНОСТИ",icon:"switch.2") {
                Text("Выключенные возможности скрываются из меню. Настройки и коллекции остаются.").font(.system(size:12)).foregroundStyle(palette.muted).padding(.bottom,8)
                ForEach(GooseFeature.allCases){feature in
                    toggle(feature.title,feature.detail,Binding(get:{model.state.featureEnabled(feature)},set:{value in model.perform{$0.setFeature(feature,enabled:value)}}))
                    if feature != .gacha {GooseSeparator()}
                }
            }
            GooseSettingsCard("КАЧЕСТВО РЕНДЕРА", icon:"sparkles") {
                renderSlider("Обводка",value:"\(model.state.gooseOutline) px",range:0...12,step:1,current:model.state.gooseOutline){value in model.perform{$0.setGooseOutline(value)}}
                rubberColorPicker("Цвет обводки",hex:model.state.gooseOutlineColor){value in model.perform{$0.setGooseOutlineColor(value)}}
                Divider().padding(.vertical,5)
                renderSlider("Сглаживание",value:["Выкл.","2× MSAA","4× MSAA"][model.state.gooseAntialias],range:0...2,step:1,current:model.state.gooseAntialias){value in model.perform{$0.setGooseAntialias(value)}}
                Divider().padding(.vertical,5)
                renderSlider("Разрешение модели",value:"\(model.state.gooseRenderResolution)%",range:50...150,step:5,current:model.state.gooseRenderResolution){value in model.perform{$0.setGooseRenderResolution(value)}}
                Divider().padding(.vertical,5)
                renderSlider("Качество тени",value:["Без тени","Круговая","Реалистичная","Средняя","Высокая"][model.state.gooseShadowQuality],range:0...4,step:1,current:model.state.gooseShadowQuality){value in model.perform{$0.setShadowQuality(value)}}
                VStack(alignment:.leading,spacing:5){
                    HStack{Text("Сила тени").font(.system(size:13,weight:.medium));Spacer();Text("\(Int(model.state.gooseShadowStrength*100))%").font(.system(size:12,weight:.semibold,design:.monospaced)).foregroundStyle(palette.sage)}
                    Slider(value:Binding(get:{model.state.gooseShadowStrength},set:{value in model.perform{$0.setShadowStrength(value)}}),in:0...1,step:0.05).tint(palette.sage).disabled(model.state.gooseShadowQuality==0)
                }
            }

        }
    }
    private var fun: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ЧАСТОТА АКТИВНОСТИ", icon: "timer") {
                GooseChoice(options: [
                    .init(0, "По характеру гуся", icon: "pawprint.fill"),
                    .init(1, "Вручную", icon: "slider.horizontal.3")
                ], selection: model.pick(\.frequencyMode) { $0.setFrequencyMode($1) })
                    .padding(.top, 5).padding(.bottom, 7)
                Text(model.state.frequencyMode == 0
                     ? "Интервалы определяет активность гуся. Ручные значения сохранены."
                     : "Настраивай частоту каждого развлечения независимо.")
                    .font(.system(size: 11)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
                if model.state.frequencyMode == 0 {
                    ForEach(0..<4) { index in
                        GooseLevelSlider(title: ["Приоритет шуток", "Приоритет мемов", "Приоритет GIF", "Приоритет советов"][index],
                                         ticks: ["Низший", "Низкий", "Обычный", "Высокий", "Высший"],
                                         detail: ["Намного реже других развлечений.", "Чуть реже обычного.", "Согласно характеру гуся.", "Чуть чаще обычного.", "Намного чаще обычного."],
                                         selection: Binding(get: {
                                             model.state.contentPriorities.indices.contains(index) ? model.state.contentPriorities[index] : 2
                                         }, set: { value in
                                             model.perform { $0.setContentPriority(family: index + 1, value: value) }
                                         }))
                        if index < 3 { GooseSeparator() }
                    }
                    GooseSeparator().padding(.bottom, 8)
                }
                HStack(spacing: 5) {
                    frequencySummary("Шутки", effective: model.state.effectiveTextFrequency, enabled: model.state.randomRemarks)
                    frequencySummary("Мемы", effective: model.state.effectiveMemeFrequency, enabled: model.state.automaticMemes && model.state.internet)
                    frequencySummary("GIF", effective: model.state.effectiveGIFFrequency, enabled: model.state.automaticGIF && model.state.internet)
                    frequencySummary("Советы", effective: model.state.effectiveAdviceFrequency, enabled: model.state.automaticAdvice)
                }
            }
            GooseChoice(options: [
                .init(0, "Шутки", icon: "quote.bubble.fill"), .init(1, "Мемы", icon: "photo"),
                .init(2, "GIF", icon: "play.rectangle"), .init(3, "Советы", icon: "lightbulb.fill")
            ], selection: Binding(get: { model.funSection }, set: { model.funSection = $0 }))
            switch model.funSection {
            case 1: memeSettings
            case 2: gifSettings
            case 3: adviceSettings
            default: jokeSettings
            }
        }
    }

    private func frequencySummary(_ title: String, effective: Int, enabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted)
                .lineLimit(1)
            Text(enabled ? Self.frequencyRanges[Self.frequencyIndex(effective)] : "Выкл.")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(enabled ? palette.sage : palette.muted)
                .lineLimit(1).minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .background(palette.pale, in: RoundedRectangle(cornerRadius: 8))
    }

    private var jokeSettings: some View {
        GooseSettingsCard("ШУТКИ", icon: "quote.bubble.fill") {
            toggle("Автоматические шутки", "Гусь иногда высказывает неожиданную мысль.", model.toggle(\.randomRemarks) { $0.toggleRandomRemarks() })
            GooseSeparator()
            frequency("Частота шуток и записок", model.pick(\.textFrequency) { $0.setTextFrequency($1) },
                      effective: model.state.effectiveTextFrequency, enabled: model.state.randomRemarks)
            GooseSeparator()
            modeSelector(model.pick(\.jokeMode) { $0.setJokeContentMode($1) })
                .opacity(model.state.randomRemarks ? 1 : 0.48)
                .disabled(!model.state.randomRemarks)
        }
    }

    private var memeSettings: some View {
        GooseSettingsCard("МЕМЫ", icon: "photo.on.rectangle.angled") {
            toggle("Интернет-мемы и GIF", "Загружать общедоступные картинки и GIF.", model.toggle(\.internet) { $0.toggleInternetMemes() })
            GooseSeparator()
            toggle("Автоматически приносить мемы", "Гусь сам ходит за картинками без твоего запроса.", model.toggle(\.automaticMemes) { $0.toggleAutoMemes() })
                .disabled(!model.state.internet)
            GooseSeparator()
            frequency("Частота мемов", model.pick(\.memeFrequency) { $0.setMemeFrequency($1) },
                      effective: model.state.effectiveMemeFrequency, enabled: model.state.automaticMemes && model.state.internet)
            GooseSeparator()
            modeSelector(model.pick(\.memeMode) { $0.setMemeContentMode($1) })
                .opacity(model.state.automaticMemes && model.state.internet ? 1 : 0.48)
                .disabled(!model.state.automaticMemes || !model.state.internet)
        }
    }

    private var gifSettings: some View {
        GooseSettingsCard("GIF", icon: "play.rectangle.fill") {
            toggle("Интернет-мемы и GIF", "Общий доступ к общедоступным картинкам и GIF.", model.toggle(\.internet) { $0.toggleInternetMemes() })
            GooseSeparator()
            toggle("Автоматически приносить GIF", "Гусь сам ходит за анимациями без твоего запроса.", model.toggle(\.automaticGIF) { $0.toggleAutoGIF() })
                .disabled(!model.state.internet)
            GooseSeparator()
            frequency("Частота GIF", model.pick(\.gifFrequency) { $0.setGIFFrequency($1) },
                      effective: model.state.effectiveGIFFrequency, enabled: model.state.automaticGIF && model.state.internet)
            GooseSeparator()
            modeSelector(model.pick(\.gifMode) { $0.setGIFContentMode($1) })
                .opacity(model.state.automaticGIF && model.state.internet ? 1 : 0.48)
                .disabled(!model.state.automaticGIF || !model.state.internet)
            GooseSeparator()
            GooseSettingRow("Трендовые GIF · случайный из подборки до 100", "Публичная подборка GIPHY без ключа. Недавно показанные пропускаются; при сбое берётся доступная часть.") {
                Image(systemName: "shuffle").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.sage)
            }
        }
    }

    private var adviceSettings: some View {
        GooseSettingsCard("СОВЕТЫ", icon: "lightbulb.fill") {
            toggle("Автоматические советы", "Иногда гусь подсказывает, как облегчить работу.", model.toggle(\.automaticAdvice) { $0.toggleAutoAdvice() })
            GooseSeparator()
            frequency("Частота советов", model.pick(\.adviceFrequency) { $0.setAdviceFrequency($1) },
                      effective: model.state.effectiveAdviceFrequency, enabled: model.state.automaticAdvice)
            GooseSeparator()
            modeSelector(model.pick(\.adviceMode) { $0.setAdviceContentMode($1) }, allowsRandom: true)
                .opacity(model.state.automaticAdvice ? 1 : 0.48)
                .disabled(!model.state.automaticAdvice)
        }
    }

    private func modeSelector(_ selection: Binding<Int>, allowsRandom: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Источник").font(.system(size: 13, weight: .semibold))
            if model.state.observing {
                GooseChoice(options: (allowsRandom ? [GooseChoice.Option(0, "Случайно", icon: "shuffle")] : [])
                            + [.init(1, "По контексту", icon: "sparkles"),
                               .init(2, "Случайно + контекст", icon: "shuffle")],
                            selection: Binding(get: {
                                let value = selection.wrappedValue
                                return value == 1 || (allowsRandom && value == 0) ? value : 2
                            }, set: { selection.wrappedValue = $0 }))
                Text("Контекст используется после твоего разрешения. В смешанном режиме доля контекста зависит от внимательности.")
                    .font(.system(size: 11)).foregroundStyle(palette.muted)
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "shuffle")
                    Text("Случайно")
                    Spacer()
                    Image(systemName: "lock.fill").opacity(0.65)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.sage)
                .padding(.vertical, 8).padding(.horizontal, 11)
                .background(palette.pale, in: RoundedRectangle(cornerRadius: 9))
                Text("Контекст отключён. Включи наблюдение, чтобы появились другие варианты.")
                    .font(.system(size: 11)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sounds: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ХАРАКТЕР", icon: "face.smiling.inverse") {
                GooseLevelSlider(title: "Активность", ticks: Self.activityNames,
                                 detail: Self.activityDetails,
                                 selection: model.pick(\.activityLevel) { $0.setActivityLevel($1) })
                GooseSeparator()
                GooseLevelSlider(title: "Внимательность", ticks: Self.attentionNames,
                                 detail: Self.attentionDetails,
                                 selection: model.pick(\.attentionLevel) { $0.setAttentionLevel($1) })
                GooseSeparator()
                GooseLevelSlider(title: "Язвительность", ticks: Self.sarcasmNames,
                                 detail: Self.sarcasmDetails,
                                 selection: model.pick(\.sarcasmLevel) { $0.setSarcasmLevel($1) })
                Text("Активность определяет интервалы и то, насколько гусь обижается, когда закрывают его подарки. Внимательность влияет на долю контекстных действий.")
                    .font(.system(size: 11)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2).padding(.bottom, 6)
            }

        }
    }

    private var audio: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseSettingsCard("ЗВУКИ И ГОЛОС", icon: "speaker.wave.2.fill") {
                toggle("Гусиные звуки", "Издавать короткие «га-га!» во время прогулок.", model.toggle(\.honk) { $0.toggleHonk() })
                GooseSeparator()
                toggle("Голосовые реплики", "Озвучивать шутки системным голосом macOS.", model.toggle(\.voice) { $0.toggleSound() })
            }
            GooseSettingsCard("ГРОМКОСТЬ", icon: "speaker.wave.3.fill") {
                volumeSlider("Общая громкость", detail: "Общий уровень для всех звуков и голоса.", value: model.state.soundVolume) { $0.setSoundVolume($1) }
                GooseSeparator()
                volumeSlider("Крякание", detail: "Уровень гусиных звуков относительно общей громкости.", value: model.state.honkVolume) { $0.setHonkVolume($1) }
                GooseSeparator()
                volumeSlider("Зачитывание текста", detail: "Уровень озвученных реплик относительно общей громкости.", value: model.state.speechVolume) { $0.setSpeechVolume($1) }
            }
        }
    }

    private func volumeSlider(_ title: String, detail: String, value: Double, action: @escaping (GooseApp, Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(Int((value * 100).rounded()))%").font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.sage)
            }
            Text(detail).font(.system(size: 11)).foregroundStyle(palette.muted)
            Slider(value: Binding(get: { value }, set: { desired in model.perform { action($0, desired) } }), in: 0...1, step: 0.01)
                .tint(palette.sage).accessibilityLabel(title)
                .accessibilityValue("\(Int((value * 100).rounded())) процентов")
            HStack {
                Label("0%", systemImage: "speaker.slash")
                Spacer()
                Label("100%", systemImage: "speaker.wave.3")
            }.font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted)
        }.padding(.vertical, 10)
    }

    private var intelligence: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseProviderSettingsView(localAvailable: model.state.aiAvailable,
                                      localStatus: model.state.intelligence,
                                      russianAI: model.state.russianAI)
            roleCard
            if model.state.featureEnabled(.observation) {
            GooseSettingsCard("ОБЛАСТЬ НАБЛЮДЕНИЯ", icon: "lock.shield.fill") {
                HStack(alignment: .top, spacing: 9) {
                    Circle().fill(model.state.observationStatus.color)
                        .frame(width: 9, height: 9)
                        .padding(.top, 3)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.state.observationPermissionPending
                             ? (model.state.screenPermission ? "Разрешение выдано" : "Ожидаю разрешение macOS")
                             : model.state.observationStatus.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.ink)
                        Text(model.state.observationPermissionPending
                             ? "После подтверждения macOS гусь включит наблюдение автоматически. Если потребуется перезапуск, вернёт тебя сюда. Можно отменить ожидание."
                             : model.state.observationStatus.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(9)
                .background(palette.pale, in: RoundedRectangle(cornerRadius: 9))
                .padding(.top, 5).padding(.bottom, 3)
                Text("Что видит гусь").font(.system(size: 14, weight: .semibold)).padding(.top, 8)
                GooseChoice(options: [.init(0, "Активное окно", icon: "macwindow"), .init(1, "Весь экран", icon: "display")], selection: model.pick(\.scope) { $0.setObservationScope($1) })
                    .padding(.top, 8)
                Text(model.state.scope == 0 ? "Только активное окно. OCR выполняется локально." : "Весь текущий экран, кроме приватных и системных окон. OCR выполняется локально.")
                    .font(.system(size: 12)).foregroundStyle(palette.muted).padding(.top, 5)
                Text("Для смены области необходимо отдельное подтверждение.").font(.system(size: 11)).foregroundStyle(palette.muted).padding(.top, 4).padding(.bottom, 12)
                GooseSeparator()
                GooseContextProviderSettingsView(localAvailable: model.state.aiAvailable) {
                    model.perform { $0.cancelContextProviderAction() }
                }
                GooseSeparator()
                if model.state.observationPermissionPending {
                    GooseSettingRow("Наблюдение", "Выключено до получения разрешения. Ожидание не захватывает экран.") {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel("Ожидаю разрешение")
                    }
                    Button {
                        model.perform { $0.toggleObserve() }
                    } label: {
                        Label("Отменить включение", systemImage: "xmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.orange)
                            .padding(.bottom, 10)
                    }
                    .buttonStyle(GooseScaleButtonStyle())
                } else {
                    toggle("Наблюдение", "Обычный запуск — вручную. После встроенного обновления прежний режим восстановится, если macOS сохранила доступ.", model.toggle(\.observing) { $0.toggleObserve() })
                }
                GooseSeparator()
                GooseSettingRow("Запись экрана", model.state.screenPermission ? "Разрешение macOS выдано." : "Подтверди доступ в системных настройках. При обновлении ad-hoc сборок macOS может запросить его повторно.") {
                    HStack(spacing: 7) {
                        Circle().fill(model.state.screenPermission ? palette.sage : GooseObservationStatus.noPermission.color).frame(width: 7, height: 7)
                        Text(model.state.screenPermission ? "Разрешено" : "Нет доступа").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(model.state.screenPermission ? palette.sage : GooseObservationStatus.noPermission.color)
                }
                Button {
                    model.perform { $0.openScreenSettings() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "gearshape.fill")
                        Text("Открыть настройки macOS")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.sage)
                    .padding(.vertical, 8)
                }
                .buttonStyle(GooseScaleButtonStyle())
                if !model.state.status.isEmpty {
                    GooseSeparator().padding(.top, 6)
                    Text(model.state.status)
                        .font(.system(size: 11)).foregroundStyle(palette.muted)
                        .padding(.top, 9).fixedSize(horizontal: false, vertical: true)
                }
            }
            .id("observation-settings")
            }
            GooseSettingsCard("ПРИВАТНОСТЬ", icon: "hand.raised.fill") {
                Text("Снимки экрана и исходный OCR-текст обрабатываются только на Mac и не сохраняются. По умолчанию контекстные шутки, советы, мемы и GIF готовятся локально. При отдельном согласии на этот сеанс выбранный контекстный провайдер получает только обобщённые категории и разрешённые теги — не изображение, текст, название окна или приложения, роль и переписку. Если выбран удалённый провайдер ручных бесед, введённый текст, роль и необходимые предыдущие реплики могут отправляться ему после твоего подтверждения. Сохранённые беседы можно удалить. История наблюдений за этот сеанс содержит только общие темы и поисковые запросы, без снимков, названий окон и исходного текста.")
                    .font(.system(size: 12)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 5)
                Button {
                    model.perform { $0.privacy() }
                } label: {
                    Label("Подробнее о разрешениях", systemImage: "info.circle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.sage)
                        .padding(.vertical, 7)
                }
                .buttonStyle(GooseScaleButtonStyle())
            }
        }
    }

    private var roleCard: some View {
        GooseSettingsCard("РОЛЬ ИНТЕЛЛЕКТА", icon: "person.text.rectangle.fill") {
            Text("Кто я?")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .padding(.top, 4)
            Text("Опиши, кто такой гусь: его роль, способности и то, как он помогает. Это влияет на диалоги и локальные шутки и советы; роль не передаётся провайдеру контекста.")
                .font(.system(size: 12)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5).padding(.bottom, 10)
            ZStack(alignment: .topLeading) {
                TextEditor(text: model.roleBinding)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.ink)
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .frame(height: 92)
                    .accessibilityLabel("Кто я? Роль и способности гуся")
                if model.roleDraft.isEmpty {
                    Text("Я специалист по хаосу, я помогу с... ")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.muted.opacity(0.75))
                        .padding(.horizontal, 12).padding(.vertical, 14)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(palette.pale, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.stroke, lineWidth: 1))
            HStack(spacing: 10) {
                Text("\(model.roleDraft.count) / 1500")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.muted)
                Spacer()
                if model.roleDirty {
                    Button("Отменить") { model.discardRoleEdits() }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.muted).buttonStyle(GooseScaleButtonStyle())
                }
                Button {
                    model.saveRole()
                } label: {
                    Label("Сохранить", systemImage: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.selectionInk)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(palette.sage, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(GooseScaleButtonStyle())
                .disabled(!model.roleDirty)
                .opacity(model.roleDirty ? 1 : 0.44)
            }
            .padding(.top, 9)
            Text("Хранится локально. Не указывай пароли и ключи.")
                .font(.system(size: 10))
                .foregroundStyle(palette.muted)
                .padding(.top, 8).padding(.bottom, 3)
        }
    }

    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        GooseSettingRow(title, detail) {
            Toggle(title, isOn: value)
                .toggleStyle(.switch)
                .labelsHidden()
                .accessibilityLabel(title)
                .tint(palette.sage)
        }
    }

    private static let sarcasmNames = ["Добкряк", "Мягкряк", "Хитрокряк", "Язвокряк", "Злюкряк", "Злокряк"]
    private static let sarcasmDetails = ["Добряк — тепло и поддерживающе", "Мягкий — безобидные подколы", "Хитрец — игривый и остроумный", "Остряк — язвительные замечания", "Злюка — дерзко и колко", "Злодей — гусиная бездна сарказма"]
    private static let activityNames = ["Ленивый", "Дремлющий", "Спокойный", "Подвижный", "Шустрый", "Непоседа"]
    private static let activityDetails = ["Почти не отвлекает", "Предпочитает отдых", "Размеренные прогулки", "Чаще занимается своими делами", "Бодрый и общительный", "Постоянно ищет приключения"]
    private static let attentionNames = ["Растяпа", "Рассеянный", "Любопытный", "Внимательный", "Наблюдатель", "Надзор"]
    private static let attentionDetails = ["Почти всегда выбирает случайные действия", "Редко вспоминает контекст", "Иногда интересуется происходящим", "Чаще замечает контекст", "Много внимания к происходящему", "Предпочитает контекст при разрешённом наблюдении"]
    private static let frequencyNames = ["Хаос", "Часто", "Умеренно", "Редко", "Тихо", "Штиль"]
    private static let frequencyRanges = ["10–30 сек.", "30–90 сек.", "45–240 сек.", "120–480 сек.", "300–900 сек.", "600–1800 сек."]
    private static func frequencyIndex(_ value: Int) -> Int { min(max(value, 0), 5) }

    private func frequency(_ title: String, _ selection: Binding<Int>, effective: Int, enabled: Bool) -> some View {
        let manualMode = model.state.frequencyMode == 1
        let displayed = Binding(get: { manualMode ? selection.wrappedValue : effective },
                                set: { if manualMode { selection.wrappedValue = $0 } })
        return VStack(alignment: .leading, spacing: 0) {
            GooseLevelSlider(title: title, ticks: Self.frequencyNames,
                             detail: Self.frequencyRanges, selection: displayed)
                .disabled(!manualMode || !enabled)
            if !manualMode {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                    Text("По характеру · ручная частота: " + Self.frequencyRanges[Self.frequencyIndex(selection.wrappedValue)])
                }
                .font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted)
                .padding(.bottom, 10)
            }
        }
        .opacity(enabled ? 1 : 0.48)
    }

    private var statisticsScreen:some View {
        let stats=model.state.statistics
        let owned=GooseHat.allCases.filter{owns($0) && $0 != .none}
        return VStack(alignment:.leading,spacing:13) {
            GooseSettingsCard("ВРЕМЯ ВМЕСТЕ",icon:"clock.fill") {
                HStack(alignment:.center,spacing:14) {
                    Image(systemName:"heart.circle.fill").font(.system(size:43)).foregroundStyle(palette.sage)
                    VStack(alignment:.leading,spacing:4) {
                        Text(statDuration(stats.runtime)).font(.system(size:29,weight:.heavy,design:.rounded))
                            .foregroundStyle(palette.ink)
                        Text("Гусь запущен, включая время, когда он спрятан.")
                            .font(.system(size:12)).foregroundStyle(palette.muted)
                    }
                    Spacer(minLength:0)
                }.padding(.vertical,10)
                statGrid {
                    statTile("На экране",statDuration(stats.visible),icon:"display")
                    statTile("Бодрствовал",statDuration(stats.awake),icon:"sun.max.fill")
                    statTile("Спал",statDuration(stats.sleepTime),icon:"moon.stars.fill")
                    statTile("Снов",statCount(stats.naps),icon:"bed.double.fill")
                }
            }
            GooseSettingsCard("ГАРДЕРОБ",icon:"theatermasks.fill") {
                HStack(spacing:13) {
                    VStack(alignment:.leading,spacing:5) {
                        Text("Получено шапок").font(.system(size:12)).foregroundStyle(palette.muted)
                        Text("\(owned.count) / \(GooseHat.allCases.count-1)")
                            .font(.system(size:26,weight:.heavy,design:.rounded))
                        ProgressView(value:Double(owned.count),total:Double(max(1,GooseHat.allCases.count-1)))
                            .tint(palette.sage).frame(maxWidth:220)
                    }
                    Spacer(minLength:8)
                    if let id=stats.favoriteHatID,let hat=GooseHat(rawValue:id),owned.contains(hat) {
                        shopImage(hat,size:89)
                        VStack(alignment:.leading,spacing:4) {
                            Text("Любимая шапка").font(.system(size:11)).foregroundStyle(palette.muted)
                            Text(hat.title).font(.system(size:15,weight:.semibold))
                            Text(statDuration(stats.hatWear[id] ?? 0)).font(.system(size:12,weight:.medium)).foregroundStyle(palette.sage)
                        }
                    } else {
                        Image(systemName:"heart.text.clipboard").font(.system(size:23)).foregroundStyle(palette.sage)
                        VStack(alignment:.leading,spacing:3) {
                            Text("Любимая шапка").font(.system(size:11)).foregroundStyle(palette.muted)
                            Text("Ещё не выбрана").font(.system(size:14,weight:.semibold))
                        }
                    }
                }.padding(.vertical,10)
                Text("Любимая — та, которую гусь носил дольше всего. Примерки не учитываются.")
                    .font(.system(size:11)).foregroundStyle(palette.muted)
            }
            GooseSettingsCard("ПОХОЖДЕНИЯ И ПРОКАЗЫ",icon:"sparkles") {
                statGrid {
                    statTile("Курсоров украдено",statCount(stats.cursorThefts),icon:"cursorarrow.motionlines")
                    statTile("Кряканий",statCount(stats.honks),icon:"waveform")
                    statTile("Шуток",statCount(stats.jokes),icon:"quote.bubble.fill")
                    statTile("Мемов",statCount(stats.memes),icon:"photo")
                    statTile("GIF",statCount(stats.gifs),icon:"play.rectangle.fill")
                    statTile("Советов",statCount(stats.advice),icon:"lightbulb.fill")
                    statTile("Доставок в окнах",statCount(stats.deliveries),icon:"tray.full.fill")
                    statTile("Танцев с музыкой",statCount(stats.boomboxes),icon:"music.note")
                }
                Text("Считаются показанные результаты, а не поставленные в очередь действия.")
                    .font(.system(size:11)).foregroundStyle(palette.muted).padding(.top,8)
            }
            GooseSettingsCard("ГУСИНЫЙ МАРАФОН",icon:"pawprint.fill") {
                statGrid {
                    statTile("Шагов",statCount(stats.steps),icon:"pawprint.fill")
                    statTile("Грязных следов",statCount(stats.muddySteps),icon:"shoeprints.fill")
                    statTile("Пешком",statPixels(stats.walkingDistance),icon:"figure.walk")
                    statTile("Проплыто уточкой",statPixels(stats.swimmingDistance),icon:"water.waves")
                }
                Text("Расстояния на экране измеряются в логических пикселях macOS. Ручное перемещение и прыжки между мониторами не засчитываются.")
                    .font(.system(size:11)).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true).padding(.top,8)
            }
            HStack(alignment:.top,spacing:8) {
                Image(systemName:"lock.shield.fill").foregroundStyle(palette.sage)
                Text("Статистика хранится только на этом Mac. Счётчики начинают работу с первого запуска новой версии; полученные шапки берутся из твоего гардероба. Содержимое экрана и бесед не сохраняется в статистике.")
                    .font(.system(size:11)).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            }.padding(.horizontal,8)
        }
    }
    /// Four equal columns keep the groups balanced; at the minimum
    /// settings window size switch to a readable two-column layout.
    private func statGrid<Content:View>(@ViewBuilder content:()->Content)->some View {
        ViewThatFits(in:.horizontal) {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:145),spacing:8),count:4),spacing:8) {
                content()
            }.frame(minWidth:604)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:2),spacing:8) {
                content()
            }
        }
    }
    private func statTile(_ title:String,_ value:String,icon:String)->some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:6) {
                Image(systemName:icon).font(.system(size:12,weight:.semibold)).foregroundStyle(palette.sage)
                Text(title).font(.system(size:11,weight:.medium)).foregroundStyle(palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            Text(value).font(.system(size:21,weight:.heavy,design:.rounded)).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(0.72).monospacedDigit()
        }
        .padding(11).frame(maxWidth:.infinity,alignment:.leading)
        .background(palette.pale,in:RoundedRectangle(cornerRadius:11))
        .accessibilityElement(children:.combine)
    }
    private func statCount(_ value:Int)->String {value.formatted(.number.locale(Locale(identifier:"ru_RU")))}
    private func statPixels(_ value:Double)->String {statCount(Int(max(0,value).rounded()))+" px"}
    private func statDuration(_ seconds:Double)->String {
        let total=Int(max(0,seconds))
        if total>=86400 {return "\(total/86400) д \(total/3600%24) ч \(total/60%60) мин"}
        if total>=3600 {return "\(total/3600) ч \(total/60%60) мин"}
        if total>=60 {return "\(total/60) мин \(total%60) сек"}
        return "\(total) сек"
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 13) {
            GooseChoice(options: [.init(0, "Очередь", icon: "list.number"), .init(1, "История", icon: "clock.arrow.circlepath")],
                        selection: Binding(get: { model.logSection }, set: { model.logSection = $0 }))
            if model.logSection == 0 {
                GooseSettingsCard("ДЕЙСТВИЯ В ОЧЕРЕДИ", icon: "list.bullet.rectangle") {
                    HStack {
                        Text("Ожидают: \(model.state.queueCount)").font(.system(size: 16, weight: .semibold, design: .rounded))
                        Spacer()
                        Button {
                            model.perform { $0.clearActionQueue() }
                        } label: {
                            Label("Очистить", systemImage: "xmark.circle")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.sage)
                        }
                        .buttonStyle(GooseScaleButtonStyle()).disabled(model.state.queued.isEmpty)
                    }
                    .padding(.vertical, 8)
                    if model.state.queued.isEmpty {
                        emptyLog("hamper", "Очередь пуста", "Гусь ждёт, пока появится следующее действие.")
                    } else {
                        ForEach(Array(model.state.queued.enumerated()), id: \.element.id) { index, entry in
                            GooseSeparator()
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(index + 1)").font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.sage)
                                    .frame(width: 27, height: 27)
                                    .background(palette.pale, in: Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title).font(.system(size: 13, weight: .semibold))
                                    if !entry.detail.isEmpty {
                                        Text(entry.detail).font(.system(size: 11)).foregroundStyle(palette.muted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 0)
                                Text(entry.isManual ? "Твой запрос" : "Авто")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(entry.isManual ? palette.orange : palette.sage)
                                    .padding(.horizontal, 6).padding(.vertical, 4)
                                    .background(entry.isManual ? palette.orangeWash : palette.pale, in: Capsule())
                            }
                            .padding(.vertical, 11)
                        }
                    }
                }
            } else {
                GooseSettingsCard("ЛОКАЛЬНАЯ ИСТОРИЯ", icon: "clock.arrow.circlepath") {
                    HStack {
                        Text("Записей: \(model.state.history.count)").font(.system(size: 16, weight: .semibold, design: .rounded))
                        Spacer()
                        Button {
                            model.clearHistory()
                        } label: {
                            Label("Очистить историю", systemImage: "trash")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.orange)
                        }
                        .buttonStyle(GooseScaleButtonStyle()).disabled(model.state.history.isEmpty)
                    }
                    .padding(.vertical, 8)
                    Text("На время сеанса. Без снимков, названий окон и исходного текста. Только общие темы, запросы и результаты.")
                        .font(.system(size: 11)).foregroundStyle(palette.muted)
                        .padding(.bottom, 8)
                    if model.state.history.isEmpty {
                        emptyLog("book.closed", "История пуста", "Здесь появятся выполненные действия и их контекст.")
                    } else {
                        ForEach(model.state.history) { entry in
                            GooseSeparator()
                            historyRow(entry)
                        }
                    }
                }
            }
        }
    }

    private func emptyLog(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 24, weight: .medium)).foregroundStyle(palette.sage)
            Text(title).font(.system(size: 14, weight: .semibold, design: .rounded))
            Text(detail).font(.system(size: 12)).foregroundStyle(palette.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 26).frame(maxWidth: .infinity)
    }

    private func historyRow(_ entry: GooseHistoryPreview) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                if entry.action.requiresObservation && !entry.context.isEmpty {logField("Контекст",entry.context)}
                if entry.action.requiresInternet && !entry.searchTerms.isEmpty {logField("Поиск",entry.searchTerms.joined(separator:"\n"))}
                if !entry.result.isEmpty { logField("Результат", entry.result) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 9).padding(.bottom, 3)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.title).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 10)
                    Text(entry.date, format: .dateTime.day().month().hour().minute().locale(Locale(identifier: "ru_RU")))
                        .font(.system(size: 10)).foregroundStyle(palette.muted)
                }
                if !entry.result.isEmpty {
                    Text(entry.result).font(.system(size: 11))
                        .foregroundStyle(palette.muted).lineLimit(2)
                }
                if !entry.context.isEmpty || !entry.searchTerms.isEmpty {
                    let info = [entry.context.isEmpty ? nil : "Контекст: " + entry.context,
                                entry.searchTerms.isEmpty ? nil : "Поиск: " + entry.searchTerms.joined(separator: ", ")]
                        .compactMap { $0 }.joined(separator: " · ")
                    Text(info).font(.system(size: 10)).foregroundStyle(palette.sage)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
    }

    private func logField(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name.uppercased()).font(.system(size: 10, weight: .semibold))
                .tracking(0.3).foregroundStyle(palette.sage)
            Text(value).font(.system(size: 12)).foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.pale, in: RoundedRectangle(cornerRadius: 9))
    }

}

// Context generation is independent of the provider for typed chats. Only the
// locally reduced allowlist payload can leave the Mac after explicit consent.
@MainActor private final class GooseContextProviderSettingsUI: ObservableObject {
    static let shared = GooseContextProviderSettingsUI()
    @Published var choosing = false
    @Published var error: String?
}

@MainActor private struct GooseContextProviderSettingsView: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    let localAvailable: Bool
    let cancelRunningAction: () -> Void
    @ObservedObject private var context = GooseContextProviderStore.shared
    @ObservedObject private var providers = GooseProviderStore.shared
    @ObservedObject private var chat = GooseProviderSettingsModel.shared
    @ObservedObject private var ui = GooseContextProviderSettingsUI.shared

    private func available(_ profile: GooseProviderProfile) -> Bool {
        switch profile.kind {
        case .apple: return true
        case .chatgpt: return chat.authConnected && !profile.modelID.isEmpty
        case .compatible: return !profile.baseURL.isEmpty && !profile.modelID.isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Провайдер контекста").font(.system(size: 14, weight: .semibold))
                Spacer()
                if ui.choosing { ProgressView().controlSize(.small) }
                if context.selectedID != GooseProviderProfile.apple.id {
                    Label("Только этот сеанс", systemImage: "clock")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.orange)
                }
            }
            Text("Для шуток, советов, поиска мемов и GIF по контексту. Ручные беседы настраиваются отдельно.")
                .font(.system(size: 12)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Menu {
                ForEach(providers.profiles) { profile in
                    Button {
                        choose(profile)
                    } label: {
                        if profile.id == context.selectedID {
                            Label(profile.name, systemImage: "checkmark")
                        } else {
                            Text(profile.name + (available(profile) ? "" : " · настрой вверху"))
                        }
                    }
                    .disabled(!available(profile))
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: context.selectedProfile.kind == .apple ? "desktopcomputer" : "network")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.selectedProfile.name).font(.system(size: 13, weight: .semibold))
                        if !context.selectedProfile.modelID.isEmpty {
                            Text(context.selectedProfile.modelID).font(.system(size: 10, design: .monospaced))
                        } else {
                            Text("Локальная обработка по умолчанию").font(.system(size: 11))
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(palette.ink)
                .padding(10)
                .background(palette.pale, in: RoundedRectangle(cornerRadius: 9))

            }
            .menuStyle(.borderlessButton)
            .disabled(ui.choosing || chat.busyLabel != nil)
            .accessibilityLabel("Провайдер контекста")
            .accessibilityValue(context.selectedProfile.name)
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: context.selectedProfile.kind == .apple ? "lock.shield.fill" : "clock.badge.checkmark")
                    .foregroundStyle(context.selectedProfile.kind == .apple && !localAvailable ? palette.orange : palette.sage)
                Text(context.selectedProfile.kind == .apple && !localAvailable
                     ? "Apple Intelligence недоступна. Контекстные действия могут быть ограничены; доступен локальный запасной вариант, если поддерживается."
                     : context.status)
                    .font(.system(size: 11)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            Text("Внешнему провайдеру передаются только обобщённые категории и теги из разрешённого списка. Снимки, OCR-текст, названия окон и приложений, роль гуся и переписка не передаются. Возможен расход лимита подписки или API. Выбор действует до отключения наблюдения, перезапуска или изменения настроек провайдера.")
                .font(.system(size: 11)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if context.selectedID != GooseProviderProfile.apple.id {
                Button {
                    cancelRunningAction()
                    context.resetToLocal()
                    ui.error = nil
                } label: {
                    Label("Вернуть локальную обработку", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.sage)
                }
                .buttonStyle(GooseScaleButtonStyle())
                .disabled(ui.choosing)
            }
            if let error = ui.error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
        .onAppear { chat.refreshAuth() }
    }

    private func choose(_ profile: GooseProviderProfile) {
        guard !ui.choosing, available(profile), context.selectedID != profile.id else { return }
        if profile.kind == .apple {
            cancelRunningAction()
            context.resetToLocal()
            ui.error = nil
            return
        }
        let destination = profile.kind == .chatgpt
            ? "ChatGPT"
            : (URLComponents(string: profile.baseURL)?.host ?? profile.name)
        let alert = NSAlert()
        alert.messageText = "Разрешить контекст через " + profile.name + "?"
        alert.informativeText = "Провайдер " + destination + " получит только обобщённые категории и теги из разрешённого списка для контекстных действий. Снимки экрана, исходный OCR-текст, названия окон и приложений, роль гуся и переписка не передаются. Запросы могут расходовать лимит подписки или API. Разрешение действует только в этом сеансе, пока наблюдение включено и настройки провайдера не изменились. Смена провайдера ручных бесед отдельна."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Разрешить на сеанс")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        cancelRunningAction()
        ui.choosing = true; ui.error = nil
        Task { @MainActor in
            defer { ui.choosing = false }
            do {
                try await context.select(profile)
            } catch {
                // Provider failures may contain untrusted endpoint responses.
                // Never echo those here, or display credential fields.
                ui.error = "Не удалось выбрать контекстный провайдер. Проверь вход, модель и настройки подключения."
            }
        }
    }
}

// Provider configuration is kept separate from screen observation. Keys
// only exist as an ephemeral secure-field draft; saved credentials are never
// read back into the settings UI.
@MainActor private final class GooseProviderSettingsModel: ObservableObject {
    static let shared = GooseProviderSettingsModel()
    let store = GooseProviderStore.shared
    @Published var editing: GooseProviderProfile?
    @Published var nameDraft = ""
    @Published var urlDraft = "" { didSet { if oldValue != urlDraft { editorModels = [] } } }
    @Published var modelDraft = ""
    @Published var keyDraft = "" { didSet { if oldValue != keyDraft { editorModels = [] } } }
    @Published var clearKey = false { didSet { if oldValue != clearKey { editorModels = [] } } }
    @Published private(set) var editorModels: [GooseProviderModel] = []
    @Published private(set) var authConnected = false
    @Published private(set) var authEmail: String?
    @Published private(set) var authDetail = "Статус входа ещё не проверен."
    @Published private(set) var chatAccounts: [GooseChatGPT.AccountSummary] = []
    @Published private(set) var busyLabel: String?
    @Published private(set) var notice: String?
    @Published private(set) var error: String?
    @Published private(set) var testedProfileID: UUID?
    private var statusLoading = false
    private var lastDiscovery: [UUID:Date] = [:]

    func refreshAuth() {
        guard !statusLoading else { return }
        statusLoading = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.readAuth()
            self.statusLoading = false
        }
    }

    private func readAuth() async {
        let status = await GooseChatGPT.shared.status()
        authConnected = status.connected
        authEmail = status.email
        authDetail = status.detail
        chatAccounts = await GooseChatGPT.shared.accounts()
    }

    private func safeError(_ failure: Error) -> String {
        var message = failure.localizedDescription
        if !keyDraft.isEmpty { message = message.replacingOccurrences(of: keyDraft, with: "••••••") }
        message = message.replacingOccurrences(of: #"(?i)bearer\s+[^\s,;]+"#, with: "Bearer ••••••", options: .regularExpression)
        return String(message.prefix(600))
    }

    private func result(_ message: String) {
        error = nil; notice = message
    }

    private func failed(_ failure: Error) {
        notice = nil; error = safeError(failure)
    }

    private func run(_ label: String, operation: @escaping @MainActor () async throws -> Void) {
        guard busyLabel == nil else { return }
        busyLabel = label; error = nil; notice = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.busyLabel = nil }
            do { try await operation() }
            catch { self.failed(error) }
        }
    }

    func select(_ profile: GooseProviderProfile) {
        guard busyLabel == nil, profile.id != store.selectedID else { return }
        if profile.isRemote || profile.kind == .chatgpt {
            guard confirmRemote(profile, changingEndpoint: false) else { return }
        }
        store.select(profile.id)
        guard store.selectedID == profile.id else {
            error = store.lastError ?? "Не удалось сохранить выбор провайдера."
            return
        }
        notice = nil; error = nil
        if profile.kind == .chatgpt { refreshAuth() }
        else { autoDiscover(profile, userInitiated:true) }
    }

    private func confirmRemote(_ profile: GooseProviderProfile, changingEndpoint: Bool) -> Bool {
        let popup = NSAlert()
        popup.messageText = changingEndpoint ? "Изменить адрес активного провайдера?" : "Использовать " + profile.name + "?"
        let destination = profile.kind == .chatgpt
            ? "ChatGPT"
            : (URLComponents(string: profile.baseURL)?.host ?? profile.name)
        popup.informativeText = "В ручной беседе введённый текст, роль гуся и необходимые предыдущие реплики будут отправляться выбранному провайдеру (" + destination + "). Этот выбор не меняет отдельный провайдер контекста: снимки и OCR всегда обрабатываются локально. При выборе этого сервера будет также запрошен список моделей без отправки истории или экрана."
        popup.alertStyle = .warning
        popup.addButton(withTitle: "Разрешить")
        popup.addButton(withTitle: "Отмена")
        NSApp.activate(ignoringOtherApps: true)
        return popup.runModal() == .alertFirstButtonReturn
    }

    func beginEditor(_ profile: GooseProviderProfile) {
        guard busyLabel == nil, profile.kind == .compatible else { return }
        wipeEditor()
        editing = profile
        nameDraft = profile.name
        urlDraft = profile.baseURL
        modelDraft = profile.modelID
        editorModels = profile.models
        notice = nil; error = nil
    }

    func wipeEditor() {
        keyDraft = ""; clearKey = false
        nameDraft = ""; urlDraft = ""; modelDraft = ""
        editorModels = []
        editing = nil
    }

    var editingExisting: Bool {
        guard let id = editing?.id else { return false }
        return store.profiles.contains { $0.id == id }
    }

    var editingHasKey: Bool {
        guard let id = editing?.id else { return false }
        return store.hasKey(for: id)
    }

    func saveEditor() {
        guard let draft = editing, busyLabel == nil else { return }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = urlDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = modelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpointChanged = address != draft.baseURL
        let updated = GooseProviderProfile(id: draft.id, kind: .compatible, name: name,
                                           baseURL: address, modelID: id,
                                           models: editorModels)
        if draft.id == store.selectedID && endpointChanged && updated.isRemote {
            guard confirmRemote(updated, changingEndpoint: true) else { return }
        }
        let key: String? = clearKey ? "" : (keyDraft.isEmpty ? nil : keyDraft)
        do {
            if GooseContextProviderStore.shared.selectedID == draft.id &&
                (endpointChanged || key != nil || updated.modelID != draft.modelID) {
                GooseContextProviderStore.shared.resetToLocal()
            }
            try store.upsert(updated, apiKey: key)
            if endpointChanged || key != nil { GooseChatModel.resetRemoteConsent() }
            if testedProfileID == draft.id { testedProfileID = nil }
            lastDiscovery.removeValue(forKey:draft.id)
            wipeEditor()
            result("Провайдер сохранён.")
            if let saved=store.profiles.first(where:{$0.id==draft.id}) {autoDiscover(saved,force:true,userInitiated:true)}
        } catch { failed(error) }
    }

    func remove(_ profile: GooseProviderProfile) {
        guard profile.kind == .compatible, busyLabel == nil else { return }
        let popup = NSAlert()
        popup.messageText = "Удалить провайдера?"
        popup.informativeText = "Настройки «" + profile.name + "» и его сохранённый API-ключ будут удалены с Mac. Другие провайдеры и беседы не изменятся."
        popup.alertStyle = .warning
        popup.addButton(withTitle: "Удалить")
        popup.addButton(withTitle: "Отмена")
        guard popup.runModal() == .alertFirstButtonReturn else { return }
        do {
            if GooseContextProviderStore.shared.selectedID == profile.id {
                GooseContextProviderStore.shared.resetToLocal()
            }
            try store.remove(profile.id)
            lastDiscovery.removeValue(forKey:profile.id)
            GooseChatModel.resetRemoteConsent()
            if editing?.id == profile.id { wipeEditor() }
            if testedProfileID == profile.id { testedProfileID = nil }
            result("Провайдер удалён.")
        } catch { failed(error) }
    }

    // Automatically discover on explicit save/selection for a validated
    // endpoint. Passive settings appearance remains local-loopback only.
    func autoDiscover(_ profile: GooseProviderProfile,force:Bool=false,userInitiated:Bool=false) {
        guard busyLabel == nil, profile.kind == .compatible,
              store.profiles.first(where:{$0.id==profile.id}) == profile,
              let endpoint=try? GooseCompatibleEndpoint(profile.baseURL),
              userInitiated || endpoint.isLoopback else{return}
        if !force,let last=lastDiscovery[profile.id],Date().timeIntervalSince(last)<30 {return}
        discover(profile)
    }

    func discover(_ profile: GooseProviderProfile) {
        guard profile.kind == .compatible,busyLabel == nil else{return}
        lastDiscovery[profile.id]=Date()
        run("Получаем список моделей…"){[weak self] in
            guard let self else{return}
            let models=try await self.store.refreshModels(for:profile.id)
            guard !models.isEmpty else{throw GooseProviderError.noModels}
            let chosen=self.store.profiles.first(where:{$0.id==profile.id})?.modelID ?? ""
            if !models.contains(where:{$0.id==chosen}) {
                self.testedProfileID=nil
                self.result("Найдено моделей: "+String(models.count)+". Выбранная модель отсутствует; выбери доступную из списка.")
            } else {
                self.result("Найдено моделей: "+String(models.count)+". Список обновлён.")
            }
        }
    }

    func test(_ profile: GooseProviderProfile) {
        guard profile.kind == .compatible, busyLabel == nil else { return }
        testedProfileID = nil
        run("Тестируем соединение и модель…") { [weak self] in
            guard let self else { return }
            let test=try await self.store.testConnection(for:profile.id)
            self.testedProfileID=profile.id
            self.lastDiscovery[profile.id]=Date()
            self.result(test.exactReply
                ? "Подключение и модель работают. Ответ: OK. Моделей: "+String(test.modelCount)+"."
                : "Подключение работает, модель вернула текст. Моделей: "+String(test.modelCount)+".")
        }
    }

    private func editorConfiguration() throws -> (GooseProviderProfile,String) {
        guard let draft=editing else{throw GooseProviderError.noProfile}
        let endpoint=try GooseCompatibleEndpoint(urlDraft)
        let saved=store.profiles.first(where:{$0.id==draft.id})
        let sameEndpoint=saved?.baseURL==endpoint.normalized
        let key=try GooseCompatibleClient.validateKey(clearKey ? "" : (keyDraft.isEmpty ? (sameEndpoint ? store.apiKey(for:draft.id):""):keyDraft))
        let profile=GooseProviderProfile(id:draft.id,kind:.compatible,name:nameDraft,baseURL:endpoint.normalized,
                                         modelID:modelDraft.trimmingCharacters(in:.whitespacesAndNewlines),models:editorModels)
        return (profile,key)
    }

    func discoverEditor(test:Bool=false) {
        guard editing != nil,busyLabel == nil else{return}
        do {
            let (profile,key)=try editorConfiguration()
            run(test ? "Тестируем настройки…" : "Получаем список моделей…"){[weak self] in
                guard let self else{return}
                let catalog=try await GooseCompatibleClient.models(profile:profile,apiKey:key)
                guard self.editing?.id==profile.id else{return}
                self.editorModels=catalog
                guard !catalog.isEmpty else{throw GooseProviderError.noModels}
                if self.modelDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    self.modelDraft=catalog[0].id
                }
                if test {
                    var chosen=profile
                    chosen.modelID=self.modelDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                    guard catalog.contains(where:{$0.id==chosen.modelID}) else{throw GooseProviderError.modelNotListed}
                    let exact=try await GooseCompatibleClient.testReply(profile:chosen,apiKey:key)
                    guard self.editing?.id==profile.id else{return}
                    self.result(exact ? "Настройки рабочие. Модель ответила OK." : "Настройки рабочие. Модель вернула текст.")
                }else{
                    self.result("Найдено моделей: "+String(catalog.count)+". Выбери нужную из списка.")
                }
            }
        }catch{failed(error)}
    }

    func setModel(_ modelID: String, profile: GooseProviderProfile) {
        guard busyLabel == nil, modelID != profile.modelID else { return }
        do {
            if GooseContextProviderStore.shared.selectedID == profile.id {
                GooseContextProviderStore.shared.resetToLocal()
            }
            try store.setModel(modelID, for: profile.id)
            if testedProfileID == profile.id {testedProfileID=nil}
            GooseChatModel.resetRemoteConsent()
            result("Модель выбрана.")
        } catch { failed(error) }
    }

    private var chatGPTProfile: GooseProviderProfile { store.profiles.first(where: { $0.kind == .chatgpt }) ?? .chatGPT }

    private func clearChatGPTModels() throws {
        let id = chatGPTProfile.id
        try store.setAvailableModels([], for: id)
        try store.setModel("", for: id)
    }

    private func fetchChatGPTModels() async throws -> Int {
        let id = chatGPTProfile.id
        let values = try await GooseChatGPT.shared.models()
        try store.setAvailableModels(values, for: id)
        return values.count
    }

    func signIn(newAccount: Bool = false) {
        guard busyLabel == nil else { return }
        if GooseContextProviderStore.shared.selectedID == GooseProviderProfile.chatGPT.id {
            GooseContextProviderStore.shared.resetToLocal()
        }
        let previous = chatAccounts.first(where: { $0.active })?.id
        run(newAccount ? "Добавляем аккаунт ChatGPT…" : "Вход в ChatGPT…") { [weak self] in
            guard let self else { return }
            do {
                if newAccount { try await GooseChatGPT.shared.signInNewAccount() }
                else { try await GooseChatGPT.shared.signIn() }
            } catch {
                await self.readAuth()
                if self.chatAccounts.first(where: { $0.active })?.id != previous || !self.authConnected {
                    GooseChatModel.resetRemoteConsent()
                    try? self.clearChatGPTModels()
                }
                throw error
            }
            GooseChatModel.resetRemoteConsent()
            await self.readAuth()
            if newAccount || self.chatAccounts.first(where: { $0.active })?.id != previous || !self.authConnected {
                try self.clearChatGPTModels()
            }
            if self.authConnected {
                let count = try await self.fetchChatGPTModels()
                self.result("Аккаунт ChatGPT подключён. Доступных моделей: " + String(count) + ".")
            } else {
                self.result(self.authDetail)
            }
        }
    }

    func switchAccount(_ id: String) {
        guard busyLabel == nil else { return }
        if GooseContextProviderStore.shared.selectedID == GooseProviderProfile.chatGPT.id {
            GooseContextProviderStore.shared.resetToLocal()
        }
        run("Переключаем аккаунт…") { [weak self] in
            guard let self else { return }
            try await GooseChatGPT.shared.switchAccount(id: id)
            GooseChatModel.resetRemoteConsent()
            await self.readAuth()
            // Never carry a stale model list into a different subscription.
            try self.clearChatGPTModels()
            if self.authConnected {
                let count = try await self.fetchChatGPTModels()
                self.result("Аккаунт выбран. Доступных моделей: " + String(count) + ".")
            } else {
                self.result(self.authDetail)
            }
        }
    }

    func signOut() {
        guard busyLabel == nil, authConnected || chatAccounts.contains(where: { $0.active }) else { return }
        let popup = NSAlert()
        popup.messageText = "Отключить аккаунт ChatGPT?"
        popup.informativeText = "Гусь перестанет использовать этот аккаунт. Ты сможешь войти снова вручную."
        popup.addButton(withTitle: "Отключить")
        popup.addButton(withTitle: "Отмена")
        guard popup.runModal() == .alertFirstButtonReturn else { return }
        if GooseContextProviderStore.shared.selectedID == GooseProviderProfile.chatGPT.id {
            GooseContextProviderStore.shared.resetToLocal()
        }
        run("Отключаем аккаунт…") { [weak self] in
            guard let self else { return }
            do { try await GooseChatGPT.shared.signOut() }
            catch {
                // Revocation may fail while local tokens were cleared.
                await self.readAuth()
                if !self.authConnected {
                    GooseChatModel.resetRemoteConsent()
                    try? self.clearChatGPTModels()
                }
                throw error
            }
            GooseChatModel.resetRemoteConsent()
            await self.readAuth()
            try self.clearChatGPTModels()
            self.result(self.authConnected ? "Аккаунт изменён." : "Аккаунт отключён.")
        }
    }

    func loadChatGPTModels(_ profile: GooseProviderProfile) {
        guard authConnected, profile.kind == .chatgpt else { return }
        run("Загружаем доступные модели ChatGPT…") { [weak self] in
            guard let self else { return }
            let count = try await self.fetchChatGPTModels()
            self.result(count == 0 ? "ChatGPT не вернул доступных моделей." : "Найдено моделей: " + String(count) + ".")
        }
    }

    func testChatGPTResponse(_ profile: GooseProviderProfile) {
        guard authConnected, !profile.modelID.isEmpty,
              let accountID = chatAccounts.first(where: { $0.active && $0.connected })?.id else { return }
        run("Проверяем ответ ChatGPT…") { [weak self] in
            guard let self else { return }
            let reply = try await GooseChatGPT.shared.respond(
                model: profile.modelID,
                instructions: "Return a short test response.",
                messages: [GooseProviderMessage(role: "user", content: "Reply with exactly: OK.")],
                expectedAccountID: accountID
            )
            if reply.trimmingCharacters(in: .whitespacesAndNewlines) == "OK" {
                self.result("Тест ответа: OK. Модель доступна.")
            } else {
                self.result("Модель вернула ответ, но не следовала тестовой инструкции дословно.")
            }
        }
    }

    func openUsage() {
        if let url = URL(string: "https://chatgpt.com/settings/usage") {
            NSWorkspace.shared.open(url)
        }
    }
}

@MainActor private struct GooseProviderSettingsView: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    @ObservedObject private var store = GooseProviderStore.shared
    @ObservedObject private var ui = GooseProviderSettingsModel.shared
    let localAvailable: Bool
    let localStatus: String
    let russianAI: Bool

    private var profile: GooseProviderProfile { store.selectedProfile }
    private var busy: Bool { ui.busyLabel != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            providerList
            if ui.editing != nil { providerEditor }
            switch profile.kind {
            case .apple: localCard
            case .chatgpt: chatGPTCard
            case .compatible: compatibleCard
            }
            if let busyLabel = ui.busyLabel {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text(busyLabel).font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                }
                .padding(12).background(palette.pale, in: RoundedRectangle(cornerRadius: 12))
            }
            if let error = ui.error ?? store.lastError {
                feedback(error, icon: "exclamationmark.circle.fill", isError: true)
            } else if let notice = ui.notice {
                feedback(notice, icon: "checkmark.circle.fill", isError: false)
            }
        }
        .onAppear { ui.refreshAuth(); ui.autoDiscover(profile) }
        .onDisappear { ui.wipeEditor() }
    }

    private var providerList: some View {
        GooseSettingsCard("ПРОВАЙДЕР РУЧНЫХ БЕСЕД", icon: "sparkles") {
            Text("Выбери, кто отвечает в ручном диалоге. Для контекстных действий есть отдельный выбор в области наблюдения.")
                .font(.system(size: 12)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
            ForEach(store.profiles) { entry in
                providerRow(entry)
            }
            GooseSeparator().padding(.vertical, 7)
            Text("Добавить провайдера")
                .font(.system(size: 12, weight: .semibold))
                .padding(.bottom, 7)
            HStack(spacing: 6) {
                presetButton("Ollama", icon: "plus.circle.fill") { ui.beginEditor(.ollama()) }
                presetButton("LM Studio", icon: "plus.circle.fill") { ui.beginEditor(.lmStudio()) }
                presetButton("Свой API", icon: "plus.circle.fill") {
                    ui.beginEditor(GooseProviderProfile(kind: .compatible, name: "Мой провайдер", baseURL: "http://127.0.0.1:8000/v1"))
                }
            }
            .padding(.bottom, 3)
        }
    }

    private func providerRow(_ entry: GooseProviderProfile) -> some View {
        let selected = entry.id == store.selectedID
        return HStack(spacing: 7) {
            Button { ui.select(entry) } label: {
                HStack(spacing: 10) {
                    Image(systemName: providerIcon(entry))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.sage)
                        .frame(width: 31, height: 31)
                        .background(palette.pale, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(providerSubtitle(entry)).font(.system(size: 11)).foregroundStyle(palette.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 3)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(selected ? palette.sage : palette.muted.opacity(0.7))
                }
                .padding(.horizontal, 7).padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(GooseScaleButtonStyle())
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityHint("Выбрать провайдера ручных бесед")
            .disabled(busy)
            if entry.kind == .compatible {
                Button { ui.beginEditor(entry) } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.sage)
                        .frame(width: 30, height: 30)
                        .background(palette.pale, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(GooseScaleButtonStyle()).disabled(busy)
                .accessibilityLabel("Изменить " + entry.name)
                .padding(.trailing, 6)
            }
        }
        .background(selected ? palette.lightSage.opacity(0.55) : Color.clear, in: RoundedRectangle(cornerRadius: 11))
    }

    private func providerIcon(_ entry: GooseProviderProfile) -> String {
        switch entry.kind {
        case .apple: return "desktopcomputer"
        case .chatgpt: return "bubble.left.and.bubble.right.fill"
        case .compatible: return entry.isRemote ? "network" : "server.rack"
        }
    }

    private func providerSubtitle(_ entry: GooseProviderProfile) -> String {
        switch entry.kind {
        case .apple: return "Модель на устройстве"
        case .chatgpt: return ui.authConnected ? (ui.authEmail ?? "Аккаунт подключён") : "Подписка ChatGPT · вход отдельно"
        case .compatible:
            let address = URLComponents(string: entry.baseURL)?.host ?? "Настроенный API"
            return (entry.isRemote ? "Удалённый · " : "Локальный · ") + address + (entry.models.isEmpty ? "" : " · "+String(entry.models.count)+" моделей")
        }
    }

    private func presetButton(_ title: String, icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(palette.sage)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(palette.pale, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(GooseScaleButtonStyle()).disabled(busy)
    }

    private var localCard: some View {
        GooseSettingsCard("APPLE INTELLIGENCE", icon: "desktopcomputer") {
            GooseSettingRow("Локальная модель",
                            localAvailable
                                ? (russianAI ? "Русский язык поддерживается." : "Для русского возможен локальный перевод.")
                                : localStatus) {
                statusPill(localAvailable ? "Доступно" : "Недоступно", good: localAvailable)
            }
            Text("Ручные беседы остаются на твоём Mac. Это исходный провайдер; контекст настраивается отдельно.")
                .font(.system(size: 11)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
        }
    }

    private var chatGPTCard: some View {
        GooseSettingsCard("CHATGPT · ПОДПИСКА", icon: "bubble.left.and.bubble.right.fill") {
            GooseSettingRow(ui.authEmail ?? "Аккаунт ChatGPT", ui.authDetail) {
                statusPill(ui.authConnected ? "Подключён" : "Не подключён", good: ui.authConnected)
            }
            HStack(spacing: 7) {
                actionButton(ui.authConnected ? "Войти заново" : "Войти в ChatGPT",
                             icon: "person.crop.circle.badge.checkmark", primary: !ui.authConnected) {
                    ui.signIn()
                }
                if ui.authConnected || ui.chatAccounts.contains(where: { $0.active }) {
                    actionButton("Отключить", icon: "person.crop.circle.badge.minus") { ui.signOut() }
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 9)
            if !ui.chatAccounts.isEmpty || ui.authConnected {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(ui.chatAccounts, id: \.id) { account in
                            Button((account.active ? "✓ " : "") + (account.email ?? account.label)) {
                                ui.switchAccount(account.id)
                            }.disabled(account.active)
                        }
                        Divider()
                        Button("Добавить аккаунт") { ui.signIn(newAccount: true) }
                    } label: {
                        Label("Аккаунты", systemImage: "person.2")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 120, alignment: .leading)
                    .disabled(busy)
                    Spacer()
                }
                .padding(.bottom, 5)
            }
            GooseSeparator()
            modelPicker(profile)
            HStack(spacing: 7) {
                actionButton("Получить доступные модели", icon: "arrow.clockwise") { ui.loadChatGPTModels(profile) }
                    .disabled(!ui.authConnected)
                actionButton("Тест ответа", icon: "checkmark.bubble") { ui.testChatGPTResponse(profile) }
                    .disabled(!ui.authConnected || profile.modelID.isEmpty || !ui.chatAccounts.contains { $0.active && $0.connected })
                    .help("Один короткий тестовый запрос; расходует небольшой лимит подписки.")
            }
            .padding(.vertical, 5)
            Text("Тест ответа отправляет лишь короткую фиксированную команду «OK», не историю, роль или экран; расходует небольшой лимит подписки.")
                .font(.system(size: 10)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            GooseSeparator().padding(.top, 5)
            Button { ui.openUsage() } label: {
                Label("Использование и лимиты ChatGPT ↗", systemImage: "chart.bar.xaxis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.sage)
                    .padding(.vertical, 8)
            }
            .buttonStyle(GooseScaleButtonStyle())
            Text("Вход выполняется через официальный поток авторизации, если он доступен для приложения. Доступные модели и лимиты зависят от аккаунта; ручные беседы отправляются выбранному провайдеру.")
                .font(.system(size: 10)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 3)
        }
    }

    private var compatibleCard: some View {
        GooseSettingsCard("OPENAI-СОВМЕСТИМЫЙ API", icon: "server.rack") {
            GooseSettingRow(profile.name,
                            profile.isRemote ? "Удалённый сервер · ручные беседы" : "Локальный сервер · должен быть запущен") {
                statusPill(ui.testedProfileID == profile.id ? "Проверено" : "Не проверено", good: ui.testedProfileID == profile.id)
            }
            Text(profile.baseURL)
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.muted)
                .lineLimit(2).textSelection(.enabled)
                .padding(.bottom, 7)
            Text(store.hasKey(for: profile.id) ? "API-ключ сохранён" : "API-ключ не задан")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted)
                .padding(.bottom, 6)
            GooseSeparator()
            modelPicker(profile)
            HStack(spacing: 7) {
                actionButton("Тестирование соединения", icon: "network", primary: true) { ui.test(profile) }
                actionButton("Обновить модели", icon: "arrow.clockwise") { ui.discover(profile) }
                actionButton("Изменить", icon: "pencil") { ui.beginEditor(profile) }
            }
            .padding(.top, 6)
            Text(profile.isRemote
                 ? "Список моделей загружается после сохранения или выбора сервера, а также по кнопке «Обновить модели». Тестирование отправляет выбранной модели короткую команду «OK»; возможен расход API."
                 : "Список моделей автоматически загружается при сохранении или открытии локального провайдера. Тестирование проверяет список и отправляет выбранной модели только короткую команду «OK».")
                .font(.system(size: 10)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }

    private func modelPicker(_ entry: GooseProviderProfile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Модель").font(.system(size: 13, weight: .semibold))
            if entry.models.isEmpty {
                Text(entry.modelID.isEmpty ? "Модель пока не выбрана" : entry.modelID)
                    .font(.system(size: 12)).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Picker("Модель", selection: Binding(get: { entry.modelID }, set: { ui.setModel($0, profile: entry) })) {
                    if entry.modelID.isEmpty { Text("Выбери модель").tag("") }
                    else if !entry.models.contains(where: { $0.id == entry.modelID }) { Text(entry.modelID).tag(entry.modelID) }
                    ForEach(entry.models, id: \.id) { found in
                        Text(found.name.isEmpty ? found.id : found.name).tag(found.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden().disabled(busy)
            }
            if entry.kind == .compatible,!entry.models.isEmpty,!entry.models.contains(where:{$0.id==entry.modelID}) {
                Text("Выбранная модель отсутствует в списке сервера.")
                    .font(.system(size: 11, weight:.medium)).foregroundStyle(palette.orange)
                    .fixedSize(horizontal:false,vertical:true)
            }
            if !entry.modelID.isEmpty {
                Text(entry.modelID)
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(palette.muted)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var providerEditor: some View {
        GooseSettingsCard(ui.editingExisting ? "ИЗМЕНИТЬ ПРОВАЙДЕРА" : "НОВЫЙ ПРОВАЙДЕР", icon: "slider.horizontal.3") {
            editorField("Название", placeholder: "Ollama, LM Studio или другой API", text: $ui.nameDraft)
            editorField("Base URL", placeholder: "http://127.0.0.1:11434/v1", text: $ui.urlDraft)
            Text("Базовый адрес OpenAI-совместимого API, например с окончанием /v1. Не указывай ключ в адресе.")
                .font(.system(size: 10)).foregroundStyle(palette.muted).padding(.bottom, 8)
            if !ui.editorModels.isEmpty {
                Text("Доступные модели").font(.system(size:12,weight:.semibold))
                Picker("Модель",selection:$ui.modelDraft) {
                    if ui.modelDraft.isEmpty || !ui.editorModels.contains(where:{$0.id==ui.modelDraft}) {
                        Text(ui.modelDraft.isEmpty ? "Выбери модель":ui.modelDraft+" · вне списка").tag(ui.modelDraft)
                    }
                    ForEach(ui.editorModels,id:\.id){model in Text(model.name).tag(model.id)}
                }
                .pickerStyle(.menu).labelsHidden().padding(.bottom,5)
            }
            editorField("ID модели (необязательно)", placeholder: "Выбери из списка или введи вручную", text: $ui.modelDraft)
            Text("API-ключ (необязательно)").font(.system(size: 12, weight: .semibold)).padding(.bottom, 4)
            SecureField(ui.editingHasKey ? "Оставь пустым, чтобы сохранить ключ" : "Введите API-ключ", text: $ui.keyDraft)
                .textFieldStyle(.plain).font(.system(size: 12))
                .padding(10).background(palette.pale, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.stroke,lineWidth: 1))
                .disabled(ui.clearKey)
            Text(ui.editingHasKey ? "Сохранённый ключ скрыт. При изменении адреса старый ключ не будет отправлен новому серверу." : "Ключ хранится отдельно от настроек в локальном файле приложения с ограниченными правами доступа.")
                .font(.system(size: 10)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.vertical, 7)
            if ui.editingHasKey {
                Toggle("Удалить сохранённый ключ",isOn: $ui.clearKey)
                    .toggleStyle(.checkbox).font(.system(size: 11))
                    .padding(.bottom, 7)
            }
            HStack(spacing:7) {
                actionButton("Получить модели", icon:"arrow.clockwise") { ui.discoverEditor() }
                actionButton("Тестирование соединения", icon:"network") { ui.discoverEditor(test:true) }
            }
            .padding(.vertical,5)
            .disabled(ui.urlDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Text("При сохранении будет получен список моделей с указанного сервера. Тестирование дополнительно отправляет фиксированную команду «OK», без истории или содержимого экрана.")
                .font(.system(size:10)).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            HStack(spacing: 7) {
                actionButton("Сохранить", icon: "checkmark", primary: true) { ui.saveEditor() }
                    .disabled(ui.nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ui.urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                actionButton("Отмена", icon: "xmark") { ui.wipeEditor() }
                Spacer(minLength: 0)
                if ui.editingExisting, let entry = ui.editing {
                    Button { ui.remove(entry) } label: {
                        Label("Удалить", systemImage: "trash")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.orange)
                    }
                    .buttonStyle(GooseScaleButtonStyle()).disabled(busy)
                }
            }
            .padding(.vertical, 6)
        }
        .disabled(busy)
    }

    private func editorField(_ name: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 12, weight: .semibold))
            TextField(placeholder, text: text)
                .textFieldStyle(.plain).font(.system(size: 12))
                .padding(10)
                .background(palette.pale, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.stroke,lineWidth: 1))
        }
        .padding(.vertical, 6)
    }

    private func actionButton(_ title: String, icon: String, primary: Bool = false,
                              _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(primary ? palette.selectionInk : palette.sage)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(primary ? palette.sage : palette.pale, in: RoundedRectangle(cornerRadius: 8))
                .lineLimit(1)
        }
        .buttonStyle(GooseScaleButtonStyle()).disabled(busy)
    }

    private func statusPill(_ title: String, good: Bool) -> some View {
        HStack(spacing: 5) {
            Circle().fill(good ? palette.sage : palette.orange).frame(width: 7, height: 7)
            Text(title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(good ? palette.sage : palette.orange)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(good ? palette.pale : palette.orangeWash, in: Capsule())
    }

    private func feedback(_ message: String, icon: String, isError: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isError ? palette.orange : palette.sage)
            Text(message).font(.system(size: 12)).foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isError ? palette.orangeWash : palette.pale, in: RoundedRectangle(cornerRadius: 12))
    }
}

// Continue explicit conversations in place using the exact same chat backend
// as the desktop bubble. No observation or activity context enters the dialogue.
@MainActor private struct GooseConversationsView: View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    @ObservedObject var model: GooseSettingsModel
    @ObservedObject private var store: GooseConversationStore
    init(model:GooseSettingsModel) {
        self.model=model
        self._store=ObservedObject(wrappedValue:model.conversationStore)
    }

    private var selected: GooseConversation? {
        guard let id = model.selectedConversationID else { return nil }
        return store.conversations.first { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let error = store.storageError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.orange)
                .padding(12)
                .background(palette.orangeWash, in: RoundedRectangle(cornerRadius: 12))
            }
            if let conversation = selected,let chat=model.archiveChat {
                detail(conversation,chat:chat)
                    .id(conversation.id)
            } else {
                conversationList
            }
        }
    }

    private var conversationList: some View {
        GooseSettingsCard("СОХРАНЁННЫЕ БЕСЕДЫ", icon: "bubble.left.and.bubble.right.fill") {
            HStack {
                Text("Бесед: \(store.conversations.count)")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                Button { confirmClear() } label: {
                    Label("Удалить все", systemImage: "trash")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.orange)
                }
                .buttonStyle(GooseScaleButtonStyle()).disabled(store.conversations.isEmpty)
            }
            .padding(.vertical, 8)
            Text("Сохраняются только сообщения и изображения из диалога с гусём. Данные наблюдения за экраном сюда не попадают.")
                .font(.system(size: 11)).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            if store.conversations.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 26, weight: .medium)).foregroundStyle(palette.sage)
                    Text("Пока нет бесед")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                    Text("Здесь будут диалоги, которые ты начнёшь с гусём.")
                        .font(.system(size: 12)).foregroundStyle(palette.muted)
                }
                .padding(.vertical, 28).frame(maxWidth: .infinity)
            } else {
                ForEach(store.conversations.sorted {
                    ($0.messages.last?.date ?? $0.createdAt) > ($1.messages.last?.date ?? $1.createdAt)
                }) { conversation in
                    GooseSeparator()
                    conversationRow(conversation)
                }
            }
        }
    }

    private func conversationRow(_ conversation: GooseConversation) -> some View {
        Button {
            model.selectedConversationID = conversation.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.sage)
                    .frame(width: 34, height: 34)
                    .background(palette.pale, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(conversation.title.isEmpty ? "Беседа с гусём" : conversation.title)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 7)
                        dateLabel(conversation.messages.last?.date ?? conversation.createdAt)
                    }
                    Text(conversation.messages.last.map { $0.text.isEmpty && $0.imagePNG != nil ? "Изображение" : $0.text } ?? "Нет сообщений")
                        .font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(2)
                    Text("Сообщений: \(conversation.messages.count)")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(palette.sage)
                }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.muted)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(GooseScaleButtonStyle())
        .accessibilityHint("Открыть сохранённую беседу")
    }

    private func detail(_ conversation: GooseConversation, chat:GooseChatModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    model.selectedConversationID = nil
                } label: {
                    Label("Все беседы", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.sage)
                }.buttonStyle(GooseScaleButtonStyle())
                Spacer()
                Button {
                    confirmDelete(conversation)
                } label: {
                    Label("Удалить беседу", systemImage: "trash")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.orange)
                }.buttonStyle(GooseScaleButtonStyle())
            }
            GooseSettingsCard {
                Text(conversation.title.isEmpty ? "Беседа с гусём" : conversation.title)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 7) {
                    dateLabel(conversation.createdAt)
                    Text("· Сообщений: \(conversation.messages.count)")
                        .font(.system(size: 11)).foregroundStyle(palette.muted)
                    Spacer(minLength: 4)
                    Text("История хранится на Mac")
                        .font(.system(size: 10)).foregroundStyle(palette.muted)
                        .lineLimit(1)
                        .help("Внешняя модель получает ограниченный контекст беседы после согласия; данные экрана не передаются.")
                }
                .padding(.top, 5)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:10) {
                        if conversation.messages.isEmpty {
                            Text("В этой беседе нет сообщений.")
                                .font(.system(size:12)).foregroundStyle(palette.muted)
                        }
                        ForEach(conversation.messages) { message in
                            messageBubble(message)
                        }
                        Color.clear.frame(height:1).id("archive-chat-bottom")
                    }
                    .padding(.horizontal,4).padding(.vertical,4)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
                .modifier(GooseTopScrollFade())
                .scrollIndicators(.visible)
                .frame(maxHeight:.infinity)
                .onAppear{proxy.scrollTo("archive-chat-bottom",anchor:.bottom)}
                .onChange(of:conversation.messages.count){_,_ in
                    withAnimation(.easeOut(duration:0.2)){proxy.scrollTo("archive-chat-bottom",anchor:.bottom)}
                }
            }
            GooseArchiveComposer(chat:chat,openProviders:{model.tab = .intelligence})
        }
    }

    private func messageBubble(_ message: GooseConversationMessage) -> some View {
        let human = message.human
        return HStack(alignment: .top, spacing: 5) {
            if human { Spacer(minLength: 24) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(human ? "Ты" : "Гусь")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.sage)
                    Spacer(minLength: 12)
                    dateLabel(message.date)
                }
                if !message.text.isEmpty {
                    GooseRichChatText(text:message.text,fontSize:13)
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let data = message.imagePNG {
                    conversationImage(data)
                }
            }
            .padding(12)
            .frame(maxWidth: 440, alignment: .leading)
            .background(human ? palette.lightSage.opacity(0.74) : palette.card,
                        in: RoundedRectangle(cornerRadius: 15))

            if !human { Spacer(minLength: 24) }
        }
    }

    private func conversationImage(_ data: Data) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image = NSImage(data: data) {
                Button {
                    GooseChatImage.open(data)
                } label: {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 345, maxHeight: 220, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(GooseScaleButtonStyle())
                .accessibilityLabel("Открыть прикреплённое изображение")
                HStack(spacing: 14) {
                    Button { GooseChatImage.open(data) } label: {
                        Label("Открыть", systemImage: "arrow.up.left.and.arrow.down.right")
                    }.buttonStyle(GooseScaleButtonStyle())
                        .accessibilityLabel("Открыть изображение")
                    Button { GooseChatImage.save(data) } label: {
                        Label("Сохранить PNG", systemImage: "square.and.arrow.down")
                    }.buttonStyle(GooseScaleButtonStyle())
                        .accessibilityLabel("Сохранить изображение PNG")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.sage)
            } else {
                Label("Изображение не удалось открыть", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.orange)
            }
        }
        .padding(.top, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dateLabel(_ date: Date) -> some View {
        Text(date, format: .dateTime.day().month().hour().minute().locale(Locale(identifier: "ru_RU")))
            .font(.system(size: 10)).foregroundStyle(palette.muted)
            .lineLimit(1)
    }

    private func confirmDelete(_ conversation: GooseConversation) {
        let alert = NSAlert()
        alert.messageText = "Удалить эту беседу?"
        alert.informativeText = "Сообщения этой беседы будут удалены с Mac. Восстановить их не получится."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Удалить")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.cancelArchiveTurn()
        store.delete(conversation.id)
        if !store.conversations.contains(where: { $0.id == conversation.id }) {
            model.selectedConversationID = nil
        }
    }

    private func confirmClear() {
        guard !store.conversations.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Удалить все беседы?"
        alert.informativeText = "Все сохранённые диалоги с гусём будут удалены с Mac. Это действие нельзя отменить."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Удалить всё")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.clear()
        if store.conversations.isEmpty { model.selectedConversationID = nil }
    }
}

/// Fixed composer below the scrollable archive. The exact saved ID is retained
/// by the model, and external-provider consent is requested only on submission.
@MainActor private struct GooseArchiveComposer:View {
    @Environment(\.gooseIllustrated) private var illustrated
    private var palette: GoosePalette { illustrated ? GoosePalette.illustrated : GoosePalette.classic }
    @ObservedObject var chat:GooseChatModel
    let openProviders:()->Void
    @ObservedObject private var providerStore=GooseProviderStore.shared
    @FocusState private var focused:Bool
    private var empty:Bool {chat.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if let notice=chat.notices.last {
                HStack(alignment:.top,spacing:8) {
                    Image(systemName:"info.circle").foregroundStyle(palette.orange)
                    VStack(alignment:.leading,spacing:5) {
                        Text(notice.text).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                        if chat.showProviderSettings {
                            Button("Настройки модели",action:openProviders).buttonStyle(GooseScaleButtonStyle())
                                .font(.system(size:11,weight:.semibold)).foregroundStyle(palette.sage)
                        }
                        if chat.showChatGPTUsage {Button("Открыть ChatGPT"){chat.openChatGPTUsage()}.buttonStyle(.borderless)}
                    }
                    Spacer(minLength:0)
                }.padding(10).background(palette.orangeWash,in:RoundedRectangle(cornerRadius:10))
            }
            if chat.isDrawing {
                HStack(spacing:9) {
                    Image(systemName:"paintpalette").foregroundStyle(palette.sage)
                    Text(chat.imageSheetPresented ? "Создание изображения…" : "Холст готов").font(.system(size:12,weight:.semibold))
                    Spacer()
                    Button(chat.imageSheetPresented ? "Открыть окно" : "Открыть Image Playground"){
                        if chat.imageSheetPresented {chat.focusDrawingWindow()}else{chat.openDrawingSheet()}
                    }.buttonStyle(.borderedProminent).tint(palette.sage)
                    Button("Отменить"){chat.cancelTurn()}.buttonStyle(.borderless)
                }
            } else if chat.sending {
                HStack(spacing:8) {
                    ProgressView().controlSize(.small)
                    Text(chat.authorizing ? "Проверяю подключение…" : chat.generationStage+"…")
                        .font(.system(size:12,weight:.medium))
                    Spacer()
                    Button {chat.cancelTurn();focused=true} label:{
                        Label("Остановить",systemImage:"stop.circle")
                    }.buttonStyle(.borderless).font(.system(size:12,weight:.semibold))
                }
            }
            HStack(alignment:.bottom,spacing:9) {
                ZStack(alignment:.topLeading) {
                    TextEditor(text:$chat.draft)
                        .font(.system(size:13))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .focused($focused)
                        .disabled(chat.sending)
                        .accessibilityLabel("Сообщение гусю")
                    if empty {
                        Text("Продолжить беседу…").foregroundStyle(palette.muted)
                            .font(.system(size:13)).padding(.top,11).padding(.leading,12).allowsHitTesting(false)
                    }
                }
                .frame(height:76)
                .background(palette.pale,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(palette.stroke,lineWidth:1))
                Button {chat.send();focused=true} label:{
                    Image(systemName:"arrow.up").font(.system(size:20,weight:.semibold))
                        .frame(width:42,height:42)
                }
                .buttonStyle(.borderedProminent).tint(palette.sage)
                .disabled(empty || chat.sending)
                .keyboardShortcut(.return,modifiers:[.command])
                .help("Отправить ⌘↩").accessibilityLabel("Отправить сообщение")
            }
            HStack(spacing:6) {
                Image(systemName:"cpu")
                Text(chat.selectedRouteLabel).lineLimit(1).help(chat.selectedRouteLabel)
                Spacer(minLength:3)
                Text("⌘↩ отправить").lineLimit(1)
            }.font(.system(size:10)).foregroundStyle(palette.muted)
        }
        .padding(14)
        .background(palette.card,in:RoundedRectangle(cornerRadius:15))

    }
}

@MainActor private final class GooseSettingsController: NSObject, NSWindowDelegate {
    static let shared = GooseSettingsController()
    private var window: NSWindow?
    private var model: GooseSettingsModel?

    var isVisible: Bool { window?.isVisible == true }

    // The settings window is wider and taller by default, but never demands
    // more desktop space than the screen containing the pointer can provide.
    private static func defaultFrame(in visible: NSRect) -> NSRect {
        let marginX = min(20, max(0, (visible.width - 758) / 2))
        let marginY = min(20, max(0, (visible.height - 580) / 2))
        let usable = visible.insetBy(dx: marginX, dy: marginY)
        let width = min(1185, usable.width)
        let height = min(930, usable.height)
        return NSRect(x: usable.midX - width / 2, y: usable.midY - height / 2,
                      width: width, height: height).integral
    }

    func windowWillClose(_ notification: Notification) {
        GooseProviderSettingsModel.shared.wipeEditor()
        model?.cancelArchiveTurn()
    }

    private static func applyChrome(to window:NSWindow,theme:Int,illustrated:Bool) {
        window.appearance = theme == 1 ? NSAppearance(named:.aqua) : theme == 2 ? NSAppearance(named:.darkAqua) : nil
        window.backgroundColor=GoosePalette.windowCanvas(illustrated:illustrated)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
    }

    func applyTheme(_ value: Int) {
        guard let window,let model else{return}
        Self.applyChrome(to:window,theme:value,illustrated:model.state.settingsIllustrated)
    }

    // Keep real traffic lights, window resize/drag and accessibility. The
    // hosting view covers the titlebar; the existing 30pt content inset
    // reserves space for those controls instead of double-padding the safe area.
    fileprivate static func makeWindow(model:GooseSettingsModel,frame:NSRect)->NSWindow {
        let host=NSHostingController(rootView:GooseSettingsView(model:model))
        host.safeAreaRegions=[]
        let mask:NSWindow.StyleMask=[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView]
        let window=NSWindow(contentRect:NSWindow.contentRect(forFrameRect:frame,styleMask:mask),
                            styleMask:mask,backing:.buffered,defer:false)
        window.title="Настройки"
        window.contentViewController=host
        window.minSize=NSSize(width:758,height:580)
        window.isReleasedWhenClosed=false
        Self.applyChrome(to:window,theme:model.state.settingsTheme,illustrated:model.state.settingsIllustrated)
        window.setFrame(frame,display:false)
        return window
    }

    func open(for app: GooseApp, tab: GooseSettingsTab? = nil, observation: Bool = false) {
        if let window, let model {
            if let tab { model.tab = tab; if tab == .activity { model.logSection = 0 } }
            if observation { model.navigateToObservation() }
            model.refresh()
            applyTheme(app.settingsTheme)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = GooseSettingsModel(app)
        if let tab { model.tab = tab; if tab == .activity { model.logSection = 0 } }
        if observation { model.navigateToObservation() }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:800)
        let initialFrame = Self.defaultFrame(in:visible)
        let window=Self.makeWindow(model:model,frame:initialFrame)
        window.delegate=self
        self.model = model; self.window = window
        applyTheme(app.settingsTheme)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

// Main.swift's menu calls this direct action; settings remain native and separate
// from the goose overlay, so they never swallow desktop cursor events.
@MainActor extension GooseApp {
    @objc func openSettings() {
        GooseSettingsController.shared.open(for: self)
    }

    @objc func openHatShop() {
        guard featureEnabled(.hats) else{return}
        GooseSettingsController.shared.open(for: self, tab: .shop)
    }

    @objc func openObservationSettings() {
        if GooseOnboardingController.shared.isAwaitingObservation(for:self),GooseOnboardingController.shared.resumeIfNeeded(for:self){return}
        GooseSettingsController.shared.open(for: self, tab: .intelligence, observation: true)
    }

    @objc func openAbout() {
        GooseSettingsController.shared.open(for: self, tab: .about)
    }

    @objc func openQueue() {
        GooseSettingsController.shared.open(for: self, tab: .activity)
    }
}


// Offscreen settings QA uses only an isolated temporary preference suite.
@MainActor enum GooseSettingsFixture {
    static func liveGacha() {
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        let fixture=GooseApp()
        let suite="dev.foxonwave.goose.gacha-live-fixture"
        fixture.prefs.removePersistentDomain(forName:suite)
        fixture.coinWallet.earn(max(0,350-fixture.coinBalance));fixture.setSettingsTheme(2)
        let model=GooseSettingsModel(fixture,gachaFixture:true);model.tab = .shop;model.showGacha=true
        let window=NSWindow(contentRect:CGRect(x:40,y:40,width:1100,height:850),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        window.title="Yet Another Goose — 3D capsule machine fixture";window.isReleasedWhenClosed=false;window.appearance=NSAppearance(named:.darkAqua)
        let view=NSHostingView(rootView:GooseSettingsView(model:model));window.contentView=view;window.orderFrontRegardless()
        print("GACHA_WINDOW_ID: \(window.windowNumber)");fflush(stdout)
        func findMachine(_ view:NSView)->GooseMachineSCNView? {
            if let machine=view as? GooseMachineSCNView{return machine}
            for child in view.subviews {if let result=findMachine(child){return result}}
            return nil
        }
        Timer.scheduledTimer(withTimeInterval:1.15,repeats:false){_ in
            MainActor.assumeIsolated {
                if let machine=findMachine(view)?.sceneModel {
                    let samples=machine.capsulePositions
                    let bounded=samples.count==24 && samples.allSatisfy{$0.y>2.36 && $0.y<4.55 && abs($0.x)<1.4 && abs($0.z)<0.95}
                    let depths=Set(samples.map{Int(($0.z*10).rounded())}).count
                    print("GACHA_PHYSICS_\(bounded && depths>1 ? "OK":"FAIL") capsules=\(samples.count) depthCoordinates=\(depths)");fflush(stdout)
                }
            }
        }
        Timer.scheduledTimer(withTimeInterval:15.0,repeats:false){_ in
            MainActor.assumeIsolated {
                let skip=CommandLine.arguments.contains("--probe-gacha-skip")
                let expected=350-GooseGacha.cost*(skip ? 2:1)
                let count=skip ? 4:3
                let ok=fixture.coinBalance==expected && fixture.coinWallet.owns(.crown) && fixture.coinWallet.ownedHatIDs.count==count
                print("GACHA_LIVE_WALLET_\(ok ? "OK":"FAIL") balance=\(fixture.coinBalance) owned=\(fixture.coinWallet.ownedHatIDs.count)");fflush(stdout)
                fixture.prefs.removePersistentDomain(forName:suite)
                window.orderOut(nil)
                exit(ok ? 0:1)
            }
        }
        app.run()
    }

    static func renderShop(app:GooseApp)->Bool {
        var rendered=0
        let originalTheme=app.settingsTheme
        let originalMode=app.prefs.integer(forKey:"gooseShopPreviewMode")
        defer{app.settingsTheme=originalTheme;app.prefs.set(originalMode,forKey:"gooseShopPreviewMode")}
        guard GooseHat.allCases.filter({$0 != .none}).allSatisfy({Bundle.main.url(forResource:"GachaHat-\($0.rawValue)",withExtension:"png") != nil}) else{return false}
        for (theme,mode) in [(1,0),(2,0),(1,1),(2,1)] {
            app.settingsTheme=theme
            let model=GooseSettingsModel(app);model.tab = .shop;model.shopPreviewMode=mode
            guard GooseSettingsModel(app).shopPreviewMode==mode else{return false}
            let view=NSHostingView(rootView:GooseSettingsView(model:model))
            let size=CGSize(width:1100,height:850)
            let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled],backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false
            window.appearance=NSAppearance(named:theme==2 ? .darkAqua:.aqua)
            window.contentView=view;view.frame=NSRect(origin:.zero,size:size)
            view.layoutSubtreeIfNeeded();view.displayIfNeeded()
            if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:bitmap)
                let name=(theme==1 ? "light":"dark")+(mode==1 ? "-hat-only":"")
                if let png=bitmap.representation(using:.png,properties:[:]),png.count>5000,
                    (try? png.write(to:URL(fileURLWithPath:"/tmp/goose-shop-"+name+".png"))) != nil {rendered+=1}
            }
            window.close()
        }
        return rendered==4
    }
    /// Exercise the actual wardrobe component, including its menu binding,
    /// wallet dates and the saved sorting choice, in the isolated settings fixture.
    static func renderWardrobe(app:GooseApp)->Bool {
        let old=app.prefs.object(forKey:"gooseWardrobeSort")
        defer {
            if let old {app.prefs.set(old,forKey:"gooseWardrobeSort")}
            else {app.prefs.removeObject(forKey:"gooseWardrobeSort")}
        }
        let model=GooseSettingsModel(app)
        guard model.state.hatAcquisitionDates==app.coinWallet.hatAcquisitionDates else{return false}
        model.wardrobeSort = .dateDescending
        guard GooseSettingsModel(app).wardrobeSort == .dateDescending else{return false}
        let component=GooseSettingsView(model:model).wardrobe
            .padding(20).background(GoosePalette.classic.canvas)
            .environment(\.gooseIllustrated,app.settingsIllustrated)
        let view=NSHostingView(rootView:component)
        let size=NSSize(width:820,height:510)
        let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.contentView=view;view.frame=NSRect(origin:.zero,size:size)
        view.layoutSubtreeIfNeeded();view.displayIfNeeded()
        defer{window.close()}
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{return false}
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let png=bitmap.representation(using:.png,properties:[:]),png.count>5000 else{return false}
        return (try? png.write(to:URL(fileURLWithPath:"/tmp/goose-wardrobe-date-sort.png"))) != nil
    }
    static func renderArchive(app:GooseApp)->Bool {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("goose-archive-preview-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=GooseConversationStore(url:dir.appendingPathComponent("archive.json"))
        let id=store.begin("Как устроен гипотетический цикл в Swift?")
        guard store.append(id,text:"Вот небольшой пример:\n\n```swift\nfor index in 1...3 {\n    print(index)\n}\n```\n\nЦикл выполнится три раза.",human:false) else{return false}
        var rendered=0
        let originalTheme=app.settingsTheme
        defer{app.settingsTheme=originalTheme}
        for theme in [1,2] {
            app.settingsTheme=theme
            let model=GooseSettingsModel(app,conversationStore:store,archiveFixture:true)
            model.tab = .conversations;model.selectedConversationID=id
            model.archiveChat?.draft="А как сделать это с массивом?"
            let view=NSHostingView(rootView:GooseSettingsView(model:model))
            let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1100,height:850),styleMask:[.titled],backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false
            window.appearance=NSAppearance(named:theme==2 ? .darkAqua:.aqua)
            window.contentView=view;view.frame=NSRect(x:0,y:0,width:1100,height:850)
            view.layoutSubtreeIfNeeded();view.displayIfNeeded()
            if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:bitmap)
                let name=theme==1 ? "light":"dark"
                if let png=bitmap.representation(using:.png,properties:[:]),png.count>5000,
                    (try? png.write(to:URL(fileURLWithPath:"/tmp/goose-archive-chat-"+name+".png"))) != nil {rendered+=1}
            }
            window.close()
        }
        return rendered==2
    }
    /// Same real settings view for both skins, including compact geometry.
    /// The switch uses the production binding and must preserve every other setting.
    static func renderPolish(app:GooseApp)->Bool {
        guard GooseTopScrollFade.progress(offset:-5)==0,GooseTopScrollFade.progress(offset:0)==0,
              GooseTopScrollFade.progress(offset:11)==0.5,GooseTopScrollFade.progress(offset:40)==1,
              GooseTopScrollFade.edges(offset:0,topInset:0,bottomInset:0,contentHeight:500,viewportHeight:300,bottom:true)==CGSize(width:0,height:1),
              GooseTopScrollFade.edges(offset:200,topInset:0,bottomInset:0,contentHeight:500,viewportHeight:300,bottom:true)==CGSize(width:1,height:0),
              GooseTopScrollFade.edges(offset:100,topInset:0,bottomInset:0,contentHeight:500,viewportHeight:300,bottom:false)==CGSize(width:1,height:0),
              GooseTopScrollFade.edges(offset:0,topInset:0,bottomInset:0,contentHeight:200,viewportHeight:300,bottom:true)==CGSize.zero,
              GooseScaleButtonStyle.scale(pressed:true,reduceMotion:false)<1,
              GooseScaleButtonStyle.scale(pressed:false,reduceMotion:false)==1,
              GooseScaleButtonStyle.scale(pressed:true,reduceMotion:true)==1 else{return false}
        let skin=app.settingsIllustrated,theme=app.settingsTheme
        defer{app.setSettingsIllustrated(skin);app.settingsTheme=theme}
        app.setSettingsIllustrated(true);app.settingsTheme=1
        let model=GooseSettingsModel(app);model.tab = .general
        let w=GooseSettingsController.makeWindow(model:model,frame:NSRect(x:0,y:0,width:1100,height:850))
        defer{w.close()}
        guard let content=w.contentView,let frame=content.superview else{return false}
        frame.layoutSubtreeIfNeeded();frame.displayIfNeeded()
        func findScrolls(_ view:NSView)->[NSScrollView] {
            (view as? NSScrollView).map{[$0]} ?? view.subviews.flatMap(findScrolls)
        }
        let candidates=findScrolls(content)
        guard let scroll=candidates.max(by:{$0.frame.width < $1.frame.width}),
              scroll.frame.width>300,let doc=scroll.documentView,
              doc.bounds.height>scroll.contentView.bounds.height+100 else {
            print("POLISH_SCROLL_MISSING: \(candidates.map{ $0.frame.size })")
            return false
        }
        let clip=scroll.contentView,oldOrigin=clip.bounds.origin
        let positive=doc.isFlipped ? CGFloat(155):CGFloat(-155)
        clip.scroll(to:CGPoint(x:oldOrigin.x,y:oldOrigin.y+positive))
        scroll.reflectScrolledClipView(clip)
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        frame.layoutSubtreeIfNeeded();frame.displayIfNeeded()
        let traveled=abs(clip.bounds.origin.y-oldOrigin.y)
        guard traveled>100,let bitmap=frame.bitmapImageRepForCachingDisplay(in:frame.bounds) else {
            print("POLISH_SCROLL_FAILED: traveled=\(traveled)")
            return false
        }
        frame.cacheDisplay(in:frame.bounds,to:bitmap)
        guard let png=bitmap.representation(using:.png,properties:[:]),png.count>5000,
              (try? png.write(to:URL(fileURLWithPath:"/tmp/goose-polish-scrolled.png"))) != nil else{return false}
        print("SETTINGS_POLISH_OK: native scroll=\(traveled) pt, scale and fade verified")
        return true
    }

    static func renderWindowChrome(app:GooseApp)->Bool {
        let original=app.settingsIllustrated,originalTheme=app.settingsTheme
        defer {app.setSettingsIllustrated(original);app.settingsTheme=originalTheme}
        var passed=0
        for (skin,theme,name) in [(true,1,"storybook-light"),(true,2,"storybook-dark"),(false,1,"classic-light"),(false,2,"classic-dark")] {
            app.setSettingsIllustrated(skin);app.settingsTheme=theme
            let model=GooseSettingsModel(app); model.tab = .appearance
            let w=GooseSettingsController.makeWindow(model:model,frame:NSRect(x:0,y:0,width:1100,height:850))
            defer{w.close()}
            guard w.titleVisibility == .hidden,w.titlebarAppearsTransparent,w.titlebarSeparatorStyle == .none,
                  w.styleMask.contains(.fullSizeContentView),
                  let host=w.contentViewController as? NSHostingController<GooseSettingsView>,host.safeAreaRegions.isEmpty,
                  let close=w.standardWindowButton(.closeButton),
                  let mini=w.standardWindowButton(.miniaturizeButton),
                  let zoom=w.standardWindowButton(.zoomButton),
                  !close.isHidden,!mini.isHidden,!zoom.isHidden,
                  let content=w.contentView,let frameView=content.superview else{return false}
            frameView.layoutSubtreeIfNeeded()
            // Full-size hosting must actually reach the window top. Verify
            // traffic lights sit within the native chrome and retain clearance.
            let contentInFrame=content.convert(content.bounds,to:frameView)
            let buttonInFrame=close.convert(close.bounds,to:frameView)
            let top=frameView.isFlipped ? frameView.bounds.minY:frameView.bounds.maxY
            let contentTop=frameView.isFlipped ? contentInFrame.minY:contentInFrame.maxY
            let buttonBottomOffset=frameView.isFlipped ? buttonInFrame.maxY-top:top-buttonInFrame.minY
            guard abs(contentTop-top)<=2,buttonBottomOffset<=30,buttonBottomOffset>0 else {
                print("CHROME_GEOMETRY_FAIL contentTop=\(contentTop) frameTop=\(top) trafficBottom=\(buttonBottomOffset)")
                return false
            }
            frameView.displayIfNeeded()
            guard let bitmap=frameView.bitmapImageRepForCachingDisplay(in:frameView.bounds) else{return false}
            frameView.cacheDisplay(in:frameView.bounds,to:bitmap)
            guard let png=bitmap.representation(using:.png,properties:[:]),png.count>5000,
                  (try? png.write(to:URL(fileURLWithPath:"/tmp/goose-chrome-"+name+".png"))) != nil else{return false}
            passed+=1
        }
        print("WINDOW_CHROME_OK: \(passed)/4 native window variants")
        return passed==4
    }
    static func renderStyleVariants(app:GooseApp)->Bool {
        guard GooseSprig.variantFixture() else{return false}
        let original=app.settingsIllustrated,theme=app.settingsTheme
        defer{app.setSettingsIllustrated(original);app.settingsTheme=theme}
        let model=GooseSettingsModel(app)
        model.tab = .general
        let baseline=model.state
        model.perform{$0.setSettingsIllustrated(!original)}
        var expected=baseline;expected.settingsIllustrated = !original
        guard model.state==expected,model.tab == .general,
              app.prefs.bool(forKey:"settingsIllustrated") == !original else{return false}
        model.perform{$0.setSettingsIllustrated(original)}
        guard model.state==baseline,app.prefs.bool(forKey:"settingsIllustrated")==original else{return false}
        let cases:[(Bool,Int,GooseSettingsTab,CGSize,String)]=[
            (true,1,.appearance,CGSize(width:1100,height:850),"illustrated-light"),
            (true,2,.appearance,CGSize(width:1100,height:850),"illustrated-dark"),
            (false,1,.appearance,CGSize(width:1100,height:850),"classic-light"),
            (false,2,.appearance,CGSize(width:1100,height:850),"classic-dark"),
            (true,1,.general,CGSize(width:758,height:580),"compact-general"),
            (false,1,.general,CGSize(width:1100,height:850),"classic-general"),
            (true,1,.general,CGSize(width:1100,height:850),"illustrated-general"),
            (true,1,.appearance,CGSize(width:1185,height:930),"illustrated-large")]
        var count=0
        for (skin,theme,tab,size,name) in cases {
            app.setSettingsIllustrated(skin);app.settingsTheme=theme
            let model=GooseSettingsModel(app);model.tab=tab
            let view=NSHostingView(rootView:GooseSettingsView(model:model))
            let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled],backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false
            window.appearance=NSAppearance(named:theme==2 ? .darkAqua:.aqua)
            window.contentView=view;view.frame=NSRect(origin:.zero,size:size)
            view.layoutSubtreeIfNeeded();view.displayIfNeeded()
            if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:bitmap)
                if let png=bitmap.representation(using:.png,properties:[:]),png.count>5000,
                   (try? png.write(to:URL(fileURLWithPath:"/tmp/goose-style-"+name+".png"))) != nil {count+=1}
            }
            window.close()
        }
        print("SETTINGS_STYLE_VARIANTS: \(count)/\(cases.count), preference and unchanged state verified")
        return count==cases.count
    }
    static func render(app:GooseApp)->Bool {
        let cases:[(GooseSettingsTab,Int,String)]=[
            (.about,1,"about-light"),(.about,2,"about-dark"),
            (.appearance,1,"appearance-light"),(.appearance,2,"appearance-dark"),(.appearance,2,"appearance-rubber"),(.general,1,"general-light"),(.general,2,"general-dark"),
            (.behaviour,1,"behaviour-light"),(.behaviour,2,"behaviour-dark"),
            (.sounds,1,"character-light"),(.sounds,2,"character-dark"),
            (.intelligence,1,"intelligence-light"),(.intelligence,2,"intelligence-dark"),
            (.activity,1,"activity-light"),(.activity,2,"activity-dark"),
            (.statistics,1,"statistics-light"),(.statistics,2,"statistics-dark"),
            (.audio,2,"sounds-dark"),(.fun,2,"fun-dark")]
        var count=0
        let originalBody=app.bodyStyle.rawValue
        defer {app.setBodyStyle(originalBody)}
        for (tab,theme,name) in cases {
            if name=="appearance-rubber" {app.setBodyStyle(GooseBodyStyle.rubber.rawValue)} else {app.setBodyStyle(originalBody)}
            app.settingsTheme=theme
            let model=GooseSettingsModel(app);model.tab=tab
            if tab == .statistics {
                var sample=GooseStatisticsSnapshot()
                sample.runtime=2*86400+5*3600+12*60;sample.visible=150200;sample.sleepTime=12300
                sample.hatWear=[GooseHat.teemo.rawValue:5600];sample.steps=14382;sample.muddySteps=986
                sample.walkingDistance=192340;sample.swimmingDistance=32800;sample.naps=42
                sample.cursorThefts=31;sample.jokes=82;sample.memes=38;sample.gifs=45;sample.advice=17
                sample.deliveries=101;sample.honks=289;sample.boomboxes=11
                model.applyStatisticsFixture(sample)
            }
            let view=NSHostingView(rootView:GooseSettingsView(model:model))
            let height:CGFloat=tab == .statistics ? 1050:850
            let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1100,height:height),styleMask:[.titled],backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false
            window.appearance=NSAppearance(named:theme==2 ? .darkAqua:.aqua)
            window.contentView=view;view.frame=NSRect(x:0,y:0,width:1100,height:height)
            view.layoutSubtreeIfNeeded();view.displayIfNeeded()
            if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds){
                view.cacheDisplay(in:view.bounds,to:bitmap)
                if let data=bitmap.representation(using:.png,properties:[:]),data.count>5000,
                   (try? data.write(to:URL(fileURLWithPath:"/tmp/goose-v19-"+name+".png"))) != nil {count+=1}
            }
            window.close()
        }
        return count==cases.count && renderWardrobe(app:app) && renderArchive(app:app)
    }
}
