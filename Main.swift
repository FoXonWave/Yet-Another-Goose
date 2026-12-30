import AppKit
import Combine
import AVFoundation
import FoundationModels
import CoreGraphics
import Vision
import Translation
import ImagePlayground

enum GooseFrequency:Int,CaseIterable {
    case chaos,frequent,moderate,rare,quiet,calm
    var range:ClosedRange<Double>{
        switch self {case .chaos:return 10...30;case .frequent:return 30...90;case .moderate:return 45...240;case .rare:return 120...480;case .quiet:return 300...900;case .calm:return 600...1800}
    }
    var name:String {["Хаос","Часто","Умеренно","Редко","Тихо","Штиль"][rawValue]}
    var label:String {name+" · "+String(Int(range.lowerBound))+"–"+String(Int(range.upperBound))+" сек."}
    func next(after now:Double)->Double {now+Double.random(in:range)}
}
/// All behavioral ranges are bounded and monotonically change across the six
/// levels; manual content timing is independent of the physical temperament.
struct GooseTemperament {
    let level:Int
    init(_ level:Int){self.level=max(0,min(5,level))}
    var frequency:GooseFrequency {GooseFrequency(rawValue:5-level)!}
    var sleepInterval:ClosedRange<Double> {[75...150,120...240,180...420,240...480,360...720,600...1200][level]}
    var sleepDuration:ClosedRange<Double> {[120...300,80...260,45...220,30...180,30...130,30...80][level]}
    var movementInterval:ClosedRange<Double> {[18...35,12...24,5...12,3...8,2...5,1...3][level]}
    var prankInterval:ClosedRange<Double> {[150...300,95...180,45...100,35...80,25...60,20...45][level]}
    var grabChance:Double {[0.10,0.18,0.27,0.32,0.38,0.43][level]}
    var dismissalReactionChance:Double {[0.025,0.05,0.10,0.17,0.26,0.38][level]}
    var dismissalReactionCooldown:Double {[28,25,22,19,15,12][level]}
    var muddyInterval:ClosedRange<Double> {[150...260,95...180,48...100,32...70,20...45,12...30][level]}
    static func contextProbability(_ attention:Int)->Double {[0.10,0.25,0.45,0.65,0.82,0.95][max(0,min(5,attention))]}
}
/// A short-lived response to an explicitly closed delivered window. Closing
/// a window never authorizes a cursor capture if cursor pranks are disabled.
struct GooseDismissalReaction {
    var readyAt=0.0
    var expiresAt=0.0
    var cooldownUntil=0.0
    var pending:Bool {expiresAt>0}
    mutating func consider(now:Double,profile:GooseTemperament,userClosed:Bool,enabled:Bool,awake:Bool,roll:Double)->Bool {
        guard userClosed,enabled,awake,!pending,now>=cooldownUntil,roll>=0,roll<profile.dismissalReactionChance else{return false}
        readyAt=now+0.28;expiresAt=now+6
        cooldownUntil=now+profile.dismissalReactionCooldown
        return true
    }
    mutating func take(now:Double,enabled:Bool,awake:Bool,busy:Bool,safe:Bool)->Bool {
        guard pending else{return false}
        guard enabled,awake,now<expiresAt else{cancel();return false}
        guard now>=readyAt,!busy,safe else{return false}
        cancel();return true
    }
    mutating func cancel(){readyAt=0;expiresAt=0}
    static func fixtureChecks()->Bool {
        let quiet=GooseTemperament(0),active=GooseTemperament(5)
        var r=Self()
        guard !r.consider(now:10,profile:active,userClosed:false,enabled:true,awake:true,roll:0),
            !r.consider(now:10,profile:active,userClosed:true,enabled:false,awake:true,roll:0),
            !r.consider(now:10,profile:active,userClosed:true,enabled:true,awake:false,roll:0),
            !r.consider(now:10,profile:quiet,userClosed:true,enabled:true,awake:true,roll:0.12),
            r.consider(now:10,profile:active,userClosed:true,enabled:true,awake:true,roll:0.12),
            !r.take(now:10.1,enabled:true,awake:true,busy:false,safe:true),
            !r.take(now:10.4,enabled:true,awake:true,busy:true,safe:true),
            !r.take(now:10.5,enabled:true,awake:true,busy:false,safe:false),
            r.take(now:11,enabled:true,awake:true,busy:false,safe:true),
            !r.pending,!r.consider(now:12,profile:active,userClosed:true,enabled:true,awake:true,roll:0),
            r.consider(now:25,profile:active,userClosed:true,enabled:true,awake:true,roll:0),
            !r.take(now:32,enabled:true,awake:true,busy:false,safe:true),!r.pending else{return false}
        return (0..<5).allSatisfy{GooseTemperament($0).dismissalReactionChance<GooseTemperament($0+1).dismissalReactionChance}
    }
}
/// One-shot consent ticket used only when macOS screen permission was not
/// available after the user's explicit "Разрешить". Never a persistent
/// preference enabling observation on ordinary launches.
struct PendingObservationConsent {
    static let key="pendingObservationPermission.v1"
    static let lifetime:TimeInterval=15*60
    let issuedAt:TimeInterval
    let scope:Int
    enum Decision:Equatable {case waiting,enable,discard}
    var storage:[String:Any] {["issuedAt":issuedAt,"scope":scope]}
    init(at now:TimeInterval,scope:Int){issuedAt=now;self.scope=scope}
    init?(storage:[String:Any]?) {
        guard let storage,let issued=storage["issuedAt"] as? Double,
              let scope=storage["scope"] as? Int,issued.isFinite,(0...1).contains(scope) else{return nil}
        self.init(at:issued,scope:scope)
    }
    func decision(now:TimeInterval,scope currentScope:Int,granted:Bool)->Decision {
        let age=now-issuedAt
        guard age.isFinite,age>=0,age<Self.lifetime,scope==currentScope,(0...1).contains(scope) else{return .discard}
        return granted ? .enable:.waiting
    }
    static func fixtureChecks()->Bool {
        let ticket=Self(at:1000,scope:0)
        guard let decoded=Self(storage:ticket.storage),
              decoded.decision(now:1000,scope:0,granted:false) == .waiting,
              decoded.decision(now:1000,scope:0,granted:true) == .enable,
              decoded.decision(now:1899,scope:0,granted:true) == .enable,
              decoded.decision(now:1900,scope:0,granted:true) == .discard,
              decoded.decision(now:999,scope:0,granted:true) == .discard,
              decoded.decision(now:1001,scope:1,granted:true) == .discard,
              Self(storage:nil)==nil,
              Self(storage:["issuedAt":1000.0,"scope":3])==nil else{return false}
        return true
    }
}
/// A one-use continuation for an explicitly accepted in-app update only.
    /// It is not a permission grant and never survives an ordinary reboot.
struct ObservationUpdateContinuation {
    static let key="observationUpdateContinuation.v1"
    static let lifetime:TimeInterval=15*60
    let version:String
    let path:String
    let issuedAt:TimeInterval
    let scope:Int
    var storage:[String:Any]{["version":version,"path":path,"issuedAt":issuedAt,"scope":scope]}
    init(version:String,path:String,issuedAt:TimeInterval,scope:Int){self.version=version;self.path=path;self.issuedAt=issuedAt;self.scope=scope}
    init?(storage:[String:Any]?) {
        guard let v=storage?["version"] as? String,GooseUpdateVersion(v) != nil,
              let p=storage?["path"] as? String,p.hasPrefix("/"),p.count<=2048,
              let t=storage?["issuedAt"] as? Double,t.isFinite,
              let s=storage?["scope"] as? Int,(0...1).contains(s) else{return nil}
        self.init(version:v,path:p,issuedAt:t,scope:s)
    }
    enum Decision:Equatable{case discard,restore,needsSystemPermission}
    func decision(now:TimeInterval,version:String,path:String,scope:Int,granted:Bool)->Decision {
        let age=now-issuedAt
        guard age.isFinite,age>=0,age<Self.lifetime,self.version==version,self.path==path,self.scope==scope else{return .discard}
        return granted ? .restore:.needsSystemPermission
    }
    static func fixtureChecks()->Bool{
        let p="/Applications/Yet Another Goose.app"
        let ticket=Self(version:"0.20.0",path:p,issuedAt:1000,scope:0)
        guard let t=Self(storage:ticket.storage) else{return false}
        return t.decision(now:1005,version:"0.20.0",path:p,scope:0,granted:true) == .restore &&
            t.decision(now:1005,version:"0.20.0",path:p,scope:0,granted:false) == .needsSystemPermission &&
            t.decision(now:1005,version:"0.19.0",path:p,scope:0,granted:true) == .discard &&
            t.decision(now:1005,version:"0.20.0",path:p,scope:1,granted:true) == .discard &&
            t.decision(now:1005,version:"0.20.0",path:"/tmp/Other.app",scope:0,granted:true) == .discard &&
            t.decision(now:1900,version:"0.20.0",path:p,scope:0,granted:true) == .discard &&
            t.decision(now:999,version:"0.20.0",path:p,scope:0,granted:true) == .discard &&
            Self(storage:nil)==nil
    }
}
struct GooseQueuePreview:Identifiable,Equatable {
    let id:UUID;let title:String;let detail:String;let isManual:Bool
}
struct GooseHistoryPreview:Identifiable,Equatable {
    let id:UUID;let date:Date;let title:String;let action:GooseAction
    var context:String;var searchTerms:[String];var result:String
}
final class CarriedMemeWindow:NSWindow {
    var beingCarried=false
    private(set) var userRequestedClose=false
    override func performClose(_ sender:Any?) {
        // Traffic light and Cmd-W go through performClose. Programmatic
        // closure (auto eviction, cleanup, hide, cancellation) uses close().
        userRequestedClose=true
        defer{userRequestedClose=false}
        super.performClose(sender)
    }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {
        beingCarried ? frameRect:super.constrainFrameRect(frameRect,to:screen)
    }
}
final class GoosePanel: NSPanel {
    override var canBecomeKey: Bool {false}
    override var canBecomeMain: Bool {false}
    var mouseHandler:((NSEvent)->Bool)?
    override func sendEvent(_ event:NSEvent) {
        if mouseHandler?(event)==true{return}
        super.sendEvent(event)
    }
}
@MainActor final class GooseApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let prefs=CommandLine.arguments.contains("--probe-v19-settings") ? UserDefaults(suiteName:"dev.foxonwave.goose.v19-fixture")! : CommandLine.arguments.contains("--probe-archive-continuation") ? UserDefaults(suiteName:"dev.foxonwave.goose.archive-fixture")! : CommandLine.arguments.contains("--probe-gacha-live") ? UserDefaults(suiteName:"dev.foxonwave.goose.gacha-live-fixture")! : UserDefaults.standard
    let observer=ScreenObserver()
    let synth=AVSpeechSynthesizer()
    var statusItem:NSStatusItem!
    var panel:GoosePanel!, bubble:GoosePanel!, memePanel:GoosePanel!
    let internetMemeView=InternetMemeView()
    let memeProvider=MemeProvider()
    var memeTask:Task<Void,Never>?
    var journey:MemeJourney?
    var memeUntil=0.0
    var memeWindows:[NSWindow]=[]
    var dismissalReaction=GooseDismissalReaction()
    var angerStart=0.0
    var carriedWindow:NSWindow?
    var gesture=GooseGesture()
    var reactionUntil=0.0
    var chaseMoving=false
    var pullAnchor:CGPoint?
    var pullBodyOrigin:CGPoint?
    var captureReadyAt=0.0
    var sleepUntil=0.0
    var nextNap=Date().timeIntervalSinceReferenceDate+Double.random(in:180...360)
    var lastHitPoint:CGPoint?
    var lastHitTime=0.0
    var nextTrackFade=0.0
    var isNapping:Bool {sleepUntil>0}
    var frameIntervals:[Double]=[]
    var fpsProbe=false
    var fleeUntil=0.0
    var mudPanic=GooseMudPanic()
    var edgeHide:GooseEdgeHide?
    var nextEdgeHide=Date().timeIntervalSinceReferenceDate+Double.random(in:100...240)
    var heartStart=0.0
    var fxPanel:GoosePanel!
    let fxView=GooseFXView()
    var contextThinking=false
    private var contextSelectionWatch:AnyCancellable?
    var thinkingStage=""
    var actionQueue=GooseActionQueue()
    var pendingActionsCount:Int {actionQueue.count}
    var manualPrankExpires=0.0
    var aiPreviouslyAvailable:Bool?
    var nextLiftGlance=0.0
    var liftedDirection:CGFloat?
    var lastLiftMouse=CGPoint.zero
    var lastLiftMotion=0.0
    var actionBusy:Bool {
        let now=Date().timeIntervalSinceReferenceDate
        return interactionMenuVisible || GooseUpdater.shared.isPresentingAlert || chatInProgress || activeTask != nil || journey != nil || pull != nil || chaseAt != nil || manualPrank || dragOffset != nil || layerTransition != nil || isNapping || mudPanic.busy || edgeHide != nil || honkRemaining>0 || honkUntil>now
    }
    var internetMemes=true
    var memeCategory="general computer use"
    let hotkey=GooseHotkey()
    var prankEnabled=false
    var dragOffset:CGPoint?
    var dragLast=CGPoint.zero
    var followHome:CGPoint?
    var returningHome=false
    var honkRemaining=0
    var nextPrank=Double.greatestFiniteMagnitude
    var lastMouse=NSEvent.mouseLocation
    var mouseIdleSince=Date().timeIntervalSinceReferenceDate
    var chaseAt:Double?
    var pull:PullPlan?
    var lastWarp:CGPoint?
    var manualPrank=false
    var layerMode=2
    var actualUnder=false
    var layerTransition:BurrowTransition?
    var dustPanel:GoosePanel!
    let dustView=DustView()
    var tracks:[MudTrack]=[]
    var wakeTrail=GooseWakeTrail()
    var wakePanel:GoosePanel?
    let wakeView=GooseWakeView()
    var mudEnabled=true
    var nextMud=Date().timeIntervalSinceReferenceDate+Double.random(in:10...30)
    var muddySteps=0
    var distanceSinceTrack:CGFloat=0
    var trackFlip=false
    var lastFootPlanted=[false,false]
    var honkEnabled=true
    var soundVolume=1.0
    var honkVolume=1.0
    var speechVolume=1.0
    var gooseColorIndex=0
    var rubberSize=GooseRubberSize.standard
    var rubberColorIndex=0
    var rubberCustomColor=RubberAppearance.defaultCustom
    var rubberPattern:RubberPattern = .none
    var rubberPatternColors=RubberAppearance.defaultPattern
    var rubberPatternCustomEnabled=false
    var effectiveRubberPatternColors:[UInt32] {
        if rubberPatternCustomEnabled || rubberColorIndex==Goose3DView.rubberColors.count {return rubberPatternColors}
        return RubberAppearance.presetPattern(base:Goose3DView.rubberColors[rubberColorIndex],pattern:rubberPattern)
    }
    var selectedHat:GooseHat = .none
    lazy var coinWallet=GooseWallet(prefs:prefs)
    lazy var gooseStatistics=GooseStatistics(prefs:prefs,recording:economyRuntimeEnabled)
    var statisticsSnapshot:GooseStatisticsSnapshot {gooseStatistics.snapshot}
    private var statisticsScreenSleeping=false
    private var statisticsSessionInactive=false
    var statisticsActive:Bool {economyRuntimeEnabled && !hidden && !statisticsScreenSleeping && !statisticsSessionInactive}
    func updateStatisticsClock() {
        guard economyRuntimeEnabled else{return}
        let visible=statisticsActive && panel?.isVisible == true
        // The selected hat is only counted when actually worn, never while
        // a try-on substitutes another hat or hats are switched off.
        let worn:Int?=visible && featureEnabled(.hats) && trialHat==nil &&
            coinWallet.owns(selectedHat) && goose.selectedHat==selectedHat && selectedHat != .none ? selectedHat.rawValue:nil
        gooseStatistics.clock(now:ProcessInfo.processInfo.systemUptime,visible:visible,sleeping:isNapping,wornHat:worn)
    }
    var coinBalance:Int {coinWallet.balance}
    var ownedHatIDs:[Int] {coinWallet.ownedHatIDs}
    var lastGachaHat:GooseHat? {coinWallet.lastGachaHat}
    func spinGacha()->GooseGachaReceipt? {featureEnabled(.hats) && featureEnabled(.gacha) ? coinWallet.spin():nil}
    var trialHat:GooseHat?
    private var trialDeadline:Double=0
    private var trialTask:Task<Void,Never>?
    var trialSeconds:Int {trialHat==nil ? 0:max(0,min(30,Int(ceil(trialDeadline-ProcessInfo.processInfo.systemUptime))))}
    var coinRewardAmount=0
    var coinRewardAt:Double=0
    var cursorCoinAwarded=false
    private var pendingBubbleCoinReward=false
    private var pendingBubbleCoinManual=false
    private var pendingBubbleStatisticsKind:GooseContentKind?
    var cursorRewardManual=false
    private var lastCoinTick:Double?
    private var economyRuntimeEnabled:Bool {!CommandLine.arguments.contains(where:{$0.hasPrefix("--")})}
    var gooseShadowQuality=4
    var gooseShadowStrength=1.0
    var customBody=GooseCustomBody()
    var lastLivingBodyStyle:Int {
        let raw=prefs.object(forKey:"lastLivingBodyStyle") as? Int ?? GooseBodyStyle.adult.rawValue
        if let style=GooseBodyStyle(rawValue:raw),!style.isRubber{return raw}
        return GooseBodyStyle.adult.rawValue
    }
    var gooseNameInput:String {prefs.string(forKey:"gooseName") ?? "Кряк"}
    var gooseName:String {
        let name=gooseNameInput.trimmingCharacters(in:.whitespacesAndNewlines)
        return name.isEmpty ? "Кряк":name
    }
    func setGooseName(_ value:String) {
        // Preserve an in-progress space/empty input while editing; the displayed
        // name independently falls back to Кряк for an empty value.
        prefs.set(String(value.prefix(40)),forKey:"gooseName")
    }
    var disabledFeatures:Set<GooseFeature> {
        Set((prefs.stringArray(forKey:"disabledGooseFeatures") ?? []).compactMap(GooseFeature.init(rawValue:)))
    }
    func featureEnabled(_ feature:GooseFeature)->Bool {!disabledFeatures.contains(feature)}
    func actionAllowed(_ action:GooseAction)->Bool {
        if action.requiresObservation && !featureEnabled(.observation){return false}
        if ["text","meme","gif","advice"].contains(action.family) && !featureEnabled(.jokes){return false}
        if action == .honk && !featureEnabled(.sounds){return false}
        if action == .steal && !featureEnabled(.cursorTheft){return false}
        if action == .aiNotice && !featureEnabled(.jokes) && !featureEnabled(.conversations){return false}
        return true
    }
    func setFeature(_ feature:GooseFeature,enabled:Bool){
        if feature == .hats {updateStatisticsClock()}
        var disabled=disabledFeatures
        if enabled {disabled.remove(feature)}else{disabled.insert(feature)}
        prefs.set(disabled.map(\.rawValue).sorted(),forKey:"disabledGooseFeatures")
        if !enabled {
            actionQueue.remove{!actionAllowed($0.action)}
            switch feature {
            case .observation:
                clearObservationPermissionPending();clearObservationUpdateContinuation()
                cancelContextProviderAction()
                observing=false;observer.stopTracking();GooseContextProviderStore.shared.resetToLocal()
                statusItem?.button?.title="🪿";lastStatus="Наблюдение выключено"
            case .jokes:
                generation+=1;activeTask?.cancel();activeTask=nil;contextThinking=false;goose.thinking=false
                if panel != nil {cancelDelivery();bubble?.orderOut(nil)}
                pendingBubbleCoinReward=false;pendingBubbleStatisticsKind=nil
            case .cursorTheft:prankEnabled=false;releaseCursor()
            case .conversations:closeGooseChat()
            case .sounds:
                honkPlayer?.stop();idleMusicPlayer?.stop();idleMusicPlayer=nil;honkRemaining=0;honkUntil=0;goose.honk=0
                if synth.isSpeaking{synth.stopSpeaking(at:.immediate)}
            case .hats:cancelHatTrial();goose.setHat(.none)
            case .gacha:break
            }
        } else {
            if feature == .cursorTheft {prankEnabled=hotkey.registered && (prefs.object(forKey:"prankEnabled") as? Bool ?? true)}
            if feature == .hats {goose.setHat(selectedHat)}
            if feature == .jokes {resetContentTimers(now:Date().timeIntervalSinceReferenceDate)}
        }
        closeInteractionMenu()
    }
    func applyGraphicsPreset(_ index:Int){
        guard GooseGraphicsPreset.all.indices.contains(index) else{return}
        let preset=GooseGraphicsPreset.all[index]
        setShadowQuality(preset.shadow);setGooseAntialias(preset.antialias);setGooseRenderResolution(preset.resolution)
    }
    func setShadowQuality(_ value:Int){gooseShadowQuality=max(0,min(4,value));prefs.set(gooseShadowQuality,forKey:"gooseShadowQuality");goose.configureShadow(quality:gooseShadowQuality,strength:gooseShadowStrength)}
    func setShadowStrength(_ value:Double){gooseShadowStrength=value.isFinite ? max(0,min(1,value)):1;prefs.set(gooseShadowStrength,forKey:"gooseShadowStrength");goose.configureShadow(quality:gooseShadowQuality,strength:gooseShadowStrength)}
    var gooseOutline=0
    var gooseOutlineColor:UInt32=0xffffff
    var gooseAntialias=1
    var gooseRenderResolution=100
    var settingsTheme=0
    var settingsIllustrated=true
    var nextIdleRoutine=Double.greatestFiniteMagnitude
    var wakeIdlePending=false
    var idleRoutineStart:Double=0
    var idleRoutineDuration:Double=4
    var idleMusicPlayer:AVAudioPlayer?
    var idleMusicStarted=false
    var activeIdleRoutine:Int?
    var lastIdleRoutine:Int?
    var lastSettingsTip:Int?
    var honkBaseVolume:Float=0.26
    var honkPlayer:AVAudioPlayer?
    var honkStart=0.0
    var honkUntil=0.0
    var nextHonk=Date().timeIntervalSinceReferenceDate+Double.random(in:18...40)
    var randomRemarksEnabled=true
    var autoAdviceEnabled=true
    var adviceFrequency:GooseFrequency = .quiet
    var nextAdviceAt=0.0
    var sarcasmLevel=3
    var activityLevel=2,attentionLevel=3,frequencyMode=0
    var temperament:GooseTemperament {GooseTemperament(activityLevel)}
    var gifFrequency:GooseFrequency = .moderate
    var autoGIFEnabled=true
    var nextGIFAt=0.0
    // 0 balanced, 1 jokes, 2 still memes, 3 GIF, 4 advice. Character
    // priority is independent of each saved manual frequency.
    var contentPriority=0 // legacy preference migrated to four independent values
    var contentPriorities=[2,2,2,2]
    static func independentPriorityFrequency(base:GooseFrequency,manual:GooseFrequency,mode:Int,priority:Int)->GooseFrequency {
        guard mode==0 else{return manual}
        return GooseFrequency(rawValue:max(0,min(5,base.rawValue+2-max(0,min(4,priority))))) ?? base
    }
    static func prioritizedFrequency(base:GooseFrequency,manual:GooseFrequency,mode:Int,priority:Int,family:Int)->GooseFrequency {
        guard mode==0 else{return manual}
        guard (1...4).contains(priority) else{return base}
        // A favored family is one tier faster; at the fastest tier the
        // others are one tier slower, so preference always has an effect.
        let adjusted=family==priority ? max(0,base.rawValue-1):(base == .chaos ? 1:base.rawValue)
        return GooseFrequency(rawValue:adjusted) ?? base
    }
    func effectiveFrequency(_ manual:GooseFrequency,family:Int)->GooseFrequency {
        Self.independentPriorityFrequency(base:temperament.frequency,manual:manual,mode:frequencyMode,priority:contentPriorities.indices.contains(family-1) ? contentPriorities[family-1]:2)
    }
    var effectiveTextFrequency:GooseFrequency {effectiveFrequency(textFrequency,family:1)}
    var effectiveMemeFrequency:GooseFrequency {effectiveFrequency(memeFrequency,family:2)}
    var effectiveGIFFrequency:GooseFrequency {effectiveFrequency(gifFrequency,family:3)}
    var effectiveAdviceFrequency:GooseFrequency {effectiveFrequency(adviceFrequency,family:4)}
    var mudInterval:ClosedRange<Double> {frequencyMode==0 ? temperament.muddyInterval:48...100}
    var contextProbability:Double {GooseTemperament.contextProbability(attentionLevel)}
    func resetContentTimers(now:Double) {
        nextTextAt=effectiveTextFrequency.next(after:now)
        nextAutoMeme=effectiveMemeFrequency.next(after:now)
        nextGIFAt=effectiveGIFFrequency.next(after:now)
        nextAdviceAt=effectiveAdviceFrequency.next(after:now)
    }
    func resetAutoContentQueue(){actionQueue.remove{!$0.manual && ["text","meme","gif","advice"].contains($0.action.family)}}
    var gooseRole=""
    func setGooseRole(_ value:String){gooseRole=String(value.prefix(1500));prefs.set(gooseRole,forKey:"gooseRole")}
    // 0 random, 1 context only, 2 both. Disabling observation always enforces random.
    var jokeContentMode=2, memeContentMode=2, gifContentMode=2, adviceContentMode=2
    var chatInProgress=false
    var chatQuackActive=false
    var lastChatPose:GooseChatPose = .none
    var nextChatQuack=Double.greatestFiniteMagnitude
    var historyPreview:[GooseHistoryPreview]=[]
    var currentHistoryID:UUID?
    var queuePreview:[GooseQueuePreview] {
        actionQueue.entries.map{GooseQueuePreview(id:$0.id,title:$0.action.title,detail:$0.action.requiresObservation ? "По контексту":"Без анализа экрана",isManual:$0.manual)}
    }
    func recordAction(_ entry:GooseActionQueue.Entry) {
        currentHistoryID=entry.id
        historyPreview.insert(.init(id:entry.id,date:Date(),title:entry.action.title,action:entry.action,context:"",searchTerms:[],result:"Выполняется"),at:0)
        if historyPreview.count>100 {historyPreview.removeLast(historyPreview.count-100)}
    }
    func recordResult(_ result:String,context:String?=nil,terms:[String]?=nil) {
        guard let id=currentHistoryID,let i=historyPreview.firstIndex(where:{$0.id==id}) else{return}
        historyPreview[i].result=String(result.prefix(180))
        if let context,historyPreview[i].action.requiresObservation {historyPreview[i].context=String(context.prefix(120))}
        if let terms,historyPreview[i].action.requiresInternet {historyPreview[i].searchTerms=Array(terms.prefix(8))}
    }
    @objc func clearActionHistory(){historyPreview.removeAll();currentHistoryID=nil}
    static func actionMode(_ saved:Int,observing:Bool)->Int {observing ? (saved==0 ? 0:saved==1 ? 1:2):0}
    static func choosesContext(_ mode:Int,observing:Bool,roll:Double,attention:Int=3)->Bool {
        let effective=actionMode(mode,observing:observing)
        return effective==1 || (effective==2 && roll<GooseTemperament.contextProbability(attention))
    }
    var autoMemesEnabled=true
    var nextAutoMeme=0.0
    var forceMudUntil=0.0
    var lastRandomLine=""
    let baseGooseSize=CGSize(width:194,height:156)
    let movementSlack:CGFloat=50
    var windowPad:CGFloat {movementSlack+Goose3DView.safeRenderMargin(for:petSize)}
    var petSize:CGSize {CGSize(width:baseGooseSize.width*sizeFactor,height:baseGooseSize.height*sizeFactor)}
    let petCanvas=NSView()
    var lastBubblePlacement=0.0
    var autoUnder=false
    var nextLayer=Date().timeIntervalSinceReferenceDate+20
    var goose=Goose3DView(), speechView=SpeechBubbleView()
    var animation:Timer?, checkTimer:Timer?
    var activeTask:Task<Void,Never>?
    var activeStarted=0.0
    var observationScope=0 // 0: active window, 1: active display
    var observing=false // Explicit consent each launch except a short, one-use pending permission continuation.
    private var pendingObservationConsent:PendingObservationConsent?
    var observationPermissionPending:Bool {pendingObservationConsent != nil}
    private var ordinaryLaunch:Bool {!CommandLine.arguments.dropFirst().contains(where:{$0.hasPrefix("--")})}
    var generation=0
    var hidden=false
    var follow=false
    var sound=false
    var spicy=true
    var textFrequency:GooseFrequency = .moderate
    var memeFrequency:GooseFrequency = .moderate
    var nextTextAt=0.0
    var walkingSpeed:CGFloat=0
    var bodyStyle:GooseBodyStyle = .adult
    var sizeFactor:CGFloat=1
    var position=CGPoint.zero, goal=CGPoint.zero
    var lastTime=Date().timeIntervalSinceReferenceDate
    var nextMove=Date().timeIntervalSinceReferenceDate
    var nextBlink=Date().timeIntervalSinceReferenceDate+3
    var blinkUntil=0.0
    var bubbleUntil=0.0
    var lastRemarkTime=0.0
    var lastContextHash:Int?
    var lastSource="Нет генерации"
    var lastStatus="Наблюдение выключено"
    var lastContext:ScreenContext? // never persisted, cleared on pause and each new observation
    let demoContext=ScreenContext(app:"Browser",title:"Pizza delivery",text:"Pizza menu, delivery, cart")
    func applicationDidFinishLaunching(_ n:Notification) {
        NSApp.setActivationPolicy(.accessory)
        let freshInstall=prefs.object(forKey:"behaviorVersion")==nil && prefs.object(forKey:"gooseBodyStyle")==nil
        observationScope=prefs.integer(forKey:"observationScope")==1 ? 1:0
        sound=prefs.bool(forKey:"voice"); spicy=prefs.object(forKey:"spicy") as? Bool ?? true
        textFrequency=GooseFrequency(rawValue:prefs.object(forKey:"textFrequency") as? Int ?? 2) ?? .moderate
        memeFrequency=GooseFrequency(rawValue:prefs.object(forKey:"memeFrequency") as? Int ?? 2) ?? .moderate
        adviceFrequency=GooseFrequency(rawValue:prefs.object(forKey:"adviceFrequency") as? Int ?? 4) ?? .quiet
        gifFrequency=GooseFrequency(rawValue:prefs.object(forKey:"gifFrequency") as? Int ?? memeFrequency.rawValue) ?? .moderate
        activityLevel=max(0,min(5,prefs.object(forKey:"activityLevel") as? Int ?? 2))
        attentionLevel=max(0,min(5,prefs.object(forKey:"attentionLevel") as? Int ?? 3))
        // Preserve old independently configured timers on upgrade.
        frequencyMode=prefs.object(forKey:"frequencyMode") as? Int ?? (prefs.object(forKey:"textFrequency") != nil || prefs.object(forKey:"memeFrequency") != nil || prefs.object(forKey:"adviceFrequency") != nil ? 1:0)
        frequencyMode=frequencyMode==1 ? 1:0
        contentPriority=max(0,min(4,prefs.integer(forKey:"contentPriority")))
        if let saved=prefs.array(forKey:"contentPriorities") as? [Int],saved.count==4 {contentPriorities=saved.map{max(0,min(4,$0))}}
        else if (1...4).contains(contentPriority){contentPriorities[contentPriority-1]=3}
        gooseColorIndex=Self.migratedPlumageIndex(prefs.integer(forKey:"gooseColorIndex"),version:prefs.integer(forKey:"plumagePaletteVersion"))
        rubberSize=GooseRubberSize.clamp(prefs.object(forKey:"gooseRubberSize") as? Int ?? GooseRubberSize.standard)
        rubberColorIndex=max(0,min(Goose3DView.rubberColors.count,prefs.integer(forKey:"rubberColorIndex")))
        rubberCustomColor=RubberAppearance.clampedHex(UInt32(clamping:prefs.object(forKey:"rubberCustomColor") as? Int ?? Int(RubberAppearance.defaultCustom)))
        rubberPattern=RubberPattern(rawValue:prefs.integer(forKey:"rubberPattern")) ?? .none
        if let saved=prefs.array(forKey:"rubberPatternColors") as? [Int],saved.count==3 {rubberPatternColors=saved.map{RubberAppearance.clampedHex(UInt32(clamping:$0))}}
        rubberPatternCustomEnabled=prefs.object(forKey:"rubberPatternCustomEnabled") as? Bool ?? (prefs.object(forKey:"rubberPatternColors") != nil)
        selectedHat=coinWallet.equipped
        if economyRuntimeEnabled {lastCoinTick=ProcessInfo.processInfo.systemUptime}
        if prefs.integer(forKey:"plumagePaletteVersion")<2 && !CommandLine.arguments.contains(where:{$0.hasPrefix("--")}){
            prefs.set(gooseColorIndex,forKey:"gooseColorIndex");prefs.set(2,forKey:"plumagePaletteVersion")
        }
        gooseShadowQuality=max(0,min(4,prefs.object(forKey:"gooseShadowQuality") as? Int ?? 4))
        gooseShadowStrength=Self.clampSoundVolume(prefs.object(forKey:"gooseShadowStrength") as? Double ?? 1)
        if let data=prefs.data(forKey:"gooseCustomBody"),let profile=try? JSONDecoder().decode(GooseCustomBody.self,from:data){customBody=profile.clamped}
        gooseOutline=Self.clampedOutline(prefs.integer(forKey:"gooseOutline"))
        gooseOutlineColor=UInt32(clamping:prefs.object(forKey:"gooseOutlineColor") as? Int ?? 0xffffff) & 0xffffff
        gooseAntialias=Self.clampedAntialias(prefs.object(forKey:"gooseAntialias") as? Int ?? 1)
        gooseRenderResolution=Self.clampedRenderResolution(prefs.object(forKey:"gooseRenderResolution") as? Int ?? 100)
        settingsTheme=max(0,min(2,prefs.integer(forKey:"settingsTheme")))
        settingsIllustrated=prefs.object(forKey:"settingsIllustrated") as? Bool ?? true
        sarcasmLevel=max(0,min(5,prefs.object(forKey:"sarcasmLevel") as? Int ?? (spicy ? 3:1)))
        GooseAIBackend.migratePreferences(prefs)
        gooseRole=String((prefs.string(forKey:"gooseRole") ?? "").prefix(1500))
        jokeContentMode=prefs.integer(forKey:"jokeContentMode")==1 ? 1:2
        memeContentMode=prefs.integer(forKey:"memeContentMode")==1 ? 1:2
        gifContentMode=(prefs.object(forKey:"gifContentMode") as? Int ?? memeContentMode)==1 ? 1:2
        adviceContentMode=max(0,min(2,prefs.object(forKey:"adviceContentMode") as? Int ?? 2))
        autoAdviceEnabled=prefs.object(forKey:"autoAdviceEnabled") as? Bool ?? true
        bodyStyle=GooseBodyStyle.migrated(prefs.object(forKey:"gooseBodyStyle") as? Int,legacy:prefs.double(forKey:"size"))
        sizeFactor=bodyStyle.isRubber ? GooseRubberSize.factor(rubberSize):bodyStyle == .custom ? customBody.factor:bodyStyle.factor
        if !bodyStyle.isRubber && ordinaryLaunch {prefs.set(bodyStyle.rawValue,forKey:"lastLivingBodyStyle")}
        follow=prefs.bool(forKey:"follow")
        internetMemes=prefs.object(forKey:"internetMemes") as? Bool ?? true
        if prefs.integer(forKey:"behaviorVersion")<3 {
            layerMode=2
            if !CommandLine.arguments.contains(where:{$0.hasPrefix("--")}) {
                prefs.set(2,forKey:"layerMode");prefs.set(3,forKey:"behaviorVersion")
            }
        } else {layerMode=max(0,min(2,prefs.object(forKey:"layerMode") as? Int ?? 2))}
        mudEnabled=prefs.object(forKey:"mudEnabled") as? Bool ?? true
        honkEnabled=prefs.object(forKey:"honkEnabled") as? Bool ?? true
        soundVolume=Self.clampSoundVolume(prefs.object(forKey:"soundVolume") as? Double ?? 1.0)
        honkVolume=Self.clampSoundVolume(prefs.object(forKey:"honkVolume") as? Double ?? 1.0)
        speechVolume=Self.clampSoundVolume(prefs.object(forKey:"speechVolume") as? Double ?? 1.0)
        randomRemarksEnabled=prefs.object(forKey:"randomRemarksEnabled") as? Bool ?? true
        autoMemesEnabled=prefs.object(forKey:"autoMemesEnabled") as? Bool ?? true
        autoGIFEnabled=prefs.object(forKey:"autoGIFEnabled") as? Bool ?? autoMemesEnabled
        let scheduleStart=Date().timeIntervalSinceReferenceDate
        resetContentTimers(now:scheduleStart)
        nextNap=scheduleStart+Double.random(in:temperament.sleepInterval)
        nextMove=scheduleStart+Double.random(in:temperament.movementInterval)
        nextMud=scheduleStart+Double.random(in:mudInterval)
        nextIdleRoutine=scheduleStart+Double.random(in:Self.idleRoutineInterval(level:activityLevel))
        _=hotkey.register()
        prankEnabled=featureEnabled(.cursorTheft) && hotkey.registered && (prefs.object(forKey:"prankEnabled") as? Bool ?? true) && !CommandLine.arguments.contains(where:{$0.hasPrefix("--")})
        if prankEnabled {nextPrank=scheduleStart+Double.random(in:temperament.prankInterval)}
        setupMenu()
        setupWindows()
        updateStatisticsClock()
        goose.setPlumage(index:gooseColorIndex)
        applyRubberAppearance()
        goose.setCustomBody(customBody)
        goose.setRubberSize(rubberSize)
        goose.setBodyStyle(bodyStyle)
        goose.setHat(featureEnabled(.hats) ? selectedHat:.none)
        applyGooseRendering()
        goose.configureShadow(quality:gooseShadowQuality,strength:gooseShadowStrength)
        contextSelectionWatch=GooseContextProviderStore.shared.$selectedID.dropFirst().removeDuplicates().sink { [weak self] _ in
            self?.cancelContextProviderAction()
        }
        if !CommandLine.arguments.contains(where:{$0.hasPrefix("--")}) {
            GooseUpdater.shared.beforeAlert = { [weak self] in self?.closeInteractionMenu();self?.releaseCursor() }
            GooseUpdater.shared.beforeInstall = { [weak self] version,destination in self?.prepareObservationForUpdate(version:version,path:destination.standardizedFileURL.path) }
            GooseUpdater.shared.installFailed = { [weak self] in self?.clearObservationUpdateContinuation() }
            GooseUpdater.shared.start()
        }
        aiPreviouslyAvailable=SystemLanguageModel.default.isAvailable
        lastRemarkTime=Date().timeIntervalSinceReferenceDate
        animation=Timer.scheduledTimer(withTimeInterval:1/60,repeats:true){[weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        checkTimer=Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(screenSleep(_:)),name:NSWorkspace.screensDidSleepNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(screenSleep(_:)),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(screenResume(_:)),name:NSWorkspace.screensDidWakeNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(screenResume(_:)),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        // All panels, menu and timer infrastructure are ready before restoring
        // the single pending consent after macOS's permission-triggered relaunch.
        if restoreObservationPermission(){clearObservationUpdateContinuation();_ = GooseOnboardingController.shared.resumeIfNeeded(for:self);return}
        if restoreObservationAfterUpdate(){_ = GooseOnboardingController.shared.resumeIfNeeded(for:self);return}
        if ordinaryLaunch {
            if GooseOnboardingController.shared.resumeIfNeeded(for:self){return}
            if freshInstall {GooseOnboardingController.shared.offerFirstRun(for:self);return}
        }
        if CommandLine.arguments.contains("--demo") { show(GooseBrain.fallback(demoContext,meme:true,spicy:true),duration:12) }
        else if aiPreviouslyAvailable==false {
            showLocal(GooseRemark(text:"Га! Я тут теперь живу. Правая кнопка мыши на гусе подозрительно полезна… Apple Intelligence пока недоступна.",meme:false,source:"AI недоступна"),duration:12)
        } else { show(GooseRemark(text:"Га! Я тут теперь живу. Говорят, правая кнопка мыши на гусе творит чудеса... но я ничего не обещаю.",meme:false,source:"Приветствие"),duration:8) }
    }
    func makePanel(rect:CGRect)->GoosePanel {
        let p=GoosePanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isOpaque=false;p.backgroundColor = .clear;p.hasShadow=false
        p.level = .floating
        p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        p.ignoresMouseEvents=true;p.hidesOnDeactivate=false;p.isReleasedWhenClosed=false
        return p
    }
    func setupWindows() {
        let frame=NSScreen.main?.visibleFrame ?? CGRect(x:0,y:0,width:1440,height:900)
        position=P(frame.maxX-250,frame.minY+90);goal=position
        let size=petSize
        panel=makePanel(rect:CGRect(x:position.x-windowPad,y:position.y-windowPad,width:size.width+windowPad*2,height:size.height+windowPad*2))
        petCanvas.frame=CGRect(origin:.zero,size:panel.frame.size);petCanvas.wantsLayer=true
        petCanvas.layer?.backgroundColor=NSColor.clear.cgColor;petCanvas.layer?.isOpaque=false
        goose.configureSafeCanvas(logicalFrame:CGRect(x:windowPad,y:windowPad,width:size.width,height:size.height))
        petCanvas.addSubview(goose);panel.contentView=petCanvas;panel.orderFrontRegardless()
        panel.mouseHandler={[weak self] event in self?.handleGooseDrag(event) ?? false}
        bubble=makePanel(rect:CGRect(x:0,y:0,width:200,height:80));speechView.frame=CGRect(origin:.zero,size:bubble.frame.size);bubble.contentView=speechView
        bubble.level = NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
        memePanel=makePanel(rect:CGRect(x:0,y:0,width:315,height:270))
        memePanel.contentView=internetMemeView
        memePanel.level = NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
        setupExtraEffects();setLayerNow(under:layerMode==1)
        nextLayer=Date().timeIntervalSinceReferenceDate+Double.random(in:21...33)
    }
    func setupMenu() {
        statusItem=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        statusItem.button?.title="🪿"
        statusItem.button?.toolTip="Yet Another Goose"
        let m=NSMenu();m.delegate=self;statusItem.menu=m;rebuildMenu(m)
    }
    func item(_ title:String,_ action:Selector?=nil,state:Bool?=nil,enabled:Bool=true,tag:Int=0)->NSMenuItem {
        let i=NSMenuItem(title:title,action:action,keyEquivalent:"")
        i.target=self;i.tag=tag;i.isEnabled=enabled
        if let state { i.state=state ? .on : .off }
        return i
    }
    func menuWillOpen(_ menu:NSMenu) {rebuildMenu(menu)}
    func rebuildMenu(_ m:NSMenu) {
        m.autoenablesItems=false;m.removeAllItems()
        func add(_ title:String,_ action:Selector, _ icon:String, enabled:Bool=true) {
            let i=item(title,action,enabled:enabled)
            i.image=NSImage(systemSymbolName:icon,accessibilityDescription:nil)
            m.addItem(i)
        }
        add("Открыть настройки…",#selector(openSettings),"gearshape")
        if featureEnabled(.hats) {add("Шапки (\(coinBalance.formatted()))",#selector(openHatShop),"theatermasks")}
        if featureEnabled(.conversations) {add("Поговорить с гусем…",#selector(openGooseChat),"bubble.left.and.bubble.right")}
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
        add("Проверить обновления (\(version))",#selector(checkUpdatesNow),"arrow.triangle.2.circlepath")
        m.addItem(.separator())
        add("Убрать мусор",#selector(dismissMeme),"trash",enabled:!memeWindows.isEmpty || journey != nil || memePanel?.isVisible==true)
        add("Очистить очередь действий",#selector(clearActionQueue),"list.bullet",enabled:pendingActionsCount>0)
        m.addItem(.separator())
        add(hidden ? "Показать гуся" : "Спрятать гуся",#selector(toggleHidden),hidden ? "eye":"eye.slash")
        let exitItem=item("Выйти",#selector(quit));exitItem.keyEquivalent="g";exitItem.keyEquivalentModifierMask=[.command];m.addItem(exitItem)
    }
    private func clearObservationUpdateContinuation(){
        if ordinaryLaunch {prefs.removeObject(forKey:ObservationUpdateContinuation.key);prefs.synchronize()}
    }
    private func prepareObservationForUpdate(version:String,path:String){
        clearObservationUpdateContinuation()
        guard ordinaryLaunch,observing,!hidden,CGPreflightScreenCaptureAccess(),GooseUpdateVersion(version) != nil else{return}
        let ticket=ObservationUpdateContinuation(version:version,path:path,issuedAt:Date().timeIntervalSinceReferenceDate,scope:observationScope)
        prefs.set(ticket.storage,forKey:ObservationUpdateContinuation.key);prefs.synchronize()
    }
    @discardableResult private func restoreObservationAfterUpdate()->Bool{
        guard ordinaryLaunch,featureEnabled(.observation) else{return false}
        let ticket=ObservationUpdateContinuation(storage:prefs.dictionary(forKey:ObservationUpdateContinuation.key))
        clearObservationUpdateContinuation() // consume before any action, even if invalid
        guard let ticket,let version=Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else{return false}
        switch ticket.decision(now:Date().timeIntervalSinceReferenceDate,version:version,path:Bundle.main.bundleURL.standardizedFileURL.path,scope:observationScope,granted:CGPreflightScreenCaptureAccess()) {
        case .discard:return false
        case .restore:
            // The same approved local scope resumes; external context remains
            // session-only and must be separately selected again.
            return activateObservation(reopenSettings:false)
        case .needsSystemPermission:
            lastStatus="macOS отозвала доступ после обновления. Включи наблюдение повторно и подтверди запись экрана. До этого снимков нет."
            openObservationSettings()
            showLocal(GooseRemark(text:"Га! После обновления macOS снова просит разрешение записи экрана. Я открыл настройки; пока ничего не снимаю.",meme:false,source:"Доступ после обновления"),duration:12)
            return true
        }
    }
    private func clearObservationPermissionPending() {
        pendingObservationConsent=nil
        // Keep the owner's pending grant untouched during synthetic probes.
        if ordinaryLaunch {
            prefs.removeObject(forKey:PendingObservationConsent.key)
            prefs.synchronize()
        }
    }
    private func setObservationPermissionPending(now:TimeInterval) {
        let ticket=PendingObservationConsent(at:now,scope:observationScope)
        pendingObservationConsent=ticket
        if ordinaryLaunch {
            // Write BEFORE invoking the system prompt: macOS can terminate
            // and relaunch the application directly from that flow.
            prefs.set(ticket.storage,forKey:PendingObservationConsent.key)
            prefs.synchronize()
        }
        lastStatus="Ожидаю разрешение записи экрана · до 15 минут"
    }
    @discardableResult private func restoreObservationPermission()->Bool {
        guard ordinaryLaunch,featureEnabled(.observation) else{clearObservationPermissionPending();return false}
        guard let stored=PendingObservationConsent(storage:prefs.dictionary(forKey:PendingObservationConsent.key)) else{
            clearObservationPermissionPending();return false
        }
        pendingObservationConsent=stored
        let now=Date().timeIntervalSinceReferenceDate
        if pollObservationPermission(now:now){return true}
        guard observationPermissionPending else{return false}
        lastStatus="Ожидаю разрешение записи экрана · до 15 минут"
        return true
    }
    /// Polls only the documented permission preflight, never screenshots.
    /// Both the OS permission and matching unexpired explicit consent must
    /// be present before the observation subsystem can be started.
    @discardableResult private func pollObservationPermission(now:TimeInterval)->Bool {
        guard let ticket=pendingObservationConsent else{return false}
        if hidden || observing {
            clearObservationPermissionPending();return false
        }
        let outcome=ticket.decision(now:now,scope:observationScope,granted:CGPreflightScreenCaptureAccess())
        switch outcome {
        case .waiting: return false
        case .discard:
            clearObservationPermissionPending()
            lastStatus="Запрос разрешения истёк или изменена область наблюдения"
            return false
        case .enable:
            return activateObservation(reopenSettings:true)
        }
    }
    @discardableResult private func activateObservation(reopenSettings:Bool)->Bool {
        guard featureEnabled(.observation),!observing,!hidden,CGPreflightScreenCaptureAccess() else{return false}
        // Consume the ticket before enabling; no automatic observation on
        // subsequent ordinary launches, even when macOS access remains granted.
        clearObservationPermissionPending()
        if !reopenSettings {NSApp.deactivate()}
        observing=true;observer.startTracking();generation+=1
        statusItem.button?.title="🪿●";lastStatus="Наблюдение включено · локально"
        lastRemarkTime=Date().timeIntervalSinceReferenceDate
        resetContentTimers(now:lastRemarkTime)
        if reopenSettings {openObservationSettings()}
        show(GooseRemark(text:observationScope==0 ? "Теперь я смотрю активное окно. Га!" : "Теперь я смотрю весь активный экран. Га!",meme:false,source:"Локальное наблюдение"),duration:6)
        return true
    }
    @objc func toggleObserve() {
        guard featureEnabled(.observation) else{return}
        clearObservationUpdateContinuation()
        if observing {pause(reason:"Наблюдение на паузе");return}
        if observationPermissionPending {
            clearObservationPermissionPending()
            lastStatus="Запрос разрешения отменён · наблюдение выключено"
            return
        }
        let alert=NSAlert()
        alert.messageText=observationScope==0 ? "Разрешить гусю смотреть активное окно?" : "Разрешить гусю смотреть весь активный экран?"
        alert.informativeText="Гусь делает отдельный снимок "+(observationScope==0 ? "только активного окна": "всего активного экрана, за исключением доступных для исключения приватных и системных окон")+" с указанной частотой, распознаёт текст на устройстве и передаёт обезличенный фрагмент локальной модели Apple Intelligence. Снимки и исходный текст не записываются на диск и не отправляются в сеть. Для медиа отправляются только общие заранее разрешённые слова поиска; история действий хранится в памяти до выхода. Обычные приложения и браузеры, включая страницы входа, доступны. Системные настройки, экран блокировки и системная авторизация исключаются; чувствительные поля, похожие на пароли и ключи, вырезаются перед обработкой, но фильтр не идеален. Можно остановить наблюдение из меню в любой момент."
        alert.addButton(withTitle:"Разрешить");alert.addButton(withTitle:"Отмена")
        NSApp.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertFirstButtonReturn else{clearObservationPermissionPending();return}
        if CGPreflightScreenCaptureAccess() {activateObservation(reopenSettings:false);return}
        setObservationPermissionPending(now:Date().timeIntervalSinceReferenceDate)
        // CGRequest can return false while System Settings still needs
        // approval/relaunch. Its result cannot distinguish that from denial.
        // Never retry the prompt automatically; only preflight while pending.
        _ = CGRequestScreenCaptureAccess()
        if pollObservationPermission(now:Date().timeIntervalSinceReferenceDate){return}
        guard observationPermissionPending else{return}
        show(GooseRemark(text:"Дай доступ в Настройки → Конфиденциальность → Запись экрана. Если macOS попросит перезапуск, согласись: я продолжу настройку автоматически. Пока я не делаю снимки.",meme:false,source:"Ожидаю разрешение"),duration:12)
    }
    @objc func setObservationScope(_ sender:NSMenuItem){
        let scope=sender.tag==1 ? 1:0
        guard observationScope != scope else{return}
        if scope==1 {
            let alert=NSAlert();alert.messageText="Смотреть весь экран?"
            alert.informativeText="Гусь будет анализировать все видимые приложения на текущем экране, а не только активное окно. Собственные и распознанные приватные/системные окна исключаются. Содержимое остаётся на Mac, OCR скрывает чувствительные строки, но автоматический фильтр не гарантирует полной приватности. Для конфиденциальной работы отключай наблюдение."
            alert.addButton(withTitle:"Разрешить");alert.addButton(withTitle:"Оставить активное окно")
            NSApp.activate(ignoringOtherApps:true)
            guard alert.runModal() == .alertFirstButtonReturn else{return}
        }
        // Changing the approved scope invalidates any pending permission
        // continuation; enabling the new scope requires a fresh request.
        clearObservationPermissionPending()
        clearObservationUpdateContinuation()
        GooseContextProviderStore.shared.resetToLocal()
        generation+=1;activeTask?.cancel();activeTask=nil;contextThinking=false;goose.thinking=false
        actionQueue.remove{ $0.action.requiresObservation }
        lastContextHash=nil;lastContext=nil
        observationScope=scope;prefs.set(scope,forKey:"observationScope")
        lastStatus=observing ? (scope==0 ? "Активное окно · локально":"Весь экран · локально") : "Наблюдение выключено"
    }
    @objc func screenSleep(_ note:Notification) {
        updateStatisticsClock()
        if note.name == NSWorkspace.screensDidSleepNotification {statisticsScreenSleeping=true}
        if note.name == NSWorkspace.sessionDidResignActiveNotification {statisticsSessionInactive=true}
        gooseStatistics.suspend()
        prankEnabled=false;pause(reason:"Пауза: экран спит или сеанс неактивен");clearTracks();honkPlayer?.stop()
    }
    @objc func screenResume(_ note:Notification) {
        if note.name == NSWorkspace.screensDidWakeNotification {statisticsScreenSleeping=false}
        if note.name == NSWorkspace.sessionDidBecomeActiveNotification {statisticsSessionInactive=false}
        gooseStatistics.suspend()
    }
    func pause(reason:String,preserveUpdateContinuation:Bool=false) {
        if !preserveUpdateContinuation {clearObservationUpdateContinuation()}
        GooseContextProviderStore.shared.resetToLocal()
        clearObservationPermissionPending()
        closeInteractionMenu();closeGooseChat();if activeTask != nil || journey != nil {recordResult("Приостановлено")}
        actionQueue.clear();observing=false;observer.stopTracking();generation+=1;activeTask?.cancel();activeTask=nil;contextThinking=false;goose.thinking=false
        cancelDelivery();releaseCursor();endDrag();wakeNap();cancelIdleRoutine();honkRemaining=0
        mudPanic.stop(now:Date().timeIntervalSinceReferenceDate)
        cancelEdgeHide(now:Date().timeIntervalSinceReferenceDate,restore:true)
        lastContext=nil;lastContextHash=nil;lastStatus=reason
        statusItem.button?.title="🪿";bubble.orderOut(nil);bubbleUntil=0;pendingBubbleStatisticsKind=nil;pendingBubbleCoinReward=false;goose.carrying=false
        if synth.isSpeaking {synth.stopSpeaking(at:.immediate)}
    }
    func enqueue(_ action:GooseAction,manual:Bool=true) {
        guard actionAllowed(action) else{return}
        if manual {
            cancelIdleRoutine()
            edgeHide?.requestReturn(now:Date().timeIntervalSinceReferenceDate)
        }
        actionQueue.push(action,manual:manual)
    }
    func cancelContextProviderAction(){
        actionQueue.remove{!$0.manual && $0.action.requiresObservation}
        if contextThinking && activeTask != nil {
            generation+=1;activeTask?.cancel();activeTask=nil;contextThinking=false;thinkingStage="";goose.thinking=false
            recordResult("Провайдер контекста изменён")
        }
        lastContextHash=nil;lastContext=nil
    }
    @objc func clearActionQueue(){actionQueue.clear()}
    @objc func checkUpdatesNow(){GooseUpdater.shared.checkNow()}
    @objc func enqueueRandomTip(){enqueue(.randomTip)}
    @objc func toggleAutoAdvice(){autoAdviceEnabled.toggle();prefs.set(autoAdviceEnabled,forKey:"autoAdviceEnabled");nextAdviceAt=effectiveAdviceFrequency.next(after:Date().timeIntervalSinceReferenceDate)}
    @objc func setAdviceFrequency(_ sender:NSMenuItem){if let f=GooseFrequency(rawValue:sender.tag){adviceFrequency=f;prefs.set(f.rawValue,forKey:"adviceFrequency");nextAdviceAt=effectiveAdviceFrequency.next(after:Date().timeIntervalSinceReferenceDate)}}
    @objc func toggleAutoGIF(){autoGIFEnabled.toggle();prefs.set(autoGIFEnabled,forKey:"autoGIFEnabled")
        nextGIFAt=effectiveGIFFrequency.next(after:Date().timeIntervalSinceReferenceDate)
        if !autoGIFEnabled{actionQueue.remove{!$0.manual && $0.action.family=="gif"}}
    }
    @objc func setGIFFrequency(_ sender:NSMenuItem){if let f=GooseFrequency(rawValue:sender.tag){
        gifFrequency=f;prefs.set(f.rawValue,forKey:"gifFrequency");nextGIFAt=effectiveGIFFrequency.next(after:Date().timeIntervalSinceReferenceDate)
    }}
    @objc func setActivityLevel(_ sender:NSMenuItem){
        activityLevel=max(0,min(5,sender.tag));prefs.set(activityLevel,forKey:"activityLevel")
        let now=Date().timeIntervalSinceReferenceDate
        nextNap=now+Double.random(in:temperament.sleepInterval)
        nextMove=now+Double.random(in:temperament.movementInterval)
        if prankEnabled,pull==nil,chaseAt==nil,!manualPrank {nextPrank=now+Double.random(in:temperament.prankInterval)}
        actionQueue.remove{!$0.manual && ($0.action == .nap || $0.action == .steal)}
        if frequencyMode==0 {resetContentTimers(now:now);resetAutoContentQueue();nextMud=now+Double.random(in:mudInterval)}
    }
    @objc func setAttentionLevel(_ sender:NSMenuItem){
        attentionLevel=max(0,min(5,sender.tag));prefs.set(attentionLevel,forKey:"attentionLevel");resetAutoContentQueue()
    }
    @objc func setContentPriority(_ sender:NSMenuItem){
        let value=max(0,min(4,sender.tag))
        guard value != contentPriority else{return}
        contentPriority=value;prefs.set(value,forKey:"contentPriority")
        if frequencyMode==0 {resetContentTimers(now:Date().timeIntervalSinceReferenceDate);resetAutoContentQueue()}
    }
    func setContentPriority(family:Int,value:Int){
        guard (1...4).contains(family) else{return}
        let value=max(0,min(4,value))
        guard contentPriorities[family-1] != value else{return}
        contentPriorities[family-1]=value;prefs.set(contentPriorities,forKey:"contentPriorities")
        if frequencyMode==0 {resetContentTimers(now:Date().timeIntervalSinceReferenceDate);resetAutoContentQueue()}
    }
    static func migratedPlumageIndex(_ index:Int,version:Int)->Int {
        if version<2 {
            let i=max(0,min(5,index))
            return i==4 ? 5 : i==5 ? 0 : i
        }
        return max(0,min(Goose3DView.plumageNames.count-1,index))
    }
    func setGooseColor(_ index:Int){
        gooseColorIndex=max(0,min(Goose3DView.plumageNames.count-1,index));prefs.set(gooseColorIndex,forKey:"gooseColorIndex");prefs.set(2,forKey:"plumagePaletteVersion")
        goose.setPlumage(index:gooseColorIndex)
    }
    func setRubberColor(_ index:Int){
        rubberColorIndex=max(0,min(Goose3DView.rubberColors.count,index))
        prefs.set(rubberColorIndex,forKey:"rubberColorIndex");applyRubberAppearance()
    }
    func setRubberCustomColor(_ rgb:UInt32) {
        rubberCustomColor=RubberAppearance.clampedHex(rgb)
        prefs.set(Int(rubberCustomColor),forKey:"rubberCustomColor");setRubberColor(Goose3DView.rubberColors.count)
    }
    func setRubberPattern(_ raw:Int) {
        rubberPattern=RubberPattern(rawValue:raw) ?? .none
        prefs.set(rubberPattern.rawValue,forKey:"rubberPattern");applyRubberAppearance()
    }
    func setRubberPatternColor(_ index:Int,_ rgb:UInt32) {
        guard rubberPatternColors.indices.contains(index) else{return}
        if !rubberPatternCustomEnabled && rubberColorIndex != Goose3DView.rubberColors.count {
            let current=effectiveRubberPatternColors
            for i in current.indices where rubberPatternColors.indices.contains(i) {rubberPatternColors[i]=current[i]}
        }
        rubberPatternCustomEnabled=true
        rubberPatternColors[index]=RubberAppearance.clampedHex(rgb)
        prefs.set(true,forKey:"rubberPatternCustomEnabled")
        prefs.set(rubberPatternColors.map{Int($0)},forKey:"rubberPatternColors");applyRubberAppearance()
    }
    private func applyRubberAppearance() {
        goose.setRubberAppearance(index:rubberColorIndex,custom:rubberCustomColor,pattern:rubberPattern,patternColors:rubberPatternColors,customPatternColors:rubberPatternCustomEnabled)
    }
    func setGooseHat(_ index:Int){
        updateStatisticsClock()
        guard featureEnabled(.hats),let hat=GooseHat(rawValue:index),coinWallet.equip(hat) else{return}
        selectedHat=coinWallet.equipped;prefs.set(selectedHat.rawValue,forKey:"gooseHat")
        cancelHatTrial()
    }
    func buyGooseHat(_ index:Int){
        updateStatisticsClock()
        guard featureEnabled(.hats),let hat=GooseHat(rawValue:index),coinWallet.purchase(hat) else{return}
        selectedHat=coinWallet.equipped;prefs.set(selectedHat.rawValue,forKey:"gooseHat")
        cancelHatTrial()
    }
    func tryGooseHat(_ index:Int){
        updateStatisticsClock()
        guard featureEnabled(.hats),let hat=GooseHat(rawValue:index) else{return}
        trialTask?.cancel();trialHat=hat;trialDeadline=ProcessInfo.processInfo.systemUptime+30
        goose.setHat(hat)
        trialTask=Task{@MainActor [weak self] in
            try? await Task.sleep(for:.seconds(30))
            guard !Task.isCancelled else{return}
            self?.cancelHatTrial()
        }
    }
    func cancelHatTrial(){
        updateStatisticsClock()
        trialTask?.cancel();trialTask=nil;trialHat=nil;trialDeadline=0
        let visibleHat:GooseHat=featureEnabled(.hats) ? selectedHat:.none
        if goose.selectedHat != visibleHat {goose.setHat(visibleHat)}
    }
    func expireHatTrial(at uptime:Double){if trialHat != nil && uptime>=trialDeadline {cancelHatTrial()}}
    private func updateQuackClock(){
        let now=ProcessInfo.processInfo.systemUptime
        expireHatTrial(at:now)
        guard economyRuntimeEnabled else{return}
        if let last=lastCoinTick {coinWallet.advance(seconds:max(0,now-last))}
        lastCoinTick=now
    }
    func awardQuackCoins(_ points:Int,manual:Bool){
        guard economyRuntimeEnabled else{return}
        let earned=coinWallet.reward(points,manual:manual)
        if earned>0 {coinRewardAmount=earned;coinRewardAt=Date().timeIntervalSinceReferenceDate}
    }
    private func deliverBubbleCoinIfVisible(){
        guard pendingBubbleCoinReward,bubble?.isVisible==true,bubbleUntil>Date().timeIntervalSinceReferenceDate else{return}
        pendingBubbleCoinReward=false
        if statisticsActive,let kind=pendingBubbleStatisticsKind {gooseStatistics.delivered(kind,window:false)}
        pendingBubbleStatisticsKind=nil
        awardQuackCoins(GooseWallet.contentReward,manual:pendingBubbleCoinManual)
    }
    static func clampedOutline(_ value:Int)->Int {max(0,min(12,value))}
    static func clampedAntialias(_ value:Int)->Int {max(0,min(2,value))}
    static func clampedRenderResolution(_ value:Int)->Int {max(50,min(150,value))}
    private func applyGooseRendering(){
        goose.configureRendering(outline:gooseOutline,antialias:gooseAntialias,resolution:gooseRenderResolution,outlineColor:gooseOutlineColor)
    }
    func setGooseOutlineColor(_ color:UInt32){gooseOutlineColor=color & 0xffffff;prefs.set(Int(gooseOutlineColor),forKey:"gooseOutlineColor");applyGooseRendering()}
    func setGooseOutline(_ value:Int){
        gooseOutline=Self.clampedOutline(value);prefs.set(gooseOutline,forKey:"gooseOutline");applyGooseRendering()
    }
    func setGooseAntialias(_ value:Int){
        gooseAntialias=Self.clampedAntialias(value);prefs.set(gooseAntialias,forKey:"gooseAntialias");applyGooseRendering()
    }
    func setGooseRenderResolution(_ value:Int){
        gooseRenderResolution=Self.clampedRenderResolution(value);prefs.set(gooseRenderResolution,forKey:"gooseRenderResolution");applyGooseRendering()
    }
    func setSettingsIllustrated(_ illustrated:Bool){settingsIllustrated=illustrated;prefs.set(illustrated,forKey:"settingsIllustrated")}
    func setSettingsTheme(_ theme:Int){settingsTheme=max(0,min(2,theme));prefs.set(settingsTheme,forKey:"settingsTheme")}
    @objc func setFrequencyMode(_ sender:NSMenuItem){
        frequencyMode=sender.tag==1 ? 1:0;prefs.set(frequencyMode,forKey:"frequencyMode")
        let now=Date().timeIntervalSinceReferenceDate
        resetContentTimers(now:now);resetAutoContentQueue();nextMud=now+Double.random(in:mudInterval)
    }
    @objc func setGIFContentMode(_ sender:NSMenuItem){guard observing else{return};gifContentMode=sender.tag==1 ? 1:2;prefs.set(gifContentMode,forKey:"gifContentMode");actionQueue.remove{!$0.manual && $0.action.family=="gif"}}
    @objc func setSarcasmLevel(_ sender:NSMenuItem){sarcasmLevel=max(0,min(5,sender.tag));spicy=sarcasmLevel>=3;prefs.set(sarcasmLevel,forKey:"sarcasmLevel");prefs.set(spicy,forKey:"spicy")}
    @objc func setJokeContentMode(_ sender:NSMenuItem){guard observing else{return};jokeContentMode=sender.tag==1 ? 1:2;prefs.set(jokeContentMode,forKey:"jokeContentMode");actionQueue.remove{!$0.manual && $0.action.family=="text"}}
    @objc func setMemeContentMode(_ sender:NSMenuItem){guard observing else{return};memeContentMode=sender.tag==1 ? 1:2;prefs.set(memeContentMode,forKey:"memeContentMode");actionQueue.remove{!$0.manual && $0.action.family=="meme"}}
    @objc func setAdviceContentMode(_ sender:NSMenuItem){guard observing else{return};adviceContentMode=max(0,min(2,sender.tag));prefs.set(adviceContentMode,forKey:"adviceContentMode");actionQueue.remove{!$0.manual && $0.action.family=="advice"}}
    @objc func commentNow(){enqueue(.comment)}
    @objc func memeNow(){enqueue(.contextMeme)}
    @objc func contextGIFNow(){enqueue(.contextGIF)}
    @objc func tipNow(){enqueue(.tip)}
    @objc func demoNow(){enqueue(.joke)}
    @objc func demoMeme(){enqueue(.contextMeme)}
    @objc func enqueueNote(){enqueue(.note)}
    @objc func enqueueRandomMeme(){enqueue(.randomMeme)}
    @objc func enqueueTrendingGIF(){enqueue(.trendingGIF)}
    @objc func enqueueHonk(){enqueue(.honk)}
    @objc func enqueueSteal(){enqueue(.steal)}

    func dispatchNextAction(now:Double) {
        guard !hidden,!actionBusy else{return}
        while let e=actionQueue.pop() {
            let a=e.action
            guard actionAllowed(a) else{continue}
            if a.requiresObservation && !observing {continue}
            if a.requiresInternet && !internetMemes {continue}
            if !e.manual {
                if a.family=="text" && !randomRemarksEnabled {continue}
                if a.family=="advice" && !autoAdviceEnabled {continue}
                if a.family=="meme" && !autoMemesEnabled {continue}
                if a.family=="gif" && !autoGIFEnabled {continue}
                if a == .honk && !honkEnabled {continue}
            }
            recordAction(e)
            switch a {
            case .comment: requestRemark(forceMeme:false,manual:e.manual,repeatContext:true)
            case .contextMeme: requestRemark(forceMeme:true,manual:e.manual,repeatContext:true)
            case .contextGIF: requestRemark(forceMeme:true,manual:e.manual,repeatContext:true,preferGIF:true)
            case .tip: requestRemark(forceMeme:false,manual:e.manual,tip:true,repeatContext:true)
            case .randomTip: freeBanter(tip:true,manual:e.manual)
            case .joke:
                if e.manual && !SystemLanguageModel.default.isAvailable {
                    recordResult("AI недоступна · локальная шутка")
                    let r=randomRemark()
                    showLocal(GooseRemark(text:"Apple Intelligence недоступна. "+r.text,meme:false,source:"AI недоступна"),duration:20,rewardContent:true,manual:e.manual)
                }else{freeBanter(manual:e.manual)}
            case .randomMeme: randomInternetMeme(manual:e.manual)
            case .trendingGIF: randomGIF(manual:e.manual)
            case .note: randomNote(manual:e.manual)
            case .honk: triggerHonk(now:now,force:e.manual);recordResult("Га-га!")
            case .steal:
                guard prankEnabled,hotkey.registered else{recordResult("Захват выключен");continue}
                // Let the mouse leave the menu or its current click. Queue
                // stays blocked until the chase ends or the attempt expires.
                manualPrank=true;manualPrankExpires=now+8;cursorRewardManual=e.manual
                nextPrank=now+(e.manual ? 1.5:0)
                applyLayer(forceFront:true)
            case .nap:
                recordResult("Отдых")
                if actualUnder {applyLayer(forceFront:true);actionQueue.push(.nap,manual:e.manual)}
                else {startNap(now:now)}
            case .aiNotice:
                recordResult("Apple Intelligence недоступна")
                showLocal(GooseRemark(text:"Apple Intelligence недоступна. Использую локальные заготовки.",meme:false,source:"AI недоступна"),duration:12)
            }
            return
        }
    }
    func freeBanter(tip:Bool=false,manual:Bool=false) {
        guard !hidden,!isNapping,journey==nil,activeTask==nil else{return}
        lastRemarkTime=Date().timeIntervalSinceReferenceDate
        if tip && Double.random(in:0..<1)<0.21 {
            let tips=[
                "Гусиный совет: щёлкни по мне правой кнопкой мыши. Там спрятан целый арсенал проделок.",
                "Маловато кувырков? Загляни в «Характер» и добавь активности. Только потом не жалуйся!",
                "Мои мемы слишком частые? В «Шутки и мемы» можно отдельно настроить каждый вид.",
                "Хочешь нового гуся без нового гуся? В «Внешность» выбери мне другой цвет.",
                "Тс-с! В «Звуки» можно отдельно приглушить мой клюв и голос.",
                "Двойное нажатие на меня — начало разговора. Только не проси писать код лапами."
            ]
            let index=Array(tips.indices).filter{$0 != lastSettingsTip}.randomElement() ?? 0
            lastSettingsTip=index
            let r=GooseRemark(text:tips[index],meme:false,source:"Совет по настройкам")
            recordResult(r.source);show(r,rewardContent:true,manual:manual,statisticsKind:tip ? .advice:.joke);return
        }
        guard SystemLanguageModel.default.isAvailable else {
            let r=tip ? GooseRemark(text:"Совет гуся: сделай короткий перерыв, расправь крылья и вернись к одному конкретному делу.",meme:false,source:"Локальный совет") : randomRemark()
            recordResult(r.source)
            show(r,rewardContent:true,manual:manual,statisticsKind:tip ? .advice:.joke);return
        }
        let nonce=generation
        activeStarted=Date().timeIntervalSinceReferenceDate
        contextThinking=true;thinkingStage="Придумываю"
        if actualUnder {applyLayer(forceFront:true)}
        let theme=["bread crumbs and mischief","being a self-important goose","absurd desktop chaos","a goose pretending to supervise work","unearned confidence","taking a ridiculous break"].randomElement()!
        activeTask=Task{[weak self] in
            guard let self else{return}
            let fake=ScreenContext(app:"Desktop goose",title:tip ? "Free tip (no screen context)":"Free joke (no screen context)",text:(tip ? "Make a practical, helpful goose tip about healthy routines or focus.":"Make a mischievous random goose joke about "+theme)+". Nothing about the user's actual screen or activity is known.")
            let r=await GooseBrain.generate(context:fake,forceMeme:false,spicy:self.spicy,russian:true,tip:tip,sarcasmLevel:self.sarcasmLevel+1,role:self.gooseRole)
            guard self.generation==nonce,!Task.isCancelled else{return}
            self.activeTask=nil;self.contextThinking=false;self.thinkingStage=""
            self.memeCategory="general computer use"
            let fresh=tip || r.source.contains("Apple Intelligence") ? r:self.randomRemark()
            self.recordResult(fresh.source)
            self.show(GooseRemark(text:fresh.text,meme:false,source:fresh.source),rewardContent:true,manual:manual,statisticsKind:tip ? .advice:.joke)
        }
    }
    func demo(forceMeme:Bool){
        guard activeTask == nil else{return}
        let nonce=generation
        activeStarted=Date().timeIntervalSinceReferenceDate
        activeTask=Task { [weak self] in
            guard let self else{return}
            let r=await GooseBrain.generate(context:self.demoContext,forceMeme:forceMeme,spicy:self.spicy,russian:true)
            guard self.generation==nonce,!Task.isCancelled else{return}
            self.activeTask=nil;self.lastSource=r.source;self.show(r)
        }
    }
    func check() {
        updateStatisticsClock()
        updateQuackClock()
        let now=Date().timeIntervalSinceReferenceDate
        if activeTask != nil && now-activeStarted>45 {
            generation+=1;activeTask?.cancel();activeTask=nil;contextThinking=false
            lastStatus="Не удалось закончить действие вовремя";recordResult("Действие не завершено")
            showLocal(GooseRemark(text:"Не успел додумать. Перехожу к следующему делу!",meme:false,source:"Локальный тайм-аут"),duration:8)
        }
        guard !hidden else{return}
        if observationPermissionPending && pollObservationPermission(now:now){return}
        if observing && !CGPreflightScreenCaptureAccess() {pause(reason:"Пауза: разрешение записи экрана отозвано",preserveUpdateContinuation:GooseUpdater.shared.isInstalling);return}
        if observing {observer.refreshForegroundIdentity()}
        let available=SystemLanguageModel.default.isAvailable
        if aiPreviouslyAvailable != available {
            aiPreviouslyAvailable=available
            if !available {enqueue(.aiNotice,manual:false)}
        }
        if isNapping {return} // absolutely no spontaneous work while asleep
        if economyRuntimeEnabled,featureEnabled(.hats),coinWallet.isAtCap,!actionBusy,!actualUnder,
           bubble?.isVisible != true,pendingActionsCount==0,
           GooseHat.allCases.contains(where:{!coinWallet.owns($0) && ($0.price<=coinBalance || featureEnabled(.gacha))}),
           coinWallet.recordCapReminderIfDue(now:now) {
            showLocal(GooseRemark(text:"Га! Кошелёк полон. Потрать крякойны в магазине, чтобы я мог заработать ещё!",meme:false,source:"Крякойны"),duration:12)
            return
        }
        if manualPrank && now>=manualPrankExpires {releaseCursor()}
        var due:[(Double,GooseAction)]=[]
        if featureEnabled(.jokes) && randomRemarksEnabled && now>=nextTextAt {
            let context=Self.choosesContext(jokeContentMode,observing:observing,roll:Double.random(in:0..<1),attention:attentionLevel)
            due.append((nextTextAt,context ? .comment:.joke));nextTextAt=effectiveTextFrequency.next(after:now)
        }
        if featureEnabled(.jokes) && autoMemesEnabled && internetMemes && now>=nextAutoMeme {
            let context=Self.choosesContext(memeContentMode,observing:observing,roll:Double.random(in:0..<1),attention:attentionLevel)
            due.append((nextAutoMeme,context ? .contextMeme:.randomMeme));scheduleAutoMeme(now:now)
        }
        if featureEnabled(.jokes) && autoGIFEnabled && internetMemes && now>=nextGIFAt {
            let context=Self.choosesContext(gifContentMode,observing:observing,roll:Double.random(in:0..<1),attention:attentionLevel)
            due.append((nextGIFAt,context ? .contextGIF:.trendingGIF));nextGIFAt=effectiveGIFFrequency.next(after:now)
        }
        if featureEnabled(.jokes) && autoAdviceEnabled && now>=nextAdviceAt {
            let context=Self.choosesContext(adviceContentMode,observing:observing,roll:Double.random(in:0..<1),attention:attentionLevel)
            due.append((nextAdviceAt,context ? .tip:.randomTip));nextAdviceAt=effectiveAdviceFrequency.next(after:now)
        }
        if featureEnabled(.sounds) && honkEnabled && now>=nextHonk {
            due.append((nextHonk,.honk));nextHonk=now+Double.random(in:20...55)
        }
        if prankEnabled && !manualPrank && chaseAt==nil && pull==nil && now>=nextPrank {
            due.append((nextPrank,.steal));nextPrank=now+Double.random(in:temperament.prankInterval)
        }
        if now>=nextNap && !follow {
            due.append((nextNap,.nap));nextNap=now+Double.random(in:temperament.sleepInterval)
        }
        for (_,a) in due.sorted(by:{$0.0<$1.0}) {enqueue(a,manual:false)}
        dispatchNextAction(now:now)
    }
    func requestRemark(forceMeme:Bool,manual:Bool,tip:Bool=false,repeatContext:Bool=false,preferGIF:Bool=false) {
        guard observing,activeTask==nil,!hidden,journey==nil,pull==nil,chaseAt==nil,dragOffset==nil else{return}
        guard !isNapping else{return}
        lastRemarkTime=Date().timeIntervalSinceReferenceDate
        lastContext=nil
        let nonce=generation
        activeStarted=Date().timeIntervalSinceReferenceDate
        observer.refreshForegroundIdentity()
        contextThinking=true;thinkingStage="Считываю окно"
        if actualUnder {applyLayer(forceFront:true)}
        activeTask=Task{ [weak self] in
            guard let self else{return}
            if manual {try? await Task.sleep(for:.milliseconds(220))}
            guard self.observing,self.generation==nonce,!Task.isCancelled else{return}
            let (observed,window)=await self.observer.snapshot(fullDisplay:self.observationScope==1)

            guard self.observing,self.generation==nonce,!Task.isCancelled else{return}
            switch observed {
            case .privateWindow:
                self.lastStatus="Приватное окно · пропущено";self.lastContextHash=nil;self.recordResult("Приватное окно · пропущено")
                if manual {self.show(GooseRemark(text:"Это системное окно. Гусь не подглядывает.",meme:false,source:"Приватность"),duration:5)}
            case .unavailable(let reason):
                self.lastStatus=reason;self.recordResult("Контекст недоступен")
                if manual {self.show(GooseRemark(text:reason,meme:false,source:"Нет захвата экрана"),duration:5)}
            case .context(let context):
                self.lastStatus=self.observationScope==1 ? "Весь экран · локально" : "Активное окно · локально"
                let hash=(context.app+"\n"+context.title+"\n"+context.text+"\n"+context.visualSubjects.joined(separator:",")).hashValue
                if manual || repeatContext || hash != self.lastContextHash {
                    self.lastContextHash=hash
                    self.thinkingStage="Обдумываю"
                    // Capture remains on this Mac. A separately selected context
                    // provider can receive only a fixed allowlisted description.
                    let external=await GooseContextProviderStore.shared.snapshot()
                    guard self.observing,self.generation==nonce,!Task.isCancelled else{return}
                    var externalRemark:GooseRemark?
                    if let external,let window,await self.observer.isCurrent(window),self.observing,self.generation==nonce,!Task.isCancelled {
                        self.thinkingStage="Обдумываю · внешняя модель"
                        externalRemark=await GooseExternalContext.generate(context:context,selection:external,forceMeme:forceMeme,spicy:self.spicy,tip:tip,sarcasmLevel:self.sarcasmLevel+1)
                    }
                    guard self.observing,self.generation==nonce,!Task.isCancelled else{return}
                    let r:GooseRemark
                    if let externalRemark {r=externalRemark}
                    else {
                        self.thinkingStage=external == nil ? "Обдумываю":"Обдумываю · локальный резерв"
                        let local=await GooseBrain.generate(context:context,forceMeme:forceMeme,spicy:self.spicy,russian:true,tip:tip,sarcasmLevel:self.sarcasmLevel+1,role:self.gooseRole)
                        r=external == nil ? local:GooseRemark(text:local.text,meme:local.meme,source:local.source+" · резерв",contextSummary:local.contextSummary,searchTerms:local.searchTerms,category:local.category)
                    }
                    guard self.observing,self.generation==nonce,!Task.isCancelled else{return}
                    self.thinkingStage="Проверяю окно"
                    if let window,await self.observer.isCurrent(window),self.observing,self.generation==nonce,!Task.isCancelled {
                        self.lastSource=r.source
                        self.memeCategory=r.category
                        self.recordResult(r.source,context:r.contextSummary)
                        let matched=GooseRemark(text:r.text,meme:forceMeme,source:r.source,contextSummary:r.contextSummary,searchTerms:r.searchTerms,category:r.category)
                        if preferGIF {self.beginDelivery(matched,category:self.memeCategory,preferGIF:true,manual:manual)}
                        else {self.show(matched,rewardContent:true,manual:manual,statisticsKind:forceMeme ? .meme:tip ? .advice:.joke)}
                    } else {self.recordResult("Окно сменилось · результат пропущен")}
                }
            }
            guard self.generation==nonce else{return}
            self.activeTask=nil;self.contextThinking=false;self.thinkingStage="";self.nextLayer=Date().timeIntervalSinceReferenceDate+20

        }
    }
    func show(_ r:GooseRemark,duration:Double=20,rewardContent:Bool=false,manual:Bool=false,statisticsKind:GooseContentKind?=nil) {
        if hidden{return}
        if r.meme {beginDelivery(r,category:r.category,withNote:!internetMemes,rewardContent:rewardContent,manual:manual,statisticsKind:statisticsKind);return}
        // Most actual jokes arrive as persistent native notes. Status and
        // permission messages remain immediate balloons.
        let joke=r.source.contains("Apple Intelligence") || r.source.contains("Внешний контекст") || r.source=="Свободная реплика" || r.source=="Локальная шутка"
        if joke && Double.random(in:0..<1)<0.80 && journey==nil {
            beginDelivery(r,category:"general computer use",withNote:true,rewardContent:rewardContent,manual:manual,statisticsKind:statisticsKind);return
        }
        showLocal(r,duration:duration,rewardContent:rewardContent,manual:manual,statisticsKind:statisticsKind)
    }
    func showLocal(_ r:GooseRemark,duration:Double=20,rewardContent:Bool=false,manual:Bool=false,statisticsKind:GooseContentKind?=nil) {
        if hidden{return}
        pendingBubbleCoinReward=rewardContent;pendingBubbleCoinManual=manual
        pendingBubbleStatisticsKind=rewardContent ? (statisticsKind ?? .joke).textRepresentation:nil
        // All speech, including offline fallback memes, is an unlabeled balloon.
        speechView.text=r.text
        let size=SpeechBubbleView.sizeFor(r.text)
        bubble.setContentSize(size);speechView.frame=CGRect(origin:.zero,size:size)
        bubbleUntil=Date().timeIntervalSinceReferenceDate+max(duration, min(38, 12+Double(r.text.count)*0.10))
        goose.carrying=false;bubble.alphaValue=0
        placeBubble()
        if layerTransition==nil{bubble.orderFrontRegardless()}
        deliverBubbleCoinIfVisible()
        NSAnimationContext.runAnimationGroup {ctx in ctx.duration=0.17;bubble.animator().alphaValue=1}
        speak(r)
    }
    func speak(_ r:GooseRemark) {
        if featureEnabled(.sounds) && sound && soundVolume*speechVolume>0 {
            synth.stopSpeaking(at:.immediate)
            let voice=AVSpeechUtterance(string:r.text)
            let ru=r.text.unicodeScalars.contains{ $0.value >= 0x0400 && $0.value <= 0x04FF }
            voice.voice=AVSpeechSynthesisVoice(language:ru ? "ru-RU" : "en-US")
            voice.rate=0.49;voice.pitchMultiplier=1.15;voice.volume=Float(soundVolume*speechVolume)
            synth.speak(voice)
        }
    }
    func placeBubble() {
        let now=Date().timeIntervalSinceReferenceDate
        if now-lastBubblePlacement<0.032{return}
        lastBubblePlacement=now
        let frame=screenFor(position).visibleFrame
        let local=goose.beakAnchor
        let anchor=P(position.x+local.x,position.y+local.y+9*sizeFactor)
        let w=bubble.frame.width,h=bubble.frame.height
        var x=anchor.x-(goose.facing>0 ? 23 : w-23)
        x=min(max(x,frame.minX+5),frame.maxX-w-5)
        let below=anchor.y+h>frame.maxY-6
        var y=below ? anchor.y-h : anchor.y
        y=min(max(y,frame.minY+4),frame.maxY-h-4)
        speechView.tailX=anchor.x-x
        speechView.tailAtTop=below
        speechView.needsDisplay=true
        if hypot(bubble.frame.minX-x,bubble.frame.minY-y)>0.45 {bubble.setFrameOrigin(P(x,y))}
    }
    func screenFor(_ p:CGPoint)->NSScreen {
        let screens=NSScreen.screens
        if let index=GooseScreenMotion.nearestIndex(p,frames:screens.map(\.frame)){return screens[index]}
        return NSScreen.main ?? screens[0]
    }
    func clampGoal(_ p:CGPoint,screen:NSScreen)->CGPoint {
        GooseScreenMotion.safeOrigin(p,visible:screen.visibleFrame,pet:petSize)
    }
    static func gaitDelta(distance:CGFloat,width:CGFloat)->CGFloat {
        // About 10% faster than the old normal gait; a larger real stride
        // replaces the short, overly-fast v0.6 stepping cycle.
        max(0,distance) / max(12,width*0.18) * .pi
    }
    static func cadence(distance:CGFloat,width:CGFloat,dt:Double)->CGFloat {
        guard dt>0,width>0,distance>0 else{return 0}
        let normalized=distance/CGFloat(dt)*144/width
        let rate:CGFloat
        if normalized<=82 {rate=normalized*9.9/82}
        else if normalized<=125 {rate=9.9+(normalized-82)*3.3/43}
        else {rate=min(20,13.2+(normalized-125)*0.07)}
        return rate*CGFloat(dt)
    }
    func advanceGait(distance:CGFloat,dt:Double=1/60,backward:Bool=false) {
        let delta=Self.cadence(distance:distance,width:144*sizeFactor/goose.effectiveTempo,dt:dt)
        let oldPhase=goose.phase
        goose.updateStride(distance:distance,phaseDelta:delta)
        goose.phase += delta*(backward ? -1:1)
        if statisticsActive,!isNapping,dragOffset==nil,layerTransition==nil,goose.burrow<0.1 {
            gooseStatistics.locomotion(distance:Double(distance),dt:dt,swimming:bodyStyle.isRubber,oldPhase:Double(oldPhase),newPhase:Double(goose.phase))
        }
    }
    func scheduleAutoMeme(now:Double) {nextAutoMeme=effectiveMemeFrequency.next(after:now)}
    @objc func toggleAutoMemes(){
        autoMemesEnabled.toggle();prefs.set(autoMemesEnabled,forKey:"autoMemesEnabled");scheduleAutoMeme(now:Date().timeIntervalSinceReferenceDate)
    }
    func randomNote(manual:Bool=true){
        guard !hidden,!isNapping,journey==nil,activeTask==nil else{return}
        beginDelivery(randomRemark(),category:"general computer use",withNote:true,manual:manual)
    }
    func tick() {
        if hidden{return}
        defer {if gooseChatIsVisible {updateGooseChatAnchor()}}
        let now=Date().timeIntervalSinceReferenceDate,elapsed=now-lastTime,dt=min(0.045,max(0.001,elapsed));lastTime=now
        if fpsProbe {frameIntervals.append(elapsed)}
        if isNapping && now>=sleepUntil {wakeNap()}
        let mouse=NSEvent.mouseLocation
        let previous=position
        defer {updateWaterWake(now:now,from:previous)}
        if now>bubbleUntil {pendingBubbleCoinReward=false;pendingBubbleStatisticsKind=nil;if bubble.isVisible{bubble.orderOut(nil)}}
        deliverBubbleCoinIfVisible()
        updateHonk(now:now)
        let dialogPose:GooseChatPose = chatInProgress && layerTransition==nil && !actualUnder &&
            !isNapping && !interactionMenuVisible && dragOffset==nil && journey==nil && pull==nil &&
            chaseAt==nil && activeTask==nil ? gooseChatPose : .none
        goose.chatPose=dialogPose
        updateChatQuack(now:now,pose:dialogPose)
        goose.thinking=(contextThinking || dialogPose == .generating) && !isNapping && dragOffset==nil && journey==nil && pull==nil && chaseAt==nil && !actualUnder
        goose.lookHeading=nil;goose.lookElevation=0
        if isNapping {
            mudPanic.stop(now:now)
            cancelEdgeHide(now:now,restore:true)
            cancelIdleRoutine();goose.walking=false;goose.phase+=dt*1.7*goose.effectiveTempo;goose.syncPose()
            updateTracks(now:now,from:previous);updateFX(now:now);updateDragHit(mouse:mouse);return
        }
        if edgeHide != nil,tickEdgeHide(now:now,dt:dt,allowStart:false) {
            // Old footprints still fade; never stamp invisible feet outside.
            cancelIdleRoutine();placeGoose();goose.syncPose()
            updateTracks(now:now,from:position);updateFX(now:now);updateDragHit(mouse:mouse);return
        }
        if interactionMenuVisible {
            mudPanic.stop(now:now)
            cancelIdleRoutine();goal=position;walkingSpeed=0;goose.walking=false;goose.syncPose()
            updateFX(now:now);updateDragHit(mouse:mouse);return
        }
        processDismissalReaction(now:now,mouse:mouse)
        reactToMouse(now:now,dt:dt,mouse:mouse)
        defer { updateFX(now:now);updateDragHit(mouse:mouse) }
        if let offset=dragOffset {
            cancelIdleRoutine()
            if NSEvent.pressedMouseButtons & 1 == 0 {endDrag()}
            else {
                let target=P(mouse.x-offset.x,mouse.y-offset.y)
                let delta=P(target.x-position.x,target.y-position.y)
                let moved=P(mouse.x-lastLiftMouse.x,mouse.y-lastLiftMouse.y)
                if hypot(moved.x,moved.y)>1.8 {
                    liftedDirection=atan2(moved.y,moved.x);lastLiftMotion=now;nextLiftGlance=now+0.8
                } else if now>=nextLiftGlance {
                    liftedDirection=(Bool.random() ? CGFloat.random(in:-CGFloat.pi...CGFloat.pi) : nil)
                    nextLiftGlance=now+Double.random(in:0.9...2.8)
                }
                lastLiftMouse=mouse
                goose.liftLookHeading=liftedDirection
                goose.dragTilt=max(-0.3,min(0.3,delta.x/100))
                position=P(position.x+delta.x*0.45,position.y+delta.y*0.45)
                goal=position;goose.phase+=dt*12*goose.effectiveTempo;goose.walking=false;goose.lifted=true
                placeGoose();goose.syncPose()
                if bubble.isVisible{placeBubble()}
                return
            }
        }
        if chatInProgress && layerTransition==nil {
            cancelIdleRoutine();goal=position;walkingSpeed=0;goose.walking=false
            goose.phase+=dt*2.6*goose.effectiveTempo
            if now>nextBlink{blinkUntil=now+0.13;nextBlink=now+Double.random(in:2...6)}
            goose.blinking=now<blinkUntil
            goose.syncPose()
            if bubble.isVisible{bubble.orderOut(nil)}
            updateTracks(now:now,from:previous);return
        }
        if tickEdgeHide(now:now,dt:dt,allowStart:true) {
            cancelIdleRoutine();placeGoose();goose.syncPose()
            updateTracks(now:now,from:position);return
        }
        if tickMudPanic(now:now,dt:dt,mouse:mouse) || specialTick(now:now,dt:dt,mouse:mouse) {
            cancelIdleRoutine()
            placeGoose();goose.syncPose()
            updateTracks(now:now,from:previous)
            if bubble.isVisible{placeBubble()}
            return
        }
        let displays=NSScreen.screens,displayFrames=displays.map(\.frame)
        guard !displayFrames.isEmpty else {goose.walking=false;walkingSpeed=0;return}
        // A cursor pull, monitor removal, or stale aim can leave the logical
        // origin just outside the desktop. Recover once at the nearest edge,
        // discard the obsolete destination, and never teleport to the cursor.
        let repaired=GooseScreenMotion.repair(position:position,goal:goal,frames:displayFrames,
            visible:displays.map(\.visibleFrame),pet:petSize,fallback:mouse)
        position=repaired.position;goal=repaired.goal
        if repaired.relocated {
            walkingSpeed=0;returningHome=false;goose.walking=false
            nextMove=now+1.5
        }
        if goose.thinking && !returningHome {goal=position}
        else if now<fleeUntil || returningHome { /* keep destination */ }
        else if follow {
            if followHome==nil {followHome=position}
            goal=clampGoal(P(mouse.x-petSize.width*0.75,mouse.y-petSize.height*0.46),screen:screenFor(mouse))
        } else if now>nextMove && hypot(goal.x-position.x,goal.y-position.y)<=3.5 {
            let f=screenFor(position).visibleFrame
            let proposed=P(position.x+CGFloat.random(in:-310...310),position.y+CGFloat.random(in:-220...220))
            goal=clampGoal(proposed,screen:screenFor(P(f.midX,f.midY)))
            nextMove=now+Double.random(in:temperament.movementInterval)
        }
        // Route around gaps between staggered displays; a path that cannot
        // cross a real shared edge ends cleanly instead of running in place.
        let waypoint=GooseScreenMotion.waypoint(from:position,to:goal,frames:displayFrames)
        if waypoint==nil {goal=position;walkingSpeed=0;nextMove=max(nextMove,now+1.5)}
        let target=waypoint ?? position
        let dx=target.x-position.x,dy=target.y-position.y,d=hypot(dx,dy)
        let walking=d>(target==goal ? 3:0.001)
        tickIdleRoutine(now:now,walking:walking)
        if returningHome && !walking {returningHome=false;nextMove=now+3}
        else if !walking && goose.walking && !follow {nextMove=max(nextMove,now+Double.random(in:temperament.movementInterval))}
        if walking {
            // Some quick scampering bursts instead of a monotonous walk.
            let desired:CGFloat=now<fleeUntil ? 220 : follow ? min(225,90+d*0.9) : (d>140 ? 132 : 86)
            let targetSpeed=min(desired,max(14,d*5.5))
            walkingSpeed+=(targetSpeed-walkingSpeed)*(1-exp(-CGFloat(dt)*9))
            let step=min(d,walkingSpeed*dt)
            position=P(position.x+dx/d*step,position.y+dy/d*step)
            if abs(dx)>3{goose.facing=dx>0 ? 1 : -1}
            goose.screenHeading=atan2(dy,dx)
            advanceGait(distance:step,dt:dt)
        } else {
            walkingSpeed*=exp(-CGFloat(dt)*9)
            goose.phase += dt*2*goose.effectiveTempo
            let head=goose.headAnchor
            let mx=mouse.x-position.x-head.x,my=mouse.y-position.y-head.y
            if hypot(mx,my)<390*sizeFactor {
                goose.lookHeading=atan2(my,mx)
                goose.lookElevation=max(-0.38,min(0.36,my/max(90*sizeFactor,hypot(mx,my))*0.40))
            }
        }
        goose.walking=walking
        if now>nextBlink{blinkUntil=now+0.13;nextBlink=now+Double.random(in:2...6)}
        goose.blinking=now<blinkUntil
        placeGoose();goose.syncPose()
        updateTracks(now:now,from:previous)
        if bubble.isVisible{placeBubble()}
    }
    static func idleRoutineInterval(level:Int)->ClosedRange<Double> {
        [72.0...150.0,55.0...120.0,35.0...95.0,28.0...80.0,24.0...65.0,20.0...55.0][max(0,min(5,level))]
    }
    func cancelIdleRoutine(){
        if activeIdleRoutine != nil {activeIdleRoutine=nil;goose.idleRoutine=nil;goose.idleRoutineProgress=0;goose.cancelBoombox()}
        idleMusicPlayer?.stop();idleMusicPlayer=nil;idleMusicStarted=false
    }
    func playIdleMusic(){
        guard !idleMusicStarted else{return}
        idleMusicStarted=true
        guard featureEnabled(.sounds),soundVolume>0,
              let player=try? AVAudioPlayer(data:GooseIdleMusic.track) else{return}
        player.volume=0.24*Float(soundVolume)
        idleMusicPlayer=player;player.prepareToPlay();player.play()
    }
    func tickIdleRoutine(now:Double,walking:Bool){
        guard !walking,!actionBusy,!follow,!returningHome,!actualUnder,!goose.thinking,!bubble.isVisible,actionQueue.count==0 else{cancelIdleRoutine();return}
        if let routine=activeIdleRoutine {
            let p=max(0,min(1,(now-idleRoutineStart)/idleRoutineDuration))
            if p>=1 {if routine==5 && statisticsActive {gooseStatistics.boombox()};cancelIdleRoutine();nextIdleRoutine=now+Double.random(in:Self.idleRoutineInterval(level:activityLevel))}
            else {
                goose.idleRoutine=routine;goose.idleRoutineProgress=CGFloat(p)
                if routine==5 {
                    if p>=0.17 && p<0.83 {playIdleMusic()}
                    else if p>=0.83 {idleMusicPlayer?.stop();idleMusicPlayer=nil}
                }
            }
            return
        }
        guard now>=nextIdleRoutine else{return}
        // A musical interlude is a rare surprise, not the default idle.
        let ordinary=Array(0...4)
        let candidates=wakeIdlePending ? [1,1,1,3,4] : (Array(repeating:ordinary,count:5).flatMap{$0}+[5])
        let selected=candidates.filter{$0 != (lastIdleRoutine ?? -1)}.randomElement() ?? 1
        wakeIdlePending=false;idleMusicStarted=false
        idleRoutineStart=now;idleRoutineDuration=selected==5 ? 12:[4.5,3.4,4.2,3.3,3.8][selected]/Double(goose.effectiveTempo)
        activeIdleRoutine=selected;lastIdleRoutine=selected
        nextMove=max(nextMove,now+idleRoutineDuration+1.5);nextIdleRoutine=now+idleRoutineDuration+Double.random(in:Self.idleRoutineInterval(level:activityLevel))
        goose.idleRoutine=selected;goose.idleRoutineProgress=0
    }
    func placeGoose(){
        // Move only the layer inside a padded transparent window every frame.
        // Reposition the expensive WindowServer surface only occasionally.
        var offset=P(position.x-panel.frame.minX,position.y-panel.frame.minY)
        if abs(offset.x-windowPad)>movementSlack*0.72 || abs(offset.y-windowPad)>movementSlack*0.72 {
            panel.setFrameOrigin(P(position.x-windowPad,position.y-windowPad))
            offset=P(position.x-panel.frame.minX,position.y-panel.frame.minY)
        }
        goose.placeLogicalOrigin(offset)
    }
    func startNap(now:Double){
        guard !hidden,!isNapping,journey==nil,pull==nil,chaseAt==nil,activeTask==nil,dragOffset==nil,layerTransition==nil else{return}
        updateStatisticsClock();if statisticsActive {gooseStatistics.beganNap()}
        cancelIdleRoutine();sleepUntil=now+Double.random(in:temperament.sleepDuration);goose.sleeping=true;goose.walking=false
        goal=position;walkingSpeed=0;honkRemaining=0;honkUntil=0;goose.honk=0;honkPlayer?.stop()
        bubble.orderOut(nil);bubbleUntil=0
    }
    func wakeNap(){
        guard isNapping else{return}
        updateStatisticsClock()
        let now=Date().timeIntervalSinceReferenceDate
        sleepUntil=0;goose.sleeping=false;nextNap=now+Double.random(in:temperament.sleepInterval)
        let wakeDelay=Double.random(in:1.25...3.0)
        wakeIdlePending=true;nextIdleRoutine=now+wakeDelay
        nextHonk=now+20;nextMove=now+wakeDelay+1;nextPrank=max(nextPrank,now+20)
        nextTextAt=max(nextTextAt,now+4);nextAutoMeme=max(nextAutoMeme,now+6);nextGIFAt=max(nextGIFAt,now+7);nextAdviceAt=max(nextAdviceAt,now+8)
    }
    @objc func toggleNap(){
        if isNapping {wakeNap()}
        else {enqueue(.nap)}
    }
    @objc func toggleFollow(){wakeNap()
        follow.toggle();prefs.set(follow,forKey:"follow")
        if follow {followHome=position;returningHome=false}
        else if let home=followHome {goal=clampGoal(home,screen:screenFor(home));returningHome=true;followHome=nil}
    }
    func updateDragHit(mouse:CGPoint) {
        guard panel != nil else{return}
        if fpsProbe {panel.ignoresMouseEvents=true;return}
        if dragOffset != nil {panel.ignoresMouseEvents=false;return}
        let now=Date().timeIntervalSinceReferenceDate
        let local=P(mouse.x-position.x,mouse.y-position.y)
        let eligible = !hidden && !actualUnder && layerTransition==nil && journey==nil && pull==nil && chaseAt==nil
        guard eligible,goose.logicalHitBounds.contains(local) else{
            if !panel.ignoresMouseEvents {panel.ignoresMouseEvents=true};lastHitPoint=nil;return
        }
        if now-lastHitTime<0.06{return}
        if let old=lastHitPoint,hypot(old.x-local.x,old.y-local.y)<1.5,now-lastHitTime<0.12{return}
        lastHitPoint=local;lastHitTime=now
        let ignores = !goose.containsAnimal(local)
        if panel.ignoresMouseEvents != ignores {panel.ignoresMouseEvents=ignores}
    }
    func handleGooseDrag(_ event:NSEvent)->Bool {
        switch event.type {
        case .rightMouseDown:
            let mouse=NSEvent.mouseLocation
            guard goose.containsAnimal(P(mouse.x-position.x,mouse.y-position.y)) else{return false}
            endDrag();releaseCursor();openInteractionMenu(at:mouse);return true
        case .leftMouseDown:
            if featureEnabled(.conversations),event.clickCount==2 && goose.containsAnimal(P(NSEvent.mouseLocation.x-position.x,NSEvent.mouseLocation.y-position.y)) {endDrag();releaseCursor();openGooseChat();return true}
            return beginDrag(mouse:NSEvent.mouseLocation)
        case .leftMouseDragged:return dragOffset != nil
        case .leftMouseUp:
            guard dragOffset != nil else{return false};endDrag();return true
        default:return false
        }
    }
    func beginDrag(mouse:CGPoint)->Bool {
        guard !panel.ignoresMouseEvents,dragOffset==nil,journey==nil,pull==nil else{return false}
        guard goose.containsAnimal(P(mouse.x-position.x,mouse.y-position.y)) else{return false}
        mudPanic.stop(now:Date().timeIntervalSinceReferenceDate)
        cancelEdgeHide(now:Date().timeIntervalSinceReferenceDate,restore:false)
        wakeNap();releaseCursor();dragOffset=P(mouse.x-position.x,mouse.y-position.y);dragLast=mouse
        lastLiftMouse=mouse;liftedDirection=nil;nextLiftGlance=Date().timeIntervalSinceReferenceDate+0.7
        goose.lifted=true;goose.walking=false;goal=position;returningHome=false;return true
    }
    func endDrag(){
        guard dragOffset != nil else{return}
        dragOffset=nil;goose.lifted=false;goose.dragTilt=0;goose.liftLookHeading=nil
        if panel != nil {position=clampGoal(position,screen:screenFor(position));goal=position}
        nextMove=Date().timeIntervalSinceReferenceDate+2;nextLayer=Date().timeIntervalSinceReferenceDate+16
    }
    static func clampSoundVolume(_ value:Double)->Double { value.isFinite ? max(0,min(1,value)):1 }
    func setSoundVolume(_ value:Double){
        soundVolume=Self.clampSoundVolume(value);prefs.set(soundVolume,forKey:"soundVolume")
        refreshAudioVolumes()
    }
    func setHonkVolume(_ value:Double){honkVolume=Self.clampSoundVolume(value);prefs.set(honkVolume,forKey:"honkVolume");refreshAudioVolumes()}
    func setSpeechVolume(_ value:Double){speechVolume=Self.clampSoundVolume(value);prefs.set(speechVolume,forKey:"speechVolume");refreshAudioVolumes()}
    func refreshAudioVolumes(){
        honkPlayer?.volume=honkBaseVolume*Float(soundVolume*honkVolume)
        idleMusicPlayer?.volume=0.24*Float(soundVolume)
        if soundVolume*speechVolume==0 && synth.isSpeaking {synth.stopSpeaking(at:.immediate)}
    }
    @objc func toggleSound(){sound.toggle();prefs.set(sound,forKey:"voice");if !sound{synth.stopSpeaking(at:.immediate)}}
    @objc func toggleSpicy(){spicy.toggle();prefs.set(spicy,forKey:"spicy")}
    @objc func setTextFrequency(_ s:NSMenuItem){if let f=GooseFrequency(rawValue:s.tag){textFrequency=f;prefs.set(f.rawValue,forKey:"textFrequency");nextTextAt=effectiveTextFrequency.next(after:Date().timeIntervalSinceReferenceDate)}}
    @objc func setMemeFrequency(_ s:NSMenuItem){if let f=GooseFrequency(rawValue:s.tag){memeFrequency=f;prefs.set(f.rawValue,forKey:"memeFrequency");scheduleAutoMeme(now:Date().timeIntervalSinceReferenceDate)}}
    func setBodyStyle(_ raw:Int){
        guard let style=GooseBodyStyle(rawValue:raw) else{return}
        if panel != nil {cancelDelivery();releaseCursor();cancelIdleRoutine();clearTracks()}
        bodyStyle=style;sizeFactor=style.isRubber ? GooseRubberSize.factor(rubberSize):style == .custom ? customBody.factor:style.factor
        if !style.isRubber {prefs.set(style.rawValue,forKey:"lastLivingBodyStyle")}
        prefs.set(style.rawValue,forKey:"gooseBodyStyle");prefs.set(Double(sizeFactor),forKey:"size")
        goose.setCustomBody(customBody)
        goose.setRubberSize(rubberSize)
        goose.setBodyStyle(style)
        // Settings fixtures do not create a desktop panel.
        guard panel != nil else{return}
        panel.setContentSize(NSSize(width:petSize.width+windowPad*2,height:petSize.height+windowPad*2))
        goose.configureSafeCanvas(logicalFrame:CGRect(x:windowPad,y:windowPad,width:petSize.width,height:petSize.height))
        panel.setFrameOrigin(P(position.x-windowPad,position.y-windowPad))
        position=clampGoal(position,screen:screenFor(position));goal=position;placeGoose()
    }
    func setRubberSize(_ level:Int){
        let value=GooseRubberSize.clamp(level)
        guard value != rubberSize else{return}
        rubberSize=value
        prefs.set(value,forKey:"gooseRubberSize")
        goose.setRubberSize(value)
        if bodyStyle.isRubber {setBodyStyle(GooseBodyStyle.rubber.rawValue)}
    }
    func setCustomBody(_ profile:GooseCustomBody){
        customBody=profile.clamped
        if let data=try? JSONEncoder().encode(customBody){prefs.set(data,forKey:"gooseCustomBody")}
        setBodyStyle(GooseBodyStyle.custom.rawValue)
    }
    @objc func toggleHidden(){
        updateStatisticsClock()
        hidden.toggle()
        if hidden {pause(reason:"Гусь спрятан · наблюдение выключено");clearTracks();fxPanel?.orderOut(nil);honkPlayer?.stop();panel.orderOut(nil)}
        else {panel.orderFrontRegardless();lastTime=Date().timeIntervalSinceReferenceDate}
    }
    @objc func openScreenSettings(){
        if let u=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"){ NSWorkspace.shared.open(u) }
    }
    @objc func privacy(){
        let a=NSAlert();a.messageText="Приватность Yet Another Goose";a.informativeText="Контекст экрана считывается и классифицируется на Mac. По умолчанию контекстные действия локальные. Если отдельно выбрать внешний провайдер контекста, ему будут переданы только заранее разрешённые общие категории и теги, без снимков, исходного OCR, имён приложений, заголовков, роли и диалогов. Выбор действует до паузы или закрытия приложения. Обычная беседа по умолчанию локальная. При отдельном согласии и выборе другого AI-провайдера ему могут передаваться введённые сообщения, роль гуся и ограниченный контекст текущей беседы; снимки и текст экрана не передаются. Ключи провайдеров, которым они нужны, хранятся локально. Выбор внешнего провайдера и согласие можно отозвать в настройках. Интернет также используется для публичных шаблонов Imgflip, GIF GIPHY и обновлений GitHub. Только общие разрешённые слова поиска отправляются к источникам медиа; исходный текст окна и подпись к мему не отправляются. История автоматических действий хранится только в памяти. Явно введённые сообщения в беседе и ответы AI сохраняются на Mac в разделе «Беседы» и могут быть удалены. Снимки не сохраняются; нет аудиозахвата и доступа к буферу обмена. Активное окно или весь активный экран по отдельному согласию; системные и приватные окна исключаются по возможности. Фильтр чувствительных окон не гарантирует идеальную защиту — выключай наблюдение при работе с конфиденциальной информацией. При недоступной модели показывается локальная шаблонная шутка.\n\nApple Intelligence на твоём Mac: "+GooseBrain.availabilityText()+"\nРусская модель: "+(GooseBrain.supportsRussian() ? "поддерживается" : "не поддерживается; при установленном пакете перевода возможен локальный перевод, иначе модель даёт английские реплики. Резервные шутки на русском.")
        a.addButton(withTitle:"Понятно");NSApp.activate(ignoringOtherApps:true);a.runModal()
    }
    @objc func quit(){
        // An accepted download can be stopped by quitting, but keep the atomic
        // replacement alive until it finishes or rolls back.
        if GooseUpdater.shared.isInstalling {GooseUpdater.shared.checkNow();return}
        pause(reason:"Выход");NSApp.terminate(nil)
    }
    func applicationWillTerminate(_ n:Notification){if economyRuntimeEnabled {updateQuackClock();coinWallet.flush();updateStatisticsClock();gooseStatistics.flush()};cancelHatTrial();contextSelectionWatch?.cancel();GooseContextProviderStore.shared.resetToLocal();GooseUpdater.shared.stop();closeInteractionMenu();closeGooseChat();animation?.invalidate();checkTimer?.invalidate();activeTask?.cancel();memeTask?.cancel();hotkey.unregister();releaseCursor();clearTracks();honkPlayer?.stop();cancelIdleRoutine();synth.stopSpeaking(at:.immediate)}
}

@main struct Entry {
    @MainActor static func main() {
        if GooseUpdater.handleRelaunchIfNeeded() {return}
        let app=NSApplication.shared
        if CommandLine.arguments.contains("--probe-cursor-api") {
            app.setActivationPolicy(.prohibited)
            // Same location only: tests Quartz availability without moving the user's cursor.
            let success=CGEvent(source:nil).map{ CGWarpMouseCursorPosition($0.location) == .success } ?? false
            try? ("CURSOR_API_"+(success ? "OK" : "UNAVAILABLE")).write(to:URL(fileURLWithPath:"/tmp/context-goose-cursor-api-result.txt"),atomically:true,encoding:.utf8)
            return
        }
        if CommandLine.arguments.contains("--probe-dismissal") {
            // Two isolated native windows; exercise actual AppKit close
            // dispatch without touching a real cursor, wallet or user window.
            app.setActivationPolicy(.accessory)
            var observed=[Bool]()
            for userClose in [false,true] {
                let w=CarriedMemeWindow(contentRect:CGRect(x:80,y:80,width:180,height:100),
                    styleMask:[.titled,.closable],backing:.buffered,defer:false)
                w.isReleasedWhenClosed=false;w.title="Synthetic dismissal test"
                let token=NotificationCenter.default.addObserver(forName:NSWindow.willCloseNotification,object:w,queue:nil){_ in
                    MainActor.assumeIsolated{observed.append(w.userRequestedClose)}
                }
                if userClose {w.performClose(nil)}else{w.close()}
                NotificationCenter.default.removeObserver(token)
            }
            let ok=observed == [false,true] && GooseDismissalReaction.fixtureChecks()
            print("DISMISSAL_\(ok ? "OK":"FAIL") events=\(observed)")
            return
        }
        if CommandLine.arguments.contains("--probe-gacha") {
            app.setActivationPolicy(.prohibited)
            let ok=GooseGachaFixture.render()
            try? (ok ? "GACHA_UI_OK":"GACHA_UI_FAIL").write(toFile:"/tmp/goose-gacha-ui-result.txt",atomically:true,encoding:.utf8)
            return
        }
        if CommandLine.arguments.contains("--probe-gacha-live") {GooseSettingsFixture.liveGacha();return}
        if CommandLine.arguments.contains("--probe-water-wake") {
            app.setActivationPolicy(.accessory)
            let size=CGSize(width:600,height:260)
            let window=NSWindow(contentRect:CGRect(origin:P(100,100),size:size),styleMask:[.titled,.closable],backing:.buffered,defer:false)
            window.title="Rubber duck swim fixture"
            let root=NSView(frame:CGRect(origin:.zero,size:size));root.wantsLayer=true;root.layer?.backgroundColor=rgb(0x39424e).cgColor
            window.contentView=root
            let wake=GooseWakeView(frame:root.bounds);root.addSubview(wake)
            let duck=Goose3DView(frame:CGRect(x:0,y:45,width:194,height:156));duck.setBodyStyle(.rubber);duck.configureRendering(outline:3,antialias:2,resolution:130);root.addSubview(duck)
            window.orderFrontRegardless()
            print("GOOSE_WAKE_WINDOW_ID: \(window.windowNumber)");fflush(stdout)
            var trail=GooseWakeTrail(),last=CGPoint.zero,frames=0
            let start=ProcessInfo.processInfo.systemUptime
            let timer=Timer.scheduledTimer(withTimeInterval:1.0/60,repeats:true){_ in
                MainActor.assumeIsolated {
                    let elapsed=ProcessInfo.processInfo.systemUptime-start
                    let cycle=elapsed.truncatingRemainder(dividingBy:5.5)
                    let current=P(15+CGFloat(min(4.2,cycle))*88,45+12*sin(CGFloat(cycle)*1.1))
                    let moving=cycle<4.2
                    let delta=P(current.x-last.x,current.y-last.y)
                    duck.setFrameOrigin(current);duck.walking=moving;duck.screenHeading=atan2(delta.y,max(0.01,delta.x));duck.phase+=moving ? 0.19:0.035;duck.syncPose()
                    let anchor=duck.waterAnchor
                    trail.advance(now:elapsed,anchor:P(current.x+anchor.x,current.y+anchor.y),delta:delta,scale:0.86,swimming:moving)
                    wake.ripples=trail.ripples;wake.now=elapsed;wake.needsDisplay=true
                    last=current;frames+=1
                    if frames>900 || !window.isVisible{app.stop(nil)}
                }
            }
            app.run();timer.invalidate();window.orderOut(nil)
            return
        }
        if CommandLine.arguments.contains("--probe-3d") {
            app.setActivationPolicy(.accessory)
            let view=Goose3DView(frame:CGRect(x:0,y:0,width:500,height:400))
            view.walking=true;view.phase=0.6;view.syncPose()
            let result:String
            if let image=view.previewImage(size:CGSize(width:500,height:400)),let tiff=image.tiffRepresentation,
               let rep=NSBitmapImageRep(data:tiff),let png=rep.representation(using:.png,properties:[:]) {
                try? png.write(to:URL(fileURLWithPath:"/tmp/context-goose-3d.png"))
                result="3D_RENDER_OK: "+String(describing:image.size)
            } else {result="3D_RENDER_ERROR"}
            try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-3d-result.txt"),atomically:true,encoding:.utf8)
            return
        }
        if CommandLine.arguments.contains("--probe-provider-fixtures") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                let sync=GooseChatGPT.fixtureChecks()
                let mock=await GooseChatGPT.mockFixtureChecks()
                let callback=await GooseChatGPT.loopbackFixtureChecks()
                let generic=GooseProviderStore.fixtureChecks()
                let discovery=await GooseProviderStore.modelDiscoveryFixtureChecks()
                let context=GooseExternalContext.fixtureChecks()
                let contextSelection=await GooseExternalContext.selectionFixtureChecks()
                let output="PROVIDERS_\(sync && mock && callback && generic && discovery && context && contextSelection ? "OK":"FAIL"): oauth=\(sync), mockResponses=\(mock), loopback=\(callback), generic=\(generic), discovery=\(discovery), context=\(context), contextSelection=\(contextSelection)"
                try? output.write(to:URL(fileURLWithPath:"/tmp/goose-v15-provider-fixtures.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-v19-settings") {
            app.setActivationPolicy(.prohibited)
            let fixture=GooseApp()
            fixture.prefs.removePersistentDomain(forName:"dev.foxonwave.goose.v19-fixture")
            fixture.setSoundVolume(0.75);fixture.setHonkVolume(0.4);fixture.setSpeechVolume(0.25)
            fixture.setGooseColor(6);fixture.setSettingsTheme(2)
            fixture.setBodyStyle(GooseBodyStyle.rubber.rawValue)
            fixture.setRubberCustomColor(0x68c0df);fixture.setRubberPattern(RubberPattern.camo.rawValue)
            fixture.setRubberPatternColor(0,0x263d58);fixture.setRubberPatternColor(1,0xf1f0f1);fixture.setRubberPatternColor(2,0x819db9)
            let rubberSaved=fixture.prefs.integer(forKey:"rubberColorIndex")==12 && fixture.prefs.integer(forKey:"rubberCustomColor")==0x68c0df && fixture.prefs.integer(forKey:"rubberPattern")==5 && (fixture.prefs.array(forKey:"rubberPatternColors") as? [Int])==[0x263d58,0xf1f0f1,0x819db9] && fixture.goose.rubberColorIndex==12 && fixture.goose.rubberPattern == .camo
            fixture.setRubberColor(3)
            fixture.setRubberPatternColor(0,0x106d99)
            let independentPattern=fixture.goose.rubberColorIndex==3 && fixture.goose.rubberEffectivePatternColors.first==0x106d99 && fixture.prefs.bool(forKey:"rubberPatternCustomEnabled")
            fixture.setRubberColor(5)
            let retainedPattern=fixture.goose.rubberColorIndex==5 && fixture.goose.rubberEffectivePatternColors.first==0x106d99
            fixture.setRubberSize(0)
            let miniature=fixture.petSize.width
            fixture.setRubberSize(9)
            let giant=fixture.petSize.width
            let rubberScale=miniature < giant && fixture.goose.effectiveFactor==GooseRubberSize.factor(9) && fixture.prefs.integer(forKey:"gooseRubberSize")==9
            fixture.setBodyStyle(GooseBodyStyle.young.rawValue)
            let livingScale=fixture.sizeFactor==GooseBodyStyle.young.factor && fixture.goose.effectiveFactor==GooseBodyStyle.young.factor
            fixture.setBodyStyle(GooseBodyStyle.rubber.rawValue)
            let rubberSizeOK=rubberScale && livingScale && fixture.petSize.width==giant && fixture.goose.rubberSize==9 && fixture.goose.rubberColorIndex==5
            fixture.setBodyStyle(GooseBodyStyle.young.rawValue)
            fixture.coinWallet.earn(GooseHat.teemo.price+92);fixture.buyGooseHat(GooseHat.teemo.rawValue)
            let trialBefore=fixture.coinBalance
            fixture.tryGooseHat(GooseHat.crown.rawValue)
            let trialStarted=fixture.trialHat == .crown && fixture.goose.selectedHat == .crown && fixture.selectedHat == .teemo
            fixture.expireHatTrial(at:ProcessInfo.processInfo.systemUptime+31)
            let trialRestored=trialStarted && fixture.trialHat==nil && fixture.goose.selectedHat == .teemo && fixture.coinBalance==trialBefore && !fixture.coinWallet.owns(.crown)
            fixture.setGooseOutline(6);fixture.setGooseOutlineColor(0x35d6f0);fixture.setGooseAntialias(0);fixture.setGooseRenderResolution(70)
            fixture.setContentPriority(family:1,value:4);fixture.setContentPriority(family:3,value:0)
            let saved=fixture.prefs
            fixture.setGooseName("  Кряк Тест  ")
            fixture.setShadowQuality(2);fixture.setShadowStrength(0.35)
            fixture.setFeature(.jokes,enabled:false);fixture.setFeature(.gacha,enabled:false)
            let gates = !fixture.actionAllowed(.joke) && !fixture.actionAllowed(.contextMeme) && fixture.actionAllowed(.nap) && fixture.spinGacha()==nil
            fixture.setFeature(.jokes,enabled:true);fixture.setFeature(.gacha,enabled:true)
            fixture.setCustomBody(GooseCustomBody(size:9,age:9,plumpness:7,neck:8))
            let customStored=(try? JSONDecoder().decode(GooseCustomBody.self,from:saved.data(forKey:"gooseCustomBody") ?? Data())) == fixture.customBody
            let testMenu=NSMenu();fixture.rebuildMenu(testMenu)
            let menuItems=testMenu.items.filter{!$0.isSeparatorItem}.map(\.title)
            let menuOK=menuItems.count==8 && menuItems[0]=="Открыть настройки…" && menuItems[1]=="Шапки (\(fixture.coinBalance.formatted()))" && menuItems[2]=="Поговорить с гусем…" && menuItems[3].hasPrefix("Проверить обновления (") && Array(menuItems[4...7])==["Убрать мусор","Очистить очередь действий","Спрятать гуся","Выйти"]
            let historyEntries=(0..<103).map{_ in GooseActionQueue.Entry(action:.honk,manual:false)}
            for entry in historyEntries {fixture.recordAction(entry);fixture.recordResult("Га-га!",context:"ignored",terms:["ignored"])}
            let historyOK=fixture.historyPreview.count==100 && fixture.historyPreview.first?.id==historyEntries.last?.id && fixture.historyPreview.last?.id==historyEntries[3].id && fixture.historyPreview.allSatisfy{$0.context.isEmpty && $0.searchTerms.isEmpty}
            let contextEntry=GooseActionQueue.Entry(action:.contextGIF,manual:true)
            fixture.recordAction(contextEntry);fixture.recordResult("GIF",context:"Кошки",terms:["cat"])
            let contextHistoryOK=fixture.historyPreview.count==100 && fixture.historyPreview.first?.context=="Кошки" && fixture.historyPreview.first?.searchTerms==["cat"]
            let configOK=menuOK && historyOK && contextHistoryOK && gates && fixture.actionAllowed(.joke) && fixture.gooseName=="Кряк Тест" && saved.integer(forKey:"gooseShadowQuality")==2 && abs(saved.double(forKey:"gooseShadowStrength")-0.35)<0.001 && customStored && fixture.bodyStyle == .custom
            fixture.setBodyStyle(GooseBodyStyle.young.rawValue)
            let controls=configOK && rubberSizeOK && rubberSaved && independentPattern && retainedPattern && trialRestored && saved.double(forKey:"soundVolume")==0.75 && saved.double(forKey:"honkVolume")==0.4 && saved.double(forKey:"speechVolume")==0.25 && saved.integer(forKey:"gooseColorIndex")==6 && saved.integer(forKey:"gooseBodyStyle")==GooseBodyStyle.young.rawValue && saved.integer(forKey:"gooseHat")==5 && saved.integer(forKey:"gooseOutline")==6 && saved.integer(forKey:"gooseOutlineColor")==0x35d6f0 && saved.object(forKey:"gooseAntialias") as? Int == 0 && saved.integer(forKey:"gooseRenderResolution")==70 && saved.integer(forKey:"settingsTheme")==2 && (saved.array(forKey:"contentPriorities") as? [Int])==[4,2,0,2]
            let visuals=GooseChatController.fixturePreview(app:fixture,to:URL(fileURLWithPath:"/tmp/goose-v23-chat-continue.png"),reply:true,continuing:true) && GooseOnboardingController.renderFixture(app:fixture) && GooseSettingsFixture.render(app:fixture) && Goose3DView.plumageNames.indices.allSatisfy{Bundle.main.url(forResource:"Plumage-\($0)",withExtension:"png") != nil} && GooseBodyStyle.allCases.allSatisfy{Bundle.main.url(forResource:"BodyStyle-\($0.rawValue)",withExtension:"png") != nil} && GooseHat.allCases.allSatisfy{Bundle.main.url(forResource:"Hat-\($0.rawValue)",withExtension:"png") != nil} && Goose3DView.rubberColors.indices.allSatisfy{Bundle.main.url(forResource:"RubberColor-\($0)",withExtension:"png") != nil} && RubberPattern.allCases.allSatisfy{Bundle.main.url(forResource:"RubberPattern-\($0.rawValue)",withExtension:"png") != nil} && GooseSettingsFixture.renderShop(app:fixture) && GooseSettingsFixture.renderStyleVariants(app:fixture) && GooseSettingsFixture.renderWindowChrome(app:fixture) && GooseSettingsFixture.renderPolish(app:fixture) && GooseInteractionController.fixtureChecks() && GooseInteractionController.renderFixtures()
            let sounds=["honk","quack","honk-low","honk-high"].allSatisfy{name in
                guard let url=Bundle.main.url(forResource:name,withExtension:"wav"),let sound=try? AVAudioPlayer(contentsOf:url) else{return false}
                return sound.duration>0.12 && sound.duration<0.8 && sound.numberOfChannels==1
            }
            let result="V19_\(controls && visuals && sounds ? "OK":"FAIL"): settings=\(controls), themes=\(visuals), fourSounds=\(sounds)"
            try? result.write(to:URL(fileURLWithPath:"/tmp/goose-v19-settings-fixture.txt"),atomically:true,encoding:.utf8)
            fixture.prefs.removePersistentDomain(forName:"dev.foxonwave.goose.v19-fixture")
            return
        }
        if CommandLine.arguments.contains("--probe-subject-context") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                var rows=[String]()
                if let photo=NSImage(contentsOfFile:"/tmp/goose-context-cat-fixture.jpg"),let cg=photo.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                    let evidence=ScreenObserver.analyzeRelevantImage(cg)
                    let context=ScreenContext(app:"Browser",title:"Images",text:"Search settings photos",
                       centerText:"Search settings photos",visualSubjects:evidence.visualSubjects)
                    rows.append("VISION_CAT_\(GooseBrain.category(context)=="cats" ? "OK":"FAIL"): \(evidence.visualSubjects)")
                    let browser=NSImage(size:NSSize(width:1280,height:850),flipped:false){rect in
                        NSColor.white.setFill();rect.fill()
                        NSColor.lightGray.setFill();NSRect(x:0,y:775,width:1280,height:75).fill()
                        ("Browser Search Images Settings Sign in" as NSString).draw(at:NSPoint(x:40,y:800),withAttributes:[.font:NSFont.systemFont(ofSize:26),.foregroundColor:NSColor.black])
                        let ratio=min(940/photo.size.width,620/photo.size.height)
                        let size=NSSize(width:photo.size.width*ratio,height:photo.size.height*ratio)
                        photo.draw(in:NSRect(x:(1280-size.width)/2,y:90+(620-size.height)/2,width:size.width,height:size.height))
                        return true
                    }
                    if let mixed=browser.cgImage(forProposedRect:nil,context:nil,hints:nil){
                        let mixedEvidence=ScreenObserver.analyzeRelevantImage(mixed)
                        let mixedContext=ScreenContext(app:"Browser",title:"Images",text:mixedEvidence.center+" "+mixedEvidence.peripheral,centerText:mixedEvidence.center,peripheralText:mixedEvidence.peripheral,visualSubjects:mixedEvidence.visualSubjects)
                        rows.append("VISION_BROWSER_CAT_\(GooseBrain.category(mixedContext) == "cats" ? "OK":"FAIL"): \(mixedEvidence.visualSubjects)")
                    }
                }else{rows.append("VISION_IMAGE_UNAVAILABLE")}
                func checkpoint(){try? rows.joined(separator:"\n").write(to:URL(fileURLWithPath:"/tmp/goose-subject-context-result.txt"),atomically:true,encoding:.utf8)}
                checkpoint()
                let article=ScreenContext(app:"Browser",title:"Статья о котиках",text:"Кошки мурлыкают, котята играют. Статья и фотографии.")
                for tip in [false,true] {
                    let remark=await GooseBrain.generate(context:article,forceMeme:false,spicy:false,russian:true,tip:tip,sarcasmLevel:2)
                    let valid=remark.category=="cats" && remark.searchTerms.first=="cat" && GooseBrain.captionMatchesAction(remark.text,evidence:GooseBrain.evidence(article),tip:tip)
                    rows.append("CONTEXT_\(tip ? "TIP":"JOKE")_\(valid ? "OK":"FAIL"): \(remark.source) | \(remark.text)")
                    checkpoint()
                }
                let media=MemeProvider()
                do {
                    let meme=try await media.fetch(category:"cats",searchTerms:["cat","thinking"])
                    rows.append("CAT_MEME_\(!meme.isAnimated && MemeProvider.metadataMatches("cat",name:meme.name) ? "OK":"FAIL"): \(meme.name)")
                }catch{rows.append("CAT_MEME_UNAVAILABLE")}
                checkpoint()
                do {
                    let gif=try await media.fetchTrending(category:"cats",searchTerms:["cat","thinking"])
                    rows.append("CAT_GIF_\(gif.isAnimated && MemeProvider.metadataMatches("cat",name:gif.name) ? "OK":"FAIL"): \(gif.name)")
                }catch{rows.append("CAT_GIF_UNAVAILABLE")}
                try? rows.joined(separator:"\n").write(to:URL(fileURLWithPath:"/tmp/goose-subject-context-result.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-playground") {
            app.setActivationPolicy(.prohibited)
            let passed=GooseChatModel.playgroundFixtureChecks()
            let output="PLAYGROUND_\(passed ? "OK":"FAIL"): native window, close, cancel, reopen, clear, PNG import, provider styles, system theme"
            try? output.write(to:URL(fileURLWithPath:"/tmp/goose-playground-fixture.txt"),atomically:true,encoding:.utf8)
            return
        }
        if CommandLine.arguments.contains("--probe-local-ai") {
            app.setActivationPolicy(.prohibited)
            let status=GooseAIBackend.localStatus()
            let sessionCreated=(try? GooseAIBackend.makeSession(instructions:"Synthetic no request")) != nil
            let migrated=GooseAIBackend.migrationFixtureChecks()
            let archive=GooseConversationStore.fixtureChecks()
            let image=GooseChatModel.fixtureChecks()
            let expected=status.available == sessionCreated && migrated && archive && image
            let output="LOCAL_AI_\(expected ? "OK":"FAIL"): local=\(status.available), session=\(sessionCreated), migration=\(migrated), imageArchive=\(archive), drawIntent=\(image), imagePlayground=\(ImagePlaygroundViewController.isAvailable)"
            try? output.write(to:URL(fileURLWithPath:"/tmp/goose-local-ai-native.txt"),atomically:true,encoding:.utf8)
            return
        }
        if CommandLine.arguments.contains("--probe-archive-continuation") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                let fixture=GooseApp()
                fixture.prefs.removePersistentDomain(forName:"dev.foxonwave.goose.archive-fixture")
                let continuation=await GooseChatModel.archiveContinuationFixtureChecks()
                let visuals=GooseSettingsFixture.renderArchive(app:fixture)
                let output="ARCHIVE_CONTINUATION_\(continuation && visuals ? "OK":"FAIL"): synthetic=\(continuation), nativeViews=\(visuals)"
                try? output.write(to:URL(fileURLWithPath:"/tmp/goose-archive-continuation-result.txt"),atomically:true,encoding:.utf8)
                fixture.prefs.removePersistentDomain(forName:"dev.foxonwave.goose.archive-fixture")
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-chat-roundtrip") {
            app.setActivationPolicy(.prohibited)
            Task{@MainActor in
                let folder=FileManager.default.temporaryDirectory.appendingPathComponent("goose-chat-native-"+UUID().uuidString,isDirectory:true)
                defer{try? FileManager.default.removeItem(at:folder)}
                let url=folder.appendingPathComponent("conversation.json")
                let archive=GooseConversationStore(url:url)
                let fixture=GooseApp()
                fixture.gooseRole="Answer in simple English, accurately and briefly."
                let chat=GooseChatModel(app:fixture,archive:archive,fixtureLocal:true)
                chat.draft="For this fictional conversation, my pet name is Maple. Please remember it and reply in one sentence.";chat.send()
                for _ in 0..<100 where chat.busy {try? await Task.sleep(for:.milliseconds(300))}
                let first = archive.conversations.first?.messages.count==2
                chat.continueChat();chat.draft="What is the fictional pet name I gave you?";chat.send()
                for _ in 0..<100 where chat.busy {try? await Task.sleep(for:.milliseconds(300))}
                let reloaded=GooseConversationStore(url:url)
                let stored=reloaded.conversations.count==1 && reloaded.conversations.first?.messages.count==4
                let reply=reloaded.conversations.first?.messages.last?.text ?? ""
                let recall=reply.lowercased().contains("maple")
                let result="CHAT_ROUNDTRIP_\(first && stored && recall ? "OK":"PARTIAL"): first=\(first), stored=\(stored), recall=\(recall), status=\(GooseBrain.availabilityText()), synthetic reply=\(reply.prefix(160))"
                try? result.write(to:URL(fileURLWithPath:"/tmp/goose-v11-chat-roundtrip.txt"),atomically:true,encoding:.utf8)
                chat.clear();app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-v11") {
            let delegate=GooseApp();app.delegate=delegate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.6){
                delegate.animation?.invalidate();delegate.checkTimer?.invalidate()
                delegate.setLayerNow(under:false);delegate.layerTransition=nil
                delegate.frequencyMode=1;delegate.contentPriority=0;delegate.textFrequency = .chaos;delegate.memeFrequency = .rare;delegate.gifFrequency = .calm;delegate.adviceFrequency = .quiet
                delegate.activityLevel=5
                let manual=delegate.effectiveTextFrequency == .chaos && delegate.effectiveMemeFrequency == .rare && delegate.effectiveGIFFrequency == .calm && delegate.effectiveAdviceFrequency == .quiet && delegate.mudInterval==48...100
                delegate.frequencyMode=0
                let personality=delegate.effectiveTextFrequency == .chaos && delegate.effectiveMemeFrequency == .chaos && delegate.effectiveGIFFrequency == .chaos && delegate.effectiveAdviceFrequency == .chaos
                delegate.activityLevel=0
                let lazy=delegate.effectiveGIFFrequency == .calm && delegate.mudInterval==150...260
                delegate.openGooseChat()
                delegate.updateGooseChatAnchor()
                let chat=delegate.gooseChatIsVisible && delegate.chatInProgress && delegate.actionBusy
                delegate.closeGooseChat()
                let closed = !delegate.gooseChatIsVisible && !delegate.chatInProgress
                let archive=GooseChatController.fixtureChecks()
                let previewInput=GooseChatController.fixturePreview(app:delegate,to:URL(fileURLWithPath:"/tmp/goose-v11-chat-input.png"))
                let previewReply=GooseChatController.fixturePreview(app:delegate,to:URL(fileURLWithPath:"/tmp/goose-v11-chat-reply.png"),reply:true)
                let passed=manual && personality && lazy && chat && closed && archive && previewInput && previewReply
                let result="V11_\(passed ? "OK":"FAIL"): manual=\(manual), character=\(personality), lazy=\(lazy), chat=\(chat), closed=\(closed), archive=\(archive), preview=\(previewInput && previewReply)"
                try? result.write(to:URL(fileURLWithPath:"/tmp/goose-v11-native.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-v10") {
            let delegate=GooseApp();app.delegate=delegate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.6){
                delegate.animation?.invalidate();delegate.checkTimer?.invalidate()
                delegate.setLayerNow(under:false);delegate.layerTransition=nil
                delegate.openGooseChat()
                let chat=delegate.gooseChatIsVisible && delegate.chatInProgress && delegate.actionBusy
                delegate.enqueue(.tip);delegate.enqueue(.contextGIF)
                let queue=delegate.queuePreview.count==2 && delegate.queuePreview.first?.isManual==true
                delegate.dispatchNextAction(now:Date().timeIntervalSinceReferenceDate)
                let blocked=delegate.pendingActionsCount==2
                delegate.closeGooseChat()
                let closed = !delegate.gooseChatIsVisible && !delegate.chatInProgress
                delegate.openInteractionMenu(at:delegate.position)
                let radial=delegate.interactionMenuVisible && delegate.actionBusy && GooseInteractionController.fixtureChecks()
                delegate.closeInteractionMenu()
                let radialClosed = !delegate.interactionMenuVisible
                delegate.clearActionQueue()
                let entry=GooseActionQueue.Entry(action:.contextGIF,manual:true)
                delegate.recordAction(entry);delegate.recordResult("Test",context:"Разработка ПО",terms:["coding","goose"])
                let history=delegate.historyPreview.first?.searchTerms==["coding","goose"]
                delegate.clearActionHistory()
                let role=GooseChatModel.instructions(sarcasm:5,role:"PHP specialist").contains("PHP specialist")
                let ok=chat && closed && queue && blocked && history && role && radial && radialClosed && GooseChatModel.fixtureChecks()
                let result="V10_\(ok ? "OK":"FAIL"): chat=\(chat), closed=\(closed), queue=\(queue), blocked=\(blocked), history=\(history), role=\(role), radial=\(radial), radialClosed=\(radialClosed)"
                try? result.write(to:URL(fileURLWithPath:"/tmp/goose-v10-native.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-v09") {
            let delegate=GooseApp();app.delegate=delegate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.6){
                delegate.animation?.invalidate();delegate.checkTimer?.invalidate()
                delegate.setLayerNow(under:false);delegate.layerTransition=nil
                let g=delegate.goose
                g.screenHeading=0;g.walking=false
                for _ in 0..<100{g.syncPose()}
                let originalYaw=g.currentYaw
                g.lookHeading=1.14
                for _ in 0..<35{g.syncPose()}
                let wide=g.isTrackingHead
                g.lookHeading = .pi
                for _ in 0..<35{g.syncPose()}
                let rear = !g.isTrackingHead
                g.lookHeading=nil;g.lifted=true;g.liftLookHeading=0
                for _ in 0..<40{g.syncPose()}
                let left=g.beakAnchor
                g.liftLookHeading = -1.4
                for _ in 0..<40{g.syncPose()}
                let right=g.beakAnchor
                let glances=hypot(right.x-left.x,right.y-left.y)>2 && abs(originalYaw-g.currentYaw)<0.002
                g.lifted=false
                delegate.startNap(now:Date().timeIntervalSinceReferenceDate)
                let napTime=delegate.sleepUntil-Date().timeIntervalSinceReferenceDate
                delegate.enqueue(.randomMeme,manual:false);delegate.enqueue(.note)
                delegate.dispatchNextAction(now:Date().timeIntervalSinceReferenceDate)
                let silent=delegate.isNapping && delegate.journey==nil && delegate.pendingActionsCount==2
                delegate.wakeNap();delegate.dispatchNextAction(now:Date().timeIntervalSinceReferenceDate)
                let priority=delegate.journey?.note==true && delegate.pendingActionsCount==1 && delegate.actionQueue.entries.first?.action == .randomMeme
                delegate.cancelDelivery();delegate.layerTransition=nil
                delegate.activeTask=Task{try? await Task.sleep(for:.milliseconds(900))}
                delegate.enqueue(.honk)
                let before=delegate.pendingActionsCount
                delegate.dispatchNextAction(now:Date().timeIntervalSinceReferenceDate)
                let busy=delegate.pendingActionsCount==before && delegate.honkRemaining==0
                delegate.activeTask?.cancel();delegate.activeTask=nil;delegate.clearActionQueue()
                let m=NSMenu();delegate.rebuildMenu(m)
                let menu=m.items.map{$0.title}
                let properMenu=menu.contains("Открыть настройки…") && menu.contains("Случайная шутка") && menu.contains("Шутка по контексту") && !menu.contains(where:{$0.contains("100–800") || $0.contains("Частота")})
                let pass=wide && rear && glances && silent && priority && busy && properMenu && napTime>=29.9 && napTime<=300
                let result="V09_\(pass ? "OK":"FAIL"): neck=\(wide), rear=\(rear), lifted gaze=\(glances), silent nap=\(silent), manual priority=\(priority), busy queue=\(busy), menu=\(properMenu), nap=\(napTime)"
                try? result.write(to:URL(fileURLWithPath:"/tmp/goose-v09-native.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-v08") {
            let delegate=GooseApp();app.delegate=delegate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
                let g=delegate.goose
                delegate.animation?.invalidate();delegate.checkTimer?.invalidate()
                g.screenHeading=0;g.walking=false
                for _ in 0..<100 {g.syncPose()}
                let initial=g.currentYaw
                g.lookHeading = .pi
                for _ in 0..<25{g.syncPose()}
                let rear = !g.isTrackingHead && abs(initial-g.currentYaw)<0.002
                g.lookHeading=0
                for _ in 0..<25{g.syncPose()}
                let near=g.isTrackingHead
                g.lookHeading=nil;g.lifted=true
                for _ in 0..<55{g.syncPose()}
                let lift=abs(initial-g.currentYaw)<0.002
                @MainActor func snap(_ name:String)->Bool {
                    guard let i=g.previewImage(size:CGSize(width:500,height:400)),let d=i.tiffRepresentation,
                          let r=NSBitmapImageRep(data:d),let png=r.representation(using:.png,properties:[:]) else{return false}
                    try? png.write(to:URL(fileURLWithPath:"/tmp/context-goose-v08-"+name+".png"))
                    return true
                }
                let raised=snap("lift")
                g.lifted=false
                delegate.layerMode=0;delegate.actualUnder=false;delegate.layerTransition=nil;delegate.goose.burrow=0
                delegate.nextLayer=Double.greatestFiniteMagnitude;delegate.nextMove=Double.greatestFiniteMagnitude
                delegate.nextHonk=Double.greatestFiniteMagnitude;delegate.nextPrank=Double.greatestFiniteMagnitude
                delegate.nextNap=Double.greatestFiniteMagnitude;delegate.startNap(now:Date().timeIntervalSinceReferenceDate)
                let duration=delegate.sleepUntil-Date().timeIntervalSinceReferenceDate
                for _ in 0..<90{g.syncPose()}
                let nap=g.sleepAmount>0.98 && duration>=29.9 && duration<=300 && snap("sleep")
                delegate.wakeNap()
                for _ in 0..<90{g.syncPose()}
                g.screenHeading=CGFloat.pi*0.75
                for _ in 0..<100{g.syncPose()}
                let other=snap("turn")
                delegate.bubble.orderOut(nil);delegate.bubbleUntil=0
                delegate.fpsProbe=true;delegate.nextHonk=Double.greatestFiniteMagnitude
                delegate.nextPrank=Double.greatestFiniteMagnitude;delegate.nextNap=Double.greatestFiniteMagnitude
                delegate.follow=false;delegate.nextMove=Double.greatestFiniteMagnitude;delegate.returningHome=false
                delegate.goal=delegate.clampGoal(P(delegate.position.x-650,delegate.position.y+110),screen:delegate.screenFor(delegate.position))
                delegate.lastTime=Date().timeIntervalSinceReferenceDate
                delegate.animation=Timer.scheduledTimer(withTimeInterval:1/60,repeats:true){_ in MainActor.assumeIsolated{delegate.tick()}}
                DispatchQueue.main.asyncAfter(deadline:.now()+0.6){
                    delegate.frameIntervals=[];g.startFrameMeter()
                    DispatchQueue.main.asyncAfter(deadline:.now()+5){
                        let intervals=delegate.frameIntervals.sorted(),times=g.stopFrameMeter()
                        let renderFPS=times.count>1 ? Double(times.count-1)/(times.last!-times.first!):0
                        let simulationFPS=Double(intervals.count)/max(0.001,intervals.reduce(0,+))
                        let p95=intervals.isEmpty ? 0:intervals[min(intervals.count-1,Int(Double(intervals.count)*0.95))]*1000
                        let ok=near && rear && lift && raised && nap && other && renderFPS>25 && simulationFPS>40
                        let result=String(format:"V08_%@: rear=%@ gaze=%@ head-only=%@ sleep=%@ duration=%.1fs; rendered %.1f FPS, simulation %.1f Hz, p95 %.2f ms, frames=%d",ok ? "OK":"FAIL",String(rear),String(near),String(lift),String(nap),duration,renderFPS,simulationFPS,p95,times.count)
                        try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v08-result.txt"),atomically:true,encoding:.utf8)
                        app.terminate(nil)
                    }
                }
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-v07") {
            let delegate=GooseApp();app.delegate=delegate
            var nativeID:ObjectIdentifier?,seenNative=false,bones=false,liftShadow=false,rendered=false,ocr=false,ocrDone=false
            let start=Date().timeIntervalSinceReferenceDate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
                let g=delegate.goose
                bones=g.legHierarchyOK
                let before=g.shadowState
                g.lifted=true
                for _ in 0..<60{g.phase+=0.02;g.syncPose()}
                let after=g.shadowState
                liftShadow=after.0<before.0 && after.1>before.1 && after.2>before.2
                if let img=g.previewImage(size:CGSize(width:500,height:400)),let tiff=img.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff),let data=rep.representation(using:.png,properties:[:]){
                    try? data.write(to:URL(fileURLWithPath:"/tmp/context-goose-v07-lift.png"));rendered=true
                }
                g.lifted=false
                let picture=NSImage(size:CGSize(width:900,height:600),flipped:false){r in
                    NSColor.white.setFill();NSBezierPath(rect:r).fill()
                    let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.boldSystemFont(ofSize:38),.foregroundColor:NSColor.black]
                    ("PERIPHERAL HEADER" as NSString).draw(at:P(40,530),withAttributes:attrs)
                    ("CENTER PIZZA MENU" as NSString).draw(at:P(240,285),withAttributes:attrs)
                    return true
                }
                if let cg=picture.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                    Task{ @MainActor in
                        let text=await Task.detached(priority:.utility){ScreenObserver.analyzeImage(cg).lowercased()}.value
                        ocr=text.contains("center pizza menu") && text.contains("peripheral header") && (text.range(of:"center")?.lowerBound ?? text.endIndex)<(text.range(of:"peripheral")?.lowerBound ?? text.startIndex)
                        ocrDone=true
                    }
                }else{ocrDone=true}
                delegate.randomNote()
            }
            Timer.scheduledTimer(withTimeInterval:0.10,repeats:true){timer in Task{@MainActor in
                if delegate.journey?.phase == .returning,let w=delegate.carriedWindow {
                    nativeID=ObjectIdentifier(w)
                    seenNative=w.styleMask.contains([.titled,.closable,.resizable]) && w.standardWindowButton(.closeButton) != nil
                }
                if (ocrDone && seenNative && delegate.journey==nil) || Date().timeIntervalSinceReferenceDate-start>35 {
                    let same=delegate.memeWindows.last.map{ObjectIdentifier($0)==nativeID && !$0.ignoresMouseEvents && $0.level == .normal} ?? false
                    let ok=bones && liftShadow && rendered && ocr && seenNative && same
                    let result="V07_"+(ok ? "OK":"FAIL")+": leg rig="+String(bones)+", lifted shadow="+String(liftShadow)+", render="+String(rendered)+", center OCR="+String(ocr)+", native during carry="+String(seenNative)+", same window dropped="+String(same)
                    try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v07-result.txt"),atomically:true,encoding:.utf8)
                    timer.invalidate();app.terminate(nil)
                }
            }}
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-top50") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                let provider=MemeProvider()
                do {
                    let asset=try await provider.fetchTrending()
                    let result="TOP100_\(provider.trendingCount==100 && asset.isAnimated ? "OK":"PARTIAL"): ranked=\(provider.trendingCount), GIF=\(asset.isAnimated), "+asset.name
                    try? result.write(to:URL(fileURLWithPath:"/tmp/goose-v09-top50.txt"),atomically:true,encoding:.utf8)
                }catch{
                    try? ("TOP100_FAIL ranked=\(provider.trendingCount)").write(to:URL(fileURLWithPath:"/tmp/goose-v09-top50.txt"),atomically:true,encoding:.utf8)
                }
                exit(0)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-context-gif") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                var result=""
                do {
                    let a=try await MemeProvider().fetchTrending(category:"food ordering")
                    result="CONTEXT_GIF_"+(a.isAnimated ? "OK":"FAIL")+": "+a.name
                }catch{result="CONTEXT_GIF_UNAVAILABLE: "+String(describing:error)}
                try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v07-context-gif.txt"),atomically:true,encoding:.utf8)
                exit(0)
            };app.run();return
        }
        if CommandLine.arguments.contains("--probe-v06") {
            let delegate=GooseApp();app.delegate=delegate
            var phases=Set<String>();var mudOK=false;var parodyOK=false
            var noteOK=false;var autoStarted=false
            let start=Date().timeIntervalSinceReferenceDate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
                delegate.setLayerNow(under:false);delegate.layerTransition=nil;delegate.goose.burrow=0
                let now=Date().timeIntervalSinceReferenceDate
                delegate.forceMudUntil=now+5;delegate.mudEnabled=true;delegate.muddySteps=0;delegate.nextMud=now+500
                delegate.goose.walking=true
                let old=delegate.position
                for i in 1...12 {
                    let prev=delegate.position;delegate.position=P(old.x-CGFloat(i)*10,old.y)
                    delegate.advanceGait(distance:10);delegate.goose.syncPose()
                    delegate.updateTracks(now:now+Double(i)*0.04,from:prev)
                }
                mudOK=delegate.tracks.count>=8 && delegate.tracks.first!.born<delegate.tracks.last!.born
                delegate.position=old;delegate.goal=old;delegate.goose.walking=false;delegate.forceMudUntil=0
                let img=NSImage(size:CGSize(width:240,height:160),flipped:false){r in NSColor.systemGreen.setFill();NSBezierPath(rect:r).fill();return true}
                let asset=MemeAsset(image:img,name:"Drake Hotline Bling",sourceURL:URL(string:"https://i.imgflip.com/30b1gx.jpg")!)
                parodyOK=delegate.gooseParody(for:asset)?.components(separatedBy:"\n").count==2
                delegate.randomNote()
            }
            Timer.scheduledTimer(withTimeInterval:0.12,repeats:true){timer in Task{@MainActor in
                if let phase=delegate.journey?.phase{phases.insert(String(describing:phase))}
                if !noteOK,delegate.journey==nil,let v=delegate.memeWindows.last?.contentView as? InternetMemeView,v.textOnly {
                    noteOK=delegate.memeWindows.last?.isVisible==true && phases.count==3
                    delegate.autoMemesEnabled=true;delegate.internetMemes=true;delegate.nextAutoMeme=0;delegate.layerTransition=nil;delegate.check()
                    autoStarted=delegate.journey != nil && delegate.nextAutoMeme>Date().timeIntervalSinceReferenceDate
                    delegate.cancelDelivery()
                }
                if (noteOK && autoStarted) || Date().timeIntervalSinceReferenceDate-start>22 {
                    let ok=mudOK && parodyOK && noteOK && autoStarted
                    let result="V06_"+(ok ? "OK":"FAIL")+": forced trail="+String(mudOK)+", parody="+String(parodyOK)+", text note="+String(noteOK)+", automatic meme="+String(autoStarted)+", stages="+phases.sorted().joined(separator:",")
                    try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v06-result.txt"),atomically:true,encoding:.utf8)
                    timer.invalidate();app.terminate(nil)
                }
            }}
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-gif") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                var result=""
                do {
                    let a=try await MemeProvider().fetchTrending()
                    let v=InternetMemeView(frame:CGRect(x:0,y:0,width:315,height:300));v.asset=a;v.caption="Трендовый GIF";v.layout()
                    let ok=a.isAnimated && a.sourceName=="GIPHY" && v.subviews.contains(where:{($0 as? NSImageView)?.animates==true})
                    result="GIF_"+(ok ? "OK":"FAIL")+": "+a.name+" | "+String(a.animatedData?.count ?? 0)+" bytes; animated view="+String(ok)
                }catch {result="GIF_UNAVAILABLE: "+String(describing:error)}
                try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v05-gif.txt"),atomically:true,encoding:.utf8)
                exit(0)
            };app.run();return
        }
        if CommandLine.arguments.contains("--probe-permissions") {
            let result="Screen capture permission: "+String(CGPreflightScreenCaptureAccess())
            try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v05-permission.txt"),atomically:true,encoding:.utf8)
            return
        }
        if CommandLine.arguments.contains("--probe-v05") {
            let delegate=GooseApp();app.delegate=delegate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.7){
                delegate.setLayerNow(under:false)
                delegate.layerTransition=nil;delegate.goose.burrow=0;delegate.goose.syncPose()
                var hits:[CGPoint]=[]
                for x in stride(from:8.0,to:delegate.petSize.width,by:8) {
                    for y in stride(from:8.0,to:delegate.petSize.height,by:8) {
                        let pt=P(x,y);if delegate.goose.containsAnimal(pt){hits.append(pt)}
                    }
                }
                let outside = !delegate.goose.containsAnimal(P(-1,-1)) && !delegate.goose.containsAnimal(P(1,1))
                let testPoint=hits.first.map{P(delegate.position.x+$0.x,delegate.position.y+$0.y)}
                if let testPoint{delegate.updateDragHit(mouse:testPoint)}
                let started=testPoint.map{delegate.beginDrag(mouse:$0)} ?? false
                let held=delegate.dragOffset != nil && delegate.goose.lifted
                delegate.endDrag()
                let released=delegate.dragOffset==nil && !delegate.goose.lifted
                let now=Date().timeIntervalSinceReferenceDate
                delegate.triggerHonk(now:now,force:true)
                let first=delegate.honkUntil-now>=0.84 && delegate.honkRemaining>=1
                let next=delegate.honkUntil+0.16
                delegate.updateHonk(now:next)
                let second=delegate.honkStart==next && delegate.honkUntil>next
                let ok=hits.count>5 && outside && started && held && released && first && second
                let result="V05_"+(ok ? "OK":"FAIL")+": hit pixels="+String(hits.count)+", outside="+String(outside)+", drag="+String(started && held && released)+", honk series="+String(first && second)
                try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v05-result.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            };app.run();return
        }
        if CommandLine.arguments.contains("--probe-v04") {
            // Use synthetic images and motion only. No actual cursor warp,
            // user window capture, network calls, or screen recording.
            let delegate=GooseApp();app.delegate=delegate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4){
                let image=NSImage(size:CGSize(width:260,height:160),flipped:false){r in
                    NSColor.systemGreen.setFill();NSBezierPath(rect:r).fill();return true
                }
                let asset=MemeAsset(image:image,name:"Synthetic test",sourceURL:URL(string:"https://i.imgflip.com/30b1gx.jpg")!)
                let r=GooseRemark(text:"Проверка нативного окна",meme:true,source:"test")
                let rect=CGRect(x:180,y:150,width:315,height:240)
                for _ in 0..<16{delegate.presentNativeMeme(asset,r,frame:rect,show:false)}
                let oldest=delegate.memeWindows.first
                delegate.presentNativeMeme(asset,r,frame:rect,show:false)
                let cap=delegate.memeWindows.count==16 && !delegate.memeWindows.contains(where:{$0===oldest})
                let w=delegate.memeWindows.last!
                let chrome=[NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton].allSatisfy{w.standardWindowButton($0) != nil}
                let native=w.styleMask.contains(.resizable) && !w.ignoresMouseEvents && w.level == .normal
                w.setContentSize(CGSize(width:420,height:330))
                let resized=w.contentView?.bounds.width==420
                w.close()
                let removed=delegate.memeWindows.count==15
                delegate.dismissMeme()
                let cleared=delegate.memeWindows.isEmpty
                let sm=delegate.goose
                sm.screenHeading=0;sm.walking=false;sm.lookHeading=nil
                for _ in 0..<60{sm.syncPose()}
                let anchor=sm.beakAnchor
                sm.lookHeading=1.25
                for _ in 0..<30{sm.syncPose()}
                let look=hypot(sm.beakAnchor.x-anchor.x,sm.beakAnchor.y-anchor.y)>1
                sm.thinking=true
                delegate.contextThinking=true;delegate.goose.honk=0.9
                delegate.heartStart=Date().timeIntervalSinceReferenceDate-0.4
                delegate.updateFX(now:Date().timeIntervalSinceReferenceDate)
                let effects=delegate.fxPanel.isVisible && delegate.fxPanel.ignoresMouseEvents
                let ok=cap && chrome && native && resized && removed && cleared && look && effects
                let result="V04_"+(ok ? "OK":"FAIL")+": cap="+String(cap)+", chrome="+String(chrome)+", native="+String(native)+", resized="+String(resized)+", removed="+String(removed)+", cleared="+String(cleared)+", look="+String(look)+", effects="+String(effects)
                try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-v04-result.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-antics") {
            let delegate=GooseApp();app.delegate=delegate
            var seenDown=false,seenUnder=false,seenUp=false,seenHonk=false,seenTracks=false
            var nextStage=0
            let start=Date().timeIntervalSinceReferenceDate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.35){
                delegate.layerMode=1;delegate.applyLayer()
            }
            Timer.scheduledTimer(withTimeInterval:0.05,repeats:true){timer in
                Task{@MainActor in
                    let elapsed=Date().timeIntervalSinceReferenceDate-start
                    if delegate.goose.burrow>0.3 {seenDown=true}
                    if delegate.actualUnder {seenUnder=true}
                    if seenUnder,delegate.layerTransition==nil,nextStage==0 {
                        nextStage=1;delegate.layerMode=0;delegate.applyLayer()
                    }
                    if nextStage==1,!delegate.actualUnder,delegate.layerTransition==nil {
                        seenUp=true;nextStage=2;delegate.triggerHonk(now:Date().timeIntervalSinceReferenceDate,force:true)
                        delegate.nextMud=0;delegate.muddySteps=5
                        let frame=delegate.screenFor(delegate.position).visibleFrame
                        let next=delegate.position.x>frame.midX ? delegate.position.x-180 : delegate.position.x+180
                        delegate.goal=delegate.clampGoal(P(next,delegate.position.y+35),screen:delegate.screenFor(delegate.position))
                        delegate.nextMove=Date().timeIntervalSinceReferenceDate+10
                    }
                    if delegate.goose.honk>0.1{seenHonk=true}
                    if !delegate.tracks.isEmpty{seenTracks=true}
                    if (seenDown && seenUnder && seenUp && seenHonk && seenTracks) || elapsed>7 {
                        let urls=["honk","quack"].compactMap{Bundle.main.url(forResource:$0,withExtension:"wav")}
                        let soundOK=urls.count==2 && urls.allSatisfy{((try? AVAudioPlayer(contentsOf:$0))?.duration ?? 0)>0.2}
                        let ok=seenDown && seenUnder && seenUp && seenHonk && seenTracks && soundOK
                        let result="ANTICS_"+(ok ? "OK" : "FAIL")+": burrow="+String(seenDown)+", under="+String(seenUnder)+", emerged="+String(seenUp)+", honk="+String(seenHonk)+", tracks="+String(seenTracks)+", wav="+String(soundOK)
                        try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-antics-result.txt"),atomically:true,encoding:.utf8)
                        timer.invalidate();app.terminate(nil)
                    }
                }
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-delivery") {
            let delegate=GooseApp();app.delegate=delegate
            DispatchQueue.main.asyncAfter(deadline:.now()+0.7){
                delegate.internetMemes=true;delegate.randomInternetMeme()
            }
            var stageSet=Set<String>()
            let start=Date().timeIntervalSinceReferenceDate
            Timer.scheduledTimer(withTimeInterval:0.15,repeats:true){timer in
                Task{@MainActor in
                    if let phase=delegate.journey?.phase {stageSet.insert(String(describing:phase))}
                    let done=delegate.journey==nil && delegate.memeWindows.last?.isVisible==true
                    if done || Date().timeIntervalSinceReferenceDate-start>25 {
                        let ok=done && stageSet.contains("outbound") && stageSet.contains("waiting") && stageSet.contains("returning")
                        let result="DELIVERY_"+(ok ? "OK" : "FAIL")+": stages "+stageSet.sorted().joined(separator:",")+", image card visible="+String(delegate.memeWindows.last?.isVisible==true)
                        try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-delivery-result.txt"),atomically:true,encoding:.utf8)
                        timer.invalidate();app.terminate(nil)
                    }
                }
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-meme") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                var result=""
                do {
                    let a=try await MemeProvider().fetch(category:"food ordering")
                    result="MEME_OK: "+a.name+" | "+a.sourceURL.absoluteString+" | "+String(describing:a.image.size)
                    let view=InternetMemeView(frame:CGRect(x:0,y:0,width:315,height:300))
                    view.asset=a;view.caption="Гусь нашёл мем в интернете.";view.aiSource="Демо"
                    view.frame.size=view.preferredSize()
                    if let r=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                        view.cacheDisplay(in:view.bounds,to:r)
                        try? r.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"/tmp/context-goose-internet-meme.png"))
                    }
                } catch {result="MEME_ERROR: "+String(describing:error)}
                try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-meme-result.txt"),atomically:true,encoding:.utf8)
                exit(0)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--probe-model") {
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                var result="\(GooseBrain.availabilityText()); Russian=\(GooseBrain.supportsRussian())"
                do {
                    let s=LanguageModelSession(model:SystemLanguageModel.default,instructions:"You are a friendly goose. Reply in English with one short joke.")
                    let r=try await s.respond(to:"A person looks at a pizza menu. Say a playful one-sentence joke.",options:GenerationOptions(temperature:0.7,maximumResponseTokens:100))
                    result+="\nMODEL_OK: "+r.content
                    try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-app-model-result.txt"),atomically:true,encoding:.utf8)
                    let tr=await LanguageAvailability().status(from:Locale.Language(identifier:"en"),to:Locale.Language(identifier:"ru"))
                    result+="\nTranslation EN-RU: "+String(describing:tr)
                    try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-app-model-result.txt"),atomically:true,encoding:.utf8)
                    let remark=await GooseBrain.generate(context:ScreenContext(app:"Browser",title:"Пицца и доставка",text:"Пицца, корзина, доставка еды"),forceMeme:true,spicy:true,russian:true)
                    result+="\nAPP_GENERATION: "+remark.source+" | "+remark.text
                    try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-app-model-result.txt"),atomically:true,encoding:.utf8)
                    if let image=NSImage(contentsOfFile:"/tmp/context-goose-meme.png"),
                        let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                        let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate;request.recognitionLanguages=["ru-RU","en-US"]
                        do {
                            try VNImageRequestHandler(cgImage:cg).perform([request])
                            let recognized=(request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:" ").lowercased()
                            result+="\nOCR_SYNTHETIC: "+(recognized.contains("пицц") || recognized.contains("заказыва") ? "PASS" : "NO MATCH")
                        } catch {result+="\nOCR_SYNTHETIC: ERROR"}
                    }
                } catch { result+="\nMODEL_ERROR: "+String(reflecting:error) }
                try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-app-model-result.txt"),atomically:true,encoding:.utf8)
                exit(0)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--smoke-ui") {
            let delegate=GooseApp()
            app.delegate=delegate
            // Launch the real menu/overlay entry point; no screen observation.
            DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                let visible=delegate.panel?.isVisible==true
                let saved=delegate.layerMode
                delegate.layerMode=1;delegate.setLayerNow(under:true)
                let under=delegate.panel.level.rawValue < NSWindow.Level.normal.rawValue
                delegate.layerMode=0;delegate.setLayerNow(under:false)
                let over=delegate.panel.level.rawValue > NSWindow.Level.normal.rawValue
                delegate.layerMode=saved;delegate.setLayerNow(under:saved==1)
                let ok=visible && delegate.panel?.ignoresMouseEvents==true && delegate.statusItem?.button != nil && !delegate.observing && delegate.hotkey.registered && under && over
                let result=ok ? "UI_OK: overlay visible, click-through, menu available, observation paused, global Cmd+G registered, layer above/below verified" : "UI_FAIL"
                try? result.write(to:URL(fileURLWithPath:"/tmp/context-goose-ui-result.txt"),atomically:true,encoding:.utf8)
                app.terminate(nil)
            }
            app.run();return
        }
        if CommandLine.arguments.contains("--self-test") {
            // No real screen content, permission request, or overlay. Synthetic test only.
            var checks=0
            func ensure(_ v:Bool,_ s:String){checks+=1;if !v{fputs("FAIL: \(s)\n",stderr);exit(1)}}
            ensure(ObservationUpdateContinuation.fixtureChecks(),"one-use version/path/scope/expiry-bound update continuation; OS preflight required")
            ensure(PendingObservationConsent.fixtureChecks(),"one-use screen permission consent, expiry, scope and preflight")
            ensure(!GooseBrain.shouldSkip(bundle:"com.apple.mail",title:"Inbox"),"ordinary app allowed")
            ensure(!GooseBrain.shouldSkip(bundle:"browser",title:"Sign in"),"sign-in title allowed")
            ensure(!GooseBrain.shouldSkip(bundle:"browser",title:"Site",text:"Password:"),"do not skip browser")
            ensure(!GooseBrain.shouldSkip(bundle:"browser",title:"Pizza menu"),"normal window")
            ensure(!GooseBrain.sanitize("example@example.com").contains("@"),"email redaction")
            ensure(GooseBrain.normalize("MEME|A funny goose",forceMeme:false,source:"test")?.meme==true,"meme parsing")
            ensure(GooseBrain.normalize("SAY|A funny goose",forceMeme:false,source:"test")?.meme==false,"say parsing")
            ensure(GooseBrain.normalize("",forceMeme:false,source:"test")==nil,"empty generation")
            ensure(GooseBrain.fallback(ScreenContext(app:"browser",title:"Pizza",text:"delivery"),meme:true,spicy:true).meme,"fallback")
            ensure(GooseBrain.sanitize(String(repeating:"a",count:2000),max:100).count<=100,"context bound")
            ensure(GooseBrain.category(ScreenContext(app:"Browser",title:"Заказать пиццу",text:"доставка"))=="food ordering","Russian category")
            let catsArticle=ScreenContext(app:"Chrome",title:"Статья про котиков",text:"Статья фото кошки котята мурлыкают",centerText:"Кошки любят играть, котята спят",peripheralText:"Войти настройки магазин")
            ensure(GooseBrain.evidence(catsArticle).category=="cats" && GooseBrain.evidence(catsArticle).terms==["cat"],"cat subject beats generic browser/article")
            let catsImage=ScreenContext(app:"Chrome",title:"Images",text:"Search images settings",centerText:"Search images",visualSubjects:["cat"])
            ensure(GooseBrain.category(catsImage)=="cats","visual cat beats generic photo/browser")
            ensure(GooseBrain.category(ScreenContext(app:"Browser",title:"Cute kittens",text:"article"))=="cats","English cat title")
            ensure(GooseBrain.category(ScreenContext(app:"Browser",title:"Про собак",text:"щенки любят играть"))=="dogs","Russian dog topic")
            ensure(GooseBrain.category(ScreenContext(app:"Browser",title:"Космос",text:"Планеты и галактики"))=="astronomy","non-animal subject")
            ensure(GooseBrain.category(ScreenContext(app:"Terminal",title:"Terminal",text:"cat config.json\nsource code")) != "cats","shell command is not an animal")
            ensure(GooseBrain.category(ScreenContext(app:"Browser",title:"Каталог",text:"Товар, который выбрали в каталоге")) != "cats","no Russian substring false positive")
            ensure(GooseBrain.category(ScreenContext(app:"Browser",title:"Article",text:"A long article",centerText:"A long article",peripheralText:"cat")) != "cats","peripheral incidental word ignored")
            ensure(GooseBrain.fixedVisualTags(["tabby_cat","golden_retriever","private_user_email"])==["cat","dog"],"only fixed allowlisted visual tags")
            ensure(GooseBrain.captionMatchesSubject("Гусь смотрит на котиков.",evidence:GooseBrain.evidence(catsArticle)) && !GooseBrain.captionMatchesSubject("Гусь читает статью.",evidence:GooseBrain.evidence(catsArticle)),"caption must mention recognized subject")
            ensure(!GooseBrain.captionMatchesAction("Почему кошки спят? Потому что гусь!",evidence:GooseBrain.evidence(catsArticle),tip:true) && GooseBrain.captionMatchesAction("Котикам полезно давать безопасные игрушки.",evidence:GooseBrain.evidence(catsArticle),tip:true),"topical advice rejects punchlines and accepts recommendations")
            ensure(GooseBrain.fallback(catsArticle,meme:true,spicy:true).searchTerms.first=="cat","cat fallback search priority")
            let catPayload=GooseExternalContext.request(context:ScreenContext(app:"PrivateFixtureApp",title:"Cute cat",text:"Cat SecretFixtureValue"),forceMeme:true,spicy:true,tip:false,sarcasmLevel:3)
            ensure(catPayload.evidence.terms==["cat"] && !catPayload.messages[0].content.contains("SecretFixtureValue") && !catPayload.messages[0].content.contains("PrivateFixtureApp"),"external cats context is fixed labels only")
            let goodCatURL=URL(string:"https://media.giphy.com/media/CatFixture/200.gif")!,badCatURL=URL(string:"https://media.giphy.com/media/GenericFixture/200.gif")!
            let catMatches=MemeProvider.relevantGIFs([(badCatURL,"Thinking facepalm office"),(goodCatURL,"Funny kitten thinking")],category:"cats",terms:["cat","thinking"])
            ensure(catMatches.count==1 && catMatches[0].url==goodCatURL,"cat media requires actual subject, not reaction only")
            ensure(MemeProvider.publicSearchURL(terms:["cat","thinking"])?.path=="/search/cat-thinking" && MemeProvider.safePublicPage(MemeProvider.gifFeed(category:"cats")),"fixed subject search is permitted")
            ensure(GooseBrain.containsCyrillic("привет") && !GooseBrain.containsCyrillic("hello"),"locale detection")
            ensure(MemeProvider.safeImageURL("https://i.imgflip.com/30b1gx.jpg") != nil,"validated CDN")
            ensure(MemeProvider.safeImageURL("https://example.com/30b1gx.jpg")==nil,"foreign host rejected")
            ensure(MemeProvider.safeImageURL("https://i.imgflip.com/file.jpg?secret=1")==nil,"query rejected")
            let j=MemeJourney.make(screen:CGRect(x:0,y:0,width:1200,height:900),position:P(90,150),goose:CGSize(width:180,height:145),remark:GooseRemark(text:"demo",meme:true,source:"test"),now:0)
            ensure(j.side == -1 && j.exit.x < -180,"goose exits past edge")
            let dest=j.destination(goose:CGSize(width:180,height:145),card:CGSize(width:315,height:280))
            ensure(j.cardOrigin(position:dest,goose:CGSize(width:180,height:145),card:CGSize(width:315,height:280)).x>=0,"card visible on return")
            let pull=PullPlan.create(at:P(200,400),in:CGRect(x:0,y:0,width:1000,height:800),time:10)
            ensure(pull.point(at:10)==pull.origin && pull.point(at:16)==pull.end,"bounded pull interpolation")
            ensure(hypot(pull.end.x-pull.origin.x,pull.end.y-pull.origin.y)<=800.01 && pull.duration>=1 && pull.duration<=5,"bounded distance and duration")
            ensure(GooseApp.quartzTarget(currentApp:P(100,100),currentQuartz:P(100,700),target:P(110,130))==P(110,670),"quartz coordinates")
            let b=BurrowTransition(under:true,start:10)
            ensure(b.depth(10)==0 && b.depth(10+b.duration/2)>0.99 && b.depth(10+b.duration+0.01)==0,"burrow curve")
            ensure(SpeechBubbleView.sizeFor("Hello").width>=112,"speech bubble sizing")
            ensure(SpeechBubbleView.sizeFor(String(repeating:"word ",count:40)).width<=254,"speech bubble width")
            ensure(j.motion.curve.points.count>=100 && j.motion.curve.points.last==j.exit,"continuous scamper curve")
            ensure(GooseDeliveryExit.fixtureChecks(),"smooth variable delivery curves and real exposed monitor edges")
            ensure(GooseMudPanic.fixtureChecks(),"fresh mud panic, smooth bounded evasion, pursuit timeout and cooldown")
            ensure(GooseEdgeHide.fixtureChecks(),"bounded hide and peek, exposed edge routing and early return")
            ensure(pull.point(at:10+pull.duration+0.01)==pull.end,"pull reaches full destination")
            ensure(GooseGesture.reaction(roll:0.1,prank:true) == .grab,"teasing grab")
            ensure(GooseGesture.reaction(roll:0.1,prank:false) != .grab,"grab opt in")
            ensure(GooseGesture.reaction(roll:0.45,prank:true) == .flee,"teasing flee")
            ensure(GooseGesture.reaction(roll:0.95,prank:true) == .hearts,"teasing hearts")
            var gesture=GooseGesture()
            _=gesture.sample(now:0,mouse:P(0,0),near:true)
            var triggered=false
            for i in 1...12 {if gesture.sample(now:Double(i)/60,mouse:P(CGFloat(i%2)*35,0),near:true){triggered=true}}
            ensure(triggered,"quick nearby movement")
            ensure(!gesture.sample(now:6,mouse:P(900,0),near:false),"no distant trigger")
            let windows:[[String:Any]]=[
                [kCGWindowOwnerPID as String:2,kCGWindowLayer as String:0,kCGWindowNumber as String:4],
                [kCGWindowOwnerPID as String:1,kCGWindowLayer as String:5,kCGWindowNumber as String:5],
                [kCGWindowOwnerPID as String:1,kCGWindowLayer as String:0,kCGWindowNumber as String:7],
                [kCGWindowOwnerPID as String:1,kCGWindowLayer as String:0,kCGWindowNumber as String:8]]
            ensure(ScreenObserver.FocusMemory.fixtureChecks(),"own focus preserves exact external identity; exclusions invalidate")
            ensure(ScreenObserver.frontNormalWindow(pid:1,windows:windows)?.id==7,"active window exact ID and front-to-back")
            ensure(ScreenObserver.frontNormalWindow(pid:3,windows:windows)==nil,"no fallback to unrelated window")
            let small:[String:Any]=[kCGWindowOwnerPID as String:1,kCGWindowLayer as String:0,kCGWindowNumber as String:3,kCGWindowBounds as String:["Width":1,"Height":1]]
            ensure(ScreenObserver.frontNormalWindow(pid:1,windows:[small]+windows)?.id==7,"Chrome helper window ignored")
            ensure(!GooseBrain.shouldSkip(bundle:"com.google.Chrome",title:"Pizza menu",text:"Sign in"),"normal Chrome navigation allowed")
            ensure(!GooseBrain.shouldSkip(bundle:"com.google.Chrome",title:"Sign in"),"Chrome login title allowed")
            ensure(GooseBrain.shouldSkip(bundle:"com.apple.systempreferences",title:"Settings"),"system settings excluded")
            ensure(GooseBrain.shouldSkip(bundle:"com.google.Chrome",title:"Settings - Google Chrome"),"browser settings excluded")
            ensure(!GooseBrain.sanitize("Password:\nsecret123\nPizza menu").contains("secret123"),"credential field redacted")
            ensure((9.5...10.5).contains(GooseApp.gaitDelta(distance:82,width:144)),"restored natural cadence plus 10 percent")
            ensure(GooseApp.gaitDelta(distance:0,width:144)==0,"no sliding gait when stationary")
            ensure(GooseScreenMotion.fixtureChecks(),"safe origins and continuous paths across connected displays")
            ensure(MemeProvider.safeGIFURL("https://media2.giphy.com/media/ABC123/200.gif") != nil,"GIPHY public media URL")
            ensure(MemeProvider.safeGIFURL("https://evil.giphy.com/media/ABC123/200.gif")==nil,"reject non-media host")
            ensure(MemeProvider.safeGIFURL("https://media2.giphy.com/media/ABC123/200.gif?x=1")==nil,"reject query")
            let html=#"<img class="giphy-gif-img " src="https://media2.giphy.com/media/ABC123/200.gif" alt="Happy dog GIF"/>"#
            ensure(MemeProvider.publicTrendingGIFs(html).count==1,"public GIF markup parser")
            ensure(MemeProvider.publicTrendingGIFs(html.replacingOccurrences(of:"Happy dog",with:"Nude")).isEmpty,"skip inappropriate metadata")
            for _ in 0..<20 {let plan=PullPlan.create(at:P(200,400),in:CGRect(x:0,y:0,width:1000,height:800),time:10);ensure((1...5).contains(plan.duration),"pull duration range")}
            ensure(GooseFrequency.chaos.range==10...30 && GooseFrequency.calm.range==600...1800,"frequency endpoints")
            ensure(GooseFrequency.frequent.range==30...90 && GooseFrequency.moderate.range==45...240 && GooseFrequency.rare.range==120...480 && GooseFrequency.quiet.range==300...900,"frequency ranges")
            ensure(GooseApp.cadence(distance:420,width:144,dt:1.0/60)<=0.334,"no animation alias at fast speed")
            ensure(MemeProvider.gifFeed(category:"food ordering").path=="/explore/food","fixed contextual GIF route")
            ensure(MemeProvider.gifFeed(category:"secret personal context").path=="/trending-gifs","unrecognized context not sent")
            let plans=(0..<30).map{_ in PullPlan.create(at:P(500,400),in:CGRect(x:0,y:0,width:1800,height:1000),time:10)}
            ensure(plans.allSatisfy{p in let distance=hypot(p.end.x-p.origin.x,p.end.y-p.origin.y);return distance>=99.99 && distance<=800.01 && abs(p.duration-max(1,min(5,Double(distance/160))))<0.001},"distance-based bounded pull")
            ensure(Goose3DView.canTrack(relative:2.45,wasTracking:true) && !Goose3DView.canTrack(relative:2.45,wasTracking:false),"gaze hysteresis")
            ensure(!Goose3DView.canTrack(relative:.pi,wasTracking:true),"rear gaze stops")
            ensure(GooseGesture.reaction(roll:0.30,prank:true) != .grab,"nearby grab reduced")
            var q=GooseActionQueue()
            q.push(.comment,manual:false);q.push(.randomMeme,manual:false);q.push(.joke,manual:false)
            ensure(q.count==2,"coalesce timed text")
            q.push(.note,manual:true);q.push(.trendingGIF,manual:true)
            ensure(q.pop()?.action == .note && q.pop()?.action == .trendingGIF,"manual FIFO precedes timed")
            ensure(q.pop()?.action == .comment && q.pop()?.action == .randomMeme && q.isEmpty,"timed FIFO preserved")
            ensure(Goose3DView.canTrack(relative:1.70,wasTracking:false),"extended neck gaze arc")
            let rows=(0..<120).map{["https://giphy.com/gifs/goose-ABC"+String($0),"Goose"]}
            ensure(PublicTrendingPage.ranked(rows).count==100,"first 100 unique public ranking")
            ensure(PublicTrendingPage.ranked(rows).first?.0.absoluteString.hasSuffix("ABC0/200.gif")==true,"rank order preserved")
            ensure(PublicTrendingPage.id(link:"https://evil.example/gifs/ABC12")==nil,"reject foreign ranking URL")
            ensure(ScreenObserver.WindowIdentity(pid:5,id:7).displayID==nil,"default window scope")
            ensure(ScreenObserver.WindowIdentity(pid:5,id:7,displayID:9).displayID==9,"explicit display identity")
            ensure(!GooseApp.choosesContext(1,observing:false,roll:0) && GooseApp.choosesContext(1,observing:true,roll:1),"context-only gated")
            ensure(GooseApp.choosesContext(2,observing:true,roll:0.2) && !GooseApp.choosesContext(2,observing:true,roll:0.9),"mixed scheduling")
            q.push(.tip,manual:false);q.push(.comment,manual:false);q.push(.randomTip,manual:false)
            ensure(q.count==2,"independent advice queue")
            q.push(.contextMeme,manual:false);q.push(.contextGIF,manual:false);q.push(.trendingGIF,manual:false)
            ensure(q.count==4,"independent meme and GIF queue")
            let profiles=(0...5).map(GooseTemperament.init)
            ensure(profiles.map{$0.frequency.rawValue}==[5,4,3,2,1,0],"activity frequency direction")
            ensure(profiles.first!.sleepInterval.upperBound<profiles.last!.sleepInterval.lowerBound,"sleep less often at high activity")
            ensure(profiles.first!.prankInterval.lowerBound>profiles.last!.prankInterval.upperBound,"prank interval scales")
            ensure(GooseDismissalReaction.fixtureChecks(),"dismissal reaction gated, temperament scales, safe delay, expiry and cooldown")
            ensure(profiles.first!.movementInterval.lowerBound>profiles.last!.movementInterval.upperBound,"movement interval scales")
            ensure(profiles.first!.muddyInterval.lowerBound>profiles.last!.muddyInterval.upperBound,"mud interval scales")
            ensure(!GooseApp.choosesContext(2,observing:true,roll:0.5,attention:0) && GooseApp.choosesContext(2,observing:true,roll:0.5,attention:5),"attentiveness affects mixed only")
            ensure(!GooseApp.choosesContext(2,observing:false,roll:0,attention:5),"no observation means random even at oversight")
            ensure(GooseApp.choosesContext(1,observing:true,roll:0.99,attention:0),"context-only overrides temperament")
            ensure(!GooseApp.choosesContext(0,observing:true,roll:0,attention:5),"random-only advice never reads context")
            for base in GooseFrequency.allCases {
                for preferred in 1...4 {
                    let chosen=GooseApp.prioritizedFrequency(base:base,manual:.quiet,mode:0,priority:preferred,family:preferred)
                    let others=(1...4).filter{$0 != preferred}.map{GooseApp.prioritizedFrequency(base:base,manual:.quiet,mode:0,priority:preferred,family:$0)}
                    ensure(others.allSatisfy{$0.rawValue>chosen.rawValue},"content priority favors chosen family at every temperament")
                }
                ensure((1...4).allSatisfy{GooseApp.prioritizedFrequency(base:base,manual:.rare,mode:0,priority:0,family:$0)==base},"balanced priority preserves temperament")
                ensure((0...4).allSatisfy{GooseApp.prioritizedFrequency(base:base,manual:.calm,mode:1,priority:$0,family:2) == .calm},"manual frequency ignores content priority")
            }
            ensure(GooseApp.independentPriorityFrequency(base:.moderate,manual:.calm,mode:0,priority:4) == .chaos && GooseApp.independentPriorityFrequency(base:.moderate,manual:.calm,mode:0,priority:0) == .quiet,"independent high and low family priorities")
            ensure(GooseApp.independentPriorityFrequency(base:.moderate,manual:.rare,mode:1,priority:4) == .rare && GooseApp.independentPriorityFrequency(base:.chaos,manual:.rare,mode:0,priority:0) == .moderate,"manual priority separation and clamp")
            ensure(GooseAIBackend.migrationFixtureChecks(),"legacy AI preference removed; other preferences preserved")
            ensure(GooseProviderStore.fixtureChecks(),"compatible provider profiles, private credentials, migration and URL policy")
            ensure(GooseChatGPT.fixtureChecks(),"official OAuth PKCE, JWT, scope, SSE and credential safety fixtures")
            ensure(GooseExternalContext.fixtureChecks(),"external context payload only fixed tags; response privacy validation")
            ensure(GooseApp.clampSoundVolume(-1)==0 && GooseApp.clampSoundVolume(2)==1 && GooseApp.clampSoundVolume(0.42)==0.42 && GooseApp.clampSoundVolume(.nan)==1,"safe master sound volume bounds")
            ensure((0...5).map{GooseApp.migratedPlumageIndex($0,version:1)} == [0,1,2,3,5,0] && (0...5).map{GooseApp.migratedPlumageIndex($0,version:2)} == Array(0...5),"old black preserved and removed blue returns to white")
            ensure(GooseApp.migratedPlumageIndex(6,version:2)==6,"new Mandarin duck keeps independent palette index")
            ensure(GooseSetupDraft.selfTest(),"first-run draft persistence and feature selections")
            ensure(GooseGraphicsPreset.all.map{$0.resolution}==[50,100,100,125,150] && GooseGraphicsPreset.all.map{$0.shadow}==[0,1,3,4,4] && GooseGraphicsPreset.all.map{$0.antialias}==[0,0,1,1,2],"five graphics presets use exact requested quality")
            ensure(GooseBodyStyle.livingPresets.count==8 && GooseBodyStyle.custom.rawValue==8 && GooseCustomBody(size:9,age:9,plumpness:9,neck:9).isSage,"custom goose dimensions and stable original body IDs")
            ensure(GooseRubberSize.names.count==10 && GooseRubberSize.clamp(-1)==0 && GooseRubberSize.clamp(12)==9 && abs(GooseRubberSize.factor(4)-1)<0.0001 && (0..<9).allSatisfy{GooseRubberSize.factor($0)<GooseRubberSize.factor($0+1)},"ten independent rubber duck sizes with unchanged default")
            ensure(GooseBodyStyle.migrated(nil,legacy:0.70) == .young && GooseBodyStyle.migrated(nil,legacy:1) == .adult && GooseBodyStyle.migrated(nil,legacy:1.6) == .giant && GooseBodyStyle.migrated(5,legacy:1) == .rubber,"size migration preserves approximate scale and rigid toy selection")
            ensure(GooseApp.clampedOutline(-2)==0 && GooseApp.clampedOutline(40)==12,"outline clamps to 0–12 px")
            ensure(GooseApp.clampedAntialias(-1)==0 && GooseApp.clampedAntialias(12)==2,"antialias clamps to available levels")
            ensure(GooseApp.clampedRenderResolution(1)==50 && GooseApp.clampedRenderResolution(150)==150 && GooseApp.clampedRenderResolution(300)==150,"render resolution clamps to supported interval")
            let mallardHead=Goose3DView.plumageRGB(index:3,spine:11,side:0.5),mallardRing=Goose3DView.plumageRGB(index:3,spine:8.86,side:0.5),mallardBody=Goose3DView.plumageRGB(index:3,spine:3,side:0.5)
            ensure(mallardHead.y>mallardHead.x*2 && mallardRing.x>0.9 && mallardRing.y>0.9 && mallardBody.x>0.5,"mallard green head, white ring and gray-brown body")
            let canadaNeck=Goose3DView.plumageRGB(index:4,spine:8,side:0.5),canadaCheek=Goose3DView.plumageRGB(index:4,spine:11.23,side:0.45)
            ensure(canadaNeck.x<0.2 && canadaCheek.x>0.9 && Goose3DView.plumageNames.count==7,"Canada goose black neck and white cheeks")
            ensure(Goose3DView.rubberColors.count==12 && Goose3DView.rubberNames.count==12 && RubberPattern.allCases.map{$0.colorCount}==[0,1,1,1,2,3,1,2,1,2],"twelve rubber shades and five patterns with bounded custom color slots")
            ensure(GooseHatSort.fixtureChecks(),"rarity and price sorting and new prices")
            ensure(GooseHat.allCases.filter{$0.isTF2}.count==9 && GooseHat.crown.price==6666,"nine TF2-inspired accessories and crown pricing")
            ensure(GooseWakeTrail.fixtureChecks(),"rubber duck directional bounded wake, fade and teleport reset")
            ensure(GooseUpdateCheckPolicy.interval==3600 && GooseUpdateCheckPolicy.isSkipped(GooseUpdateVersion("0.21.1")!,stored:"0.21.1") && !GooseUpdateCheckPolicy.isSkipped(GooseUpdateVersion("0.21.2")!,stored:"0.21.1"),"hourly update polling and exact skip-version policy")
            ensure(GooseIdleMotion.fixtureChecks(),"five bounded idle bone animations")
            ensure(GooseFireworksPlan.fixtureChecks(),"rarity fireworks count and timing")
            ensure(GooseGachaReelPlan.fixtureChecks(),"gacha reel monotonic easing, exact winning center and exhausted tiers")
            ensure(GooseGachaRock.fixtureChecks(),"gacha base-anchored rocking projection")
            if ProcessInfo.processInfo.environment["GOOSE_HAT_ASSET_DIR"] != nil || Bundle.main.url(forResource:"Hat-1",withExtension:"hat",subdirectory:"Hats3D") != nil {
                ensure(GooseHatMeshLibrary.catalogueFixtureChecks(),"all 53 Blender meshes decode and preserve crown-relative bounds")
                ensure(GooseHatMeshLibrary.directionalFixtureChecks(),"forward-facing goggles, eyes and badges, backward Santa tail, platform-free tall bunny ears")
            }
            ensure(GooseWallet.gachaFixtureChecks(),"gacha exact rarity odds, no duplicates, atomic debit, persistent last reward, exhausted pool")
            ensure(GooseStatistics.fixtureChecks(),"local-only statistics, duration guards, footsteps, actual events, persistence, and no backfill")
            ensure(GooseWallet.fixtureChecks(),"quackcoins, persistent ownership, idempotent purchases and passive time")
            ensure(GooseBodyStyle.tiny.tempo>1 && GooseBodyStyle.giant.tempo<1 && GooseBodyStyle.adult.tempo==1,"small and large geese have distinct animation tempos")
            ensure(GooseApp.idleRoutineInterval(level:2)==35...95 && GooseApp.idleRoutineInterval(level:0).lowerBound>GooseApp.idleRoutineInterval(level:5).lowerBound,"idle routine frequency varies with temperament")
            ensure(GooseChatDance.fixtureChecks(),"bounded stationary chat dance")
            ensure(GooseChatModel.fixtureChecks(),"draw intent and chat instructions")
            ensure(GooseConversationStore.fixtureChecks(),"legacy archive and image attachment roundtrip")
            ensure(GooseRichTextFixtures.failures().isEmpty,"Markdown/code source preservation, lexer and preview safety")
            print("PASS \(checks)/\(checks); \(GooseBrain.availabilityText())")
            return
        }
        if CommandLine.arguments.contains("--probe-caption") {
            app.setActivationPolicy(.prohibited)
            let canvas=NSImage(size:NSSize(width:680,height:360),flipped:false){rect in
                NSColor(calibratedRed:0.65,green:0.80,blue:0.85,alpha:1).setFill();rect.fill();return true
            }
            let view=InternetMemeView(frame:CGRect(x:0,y:0,width:690,height:410))
            view.asset=MemeAsset(image:canvas,name:"Synthetic",sourceURL:URL(string:"https://i.imgflip.com/test.jpg")!)
            view.parody=true;view.caption="ПЯТЬ МИНУТ БЕЗ ХАОСА\nНЕ СЕГОДНЯ"
            if let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds){
                view.cacheDisplay(in:view.bounds,to:rep)
                try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"/tmp/goose-v10-caption.png"))
            }
            return
        }
        if CommandLine.arguments.contains("--render-preview") {
            app.setActivationPolicy(.prohibited)
            let view=GooseView(frame:CGRect(x:0,y:0,width:540,height:435));view.walking=true;view.phase=0.4
            let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:rep)
            let dest=URL(fileURLWithPath:"/tmp/context-goose-preview.png")
            try! rep.representation(using:.png,properties:[:])!.write(to:dest)
            let note=RemarkView(frame:CGRect(x:0,y:0,width:304,height:178))
            note.remark=GooseRemark(text:"Ты заказываешь пиццу? Одобряю стратегию округления.",meme:true,source:"Демо · без доступа к экрану")
            let r=note.bitmapImageRepForCachingDisplay(in:note.bounds)!
            note.cacheDisplay(in:note.bounds,to:r)
            try! r.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/tmp/context-goose-meme.png"))
            let sample="Я не мешаю. Просто распределяю хаос."
            let speech=SpeechBubbleView(frame:CGRect(origin:.zero,size:SpeechBubbleView.sizeFor(sample)));speech.text=sample;speech.tailX=23
            if let bitmap=speech.bitmapImageRepForCachingDisplay(in:speech.bounds) {
                speech.cacheDisplay(in:speech.bounds,to:bitmap)
                try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"/tmp/context-goose-speech.png"))
            }
            print("preview rendered")
            return
        }
        let delegate=GooseApp()
        app.delegate=delegate
        app.run()
    }
}
