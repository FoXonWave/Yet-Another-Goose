import Foundation

/// Only anonymous counters and durations are persisted. No screen content,
/// coordinates, window identity, transcripts, or provider data enter here.
enum GooseContentKind:Equatable {
    case joke,meme,gif,advice
    /// A caption or text-only fallback cannot be a visual meme or GIF.
    var textRepresentation:Self {self == .advice ? .advice:.joke}
    static func displayed(_ requested:Self,hasImage:Bool,animated:Bool)->Self {
        hasImage ? (animated ? .gif:.meme):requested.textRepresentation
    }
}

struct GooseStatisticsSnapshot:Codable,Equatable {
    var runtime:Double=0
    var visible:Double=0
    var sleepTime:Double=0
    var walkingDistance:Double=0
    var swimmingDistance:Double=0
    var hatWear:[Int:Double]=[:]
    var steps=0
    var muddySteps=0
    var naps=0
    var cursorThefts=0
    var jokes=0
    var memes=0
    var gifs=0
    var advice=0
    var deliveries=0
    var honks=0
    var boomboxes=0

    var favoriteHatID:Int? {
        hatWear.filter{$0.value>=1}.sorted {a,b in
            a.value == b.value ? a.key < b.key:a.value>b.value
        }.first?.key
    }
    var contentCount:Int {jokes+memes+gifs+advice}
    var awake:Double {max(0,visible-sleepTime)}
    mutating func sanitize() {
        func duration(_ t:Double)->Double {t.isFinite ? max(0,min(1e14,t)):0}
        runtime=duration(runtime);visible=min(runtime,duration(visible));sleepTime=min(visible,duration(sleepTime))
        walkingDistance=duration(walkingDistance);swimmingDistance=duration(swimmingDistance)
        hatWear=hatWear.filter{$0.key>0 && $0.value.isFinite && $0.value>0}.mapValues{min(visible,$0)}
        steps=max(0,min(Int.max/16,steps));muddySteps=max(0,min(Int.max/16,muddySteps));naps=max(0,min(Int.max/16,naps))
        cursorThefts=max(0,min(Int.max/16,cursorThefts));jokes=max(0,min(Int.max/16,jokes));memes=max(0,min(Int.max/16,memes))
        gifs=max(0,min(Int.max/16,gifs));advice=max(0,min(Int.max/16,advice));deliveries=max(0,min(Int.max/16,deliveries))
        honks=max(0,min(Int.max/16,honks));boomboxes=max(0,min(Int.max/16,boomboxes))
    }
}

@MainActor final class GooseStatistics {
    static let key="gooseStatisticsV1"
    private let prefs:UserDefaults
    private let recording:Bool
    private(set) var snapshot=GooseStatisticsSnapshot()
    private var previousUptime:Double?
    private var elapsedSinceCheckpoint:Double=0
    private var dirty=false

    init(prefs:UserDefaults,recording:Bool=true) {
        self.prefs=prefs;self.recording=recording
        if recording,let data=prefs.data(forKey:Self.key),let saved=try? JSONDecoder().decode(GooseStatisticsSnapshot.self,from:data) {
            snapshot=saved;snapshot.sanitize()
        }
    }
    /// Monotonic samples from the live timer. Suspended computers and large
    /// stalls provide no trustworthy data and never add hours to a nap/hat.
    func clock(now:Double,visible:Bool,sleeping:Bool,wornHat:Int?) {
        guard recording,now.isFinite else{return}
        let previous=previousUptime
        previousUptime=now
        guard let previous else{return}
        let dt=now-previous
        guard dt>0,dt<=2.5 else {flush();return}
        snapshot.runtime+=dt
        if visible {
            snapshot.visible+=dt
            if sleeping {snapshot.sleepTime+=dt}
            if let wornHat,wornHat>0 {snapshot.hatWear[wornHat,default:0]+=dt}
        }
        dirty=true;elapsedSinceCheckpoint+=dt
        if elapsedSinceCheckpoint>=15 {flush()}
    }
    func suspend() {previousUptime=nil;flush()}
    /// Moving pet, not cursor drag, monitor repairs or window teleports.
    /// A phase crossing is a real touchdown of either gait leg: stance
    /// begins at zero in a forward gait, at 58% of a reversed gait.
    func locomotion(distance:Double,dt:Double,swimming:Bool,oldPhase:Double,newPhase:Double) {
        guard recording,dt.isFinite,distance.isFinite,dt>0,dt<=0.1,distance>0.001,distance<=max(2,dt*700) else{return}
        if swimming {snapshot.swimmingDistance+=distance}
        else {
            snapshot.walkingDistance+=distance
            let changes=Self.footfalls(old:oldPhase,new:newPhase)
            increment(\.steps,by:changes)
        }
        dirty=true
    }
    static func footfalls(old:Double,new:Double)->Int {
        guard old.isFinite,new.isFinite,abs(new-old)<=2*Double.pi,abs(old)<1e12 else{return 0}
        // The legs are offset by pi, so one touchdown every pi radians.
        let offset=new>=old ? 0:2*Double.pi*0.58
        let a=(old-offset)/Double.pi,b=(new-offset)/Double.pi
        let count=new>=old ? floor(b)-floor(a):ceil(a)-ceil(b)
        return max(0,min(2,Int(count)))
    }
    private func increment(_ key:WritableKeyPath<GooseStatisticsSnapshot,Int>,by amount:Int=1) {
        guard recording,amount>0 else{return}
        snapshot[keyPath:key]=min(Int.max/16,snapshot[keyPath:key]+amount);dirty=true
    }
    func dirtyFootprint(){increment(\.muddySteps)}
    func beganNap(){increment(\.naps)}
    func stoleCursor(){increment(\.cursorThefts)}
    func honked(){increment(\.honks)}
    func boombox(){increment(\.boomboxes)}
    func delivered(_ kind:GooseContentKind,window:Bool) {
        guard recording else{return}
        switch kind {case .joke:increment(\.jokes);case .meme:increment(\.memes);case .gif:increment(\.gifs);case .advice:increment(\.advice)}
        if window {increment(\.deliveries)}
    }
    func flush() {
        guard recording,dirty else{return}
        if let data=try? JSONEncoder().encode(snapshot) {
            prefs.set(data,forKey:Self.key);dirty=false;elapsedSinceCheckpoint=0
        }
    }
    static func fixtureChecks()->Bool {
        let name="dev.foxonwave.goose.stats-fixture."+UUID().uuidString
        guard let prefs=UserDefaults(suiteName:name) else{return false}
        defer{prefs.removePersistentDomain(forName:name)}
        let stats=GooseStatistics(prefs:prefs)
        guard stats.snapshot==GooseStatisticsSnapshot(),prefs.data(forKey:key)==nil,
              GooseContentKind.displayed(.gif,hasImage:false,animated:false) == .joke,
              GooseContentKind.displayed(.meme,hasImage:false,animated:false) == .joke,
              GooseContentKind.displayed(.advice,hasImage:false,animated:false) == .advice,
              GooseContentKind.displayed(.meme,hasImage:true,animated:true) == .gif,
              GooseContentKind.displayed(.gif,hasImage:true,animated:false) == .meme else{return false}
        stats.clock(now:100,visible:true,sleeping:false,wornHat:1)
        stats.clock(now:101,visible:true,sleeping:false,wornHat:1)
        stats.clock(now:102,visible:true,sleeping:true,wornHat:1)
        stats.clock(now:103,visible:false,sleeping:false,wornHat:1)
        stats.clock(now:104,visible:true,sleeping:false,wornHat:nil) // trial excluded
        stats.clock(now:1000,visible:true,sleeping:true,wornHat:2) // system suspension
        stats.clock(now:1001,visible:true,sleeping:false,wornHat:2)
        guard stats.snapshot.runtime==5,stats.snapshot.visible==4,stats.snapshot.sleepTime==1,stats.snapshot.awake==3,stats.snapshot.hatWear==[1:2,2:1],stats.snapshot.favoriteHatID==1 else{return false}
        stats.locomotion(distance:2,dt:0.03,swimming:false,oldPhase:3,newPhase:3.2)
        stats.locomotion(distance:2,dt:0.03,swimming:false,oldPhase:3.7,newPhase:3.5)
        stats.locomotion(distance:5,dt:0.03,swimming:true,oldPhase:3,newPhase:3.2)
        stats.locomotion(distance:3000,dt:0.03,swimming:false,oldPhase:0,newPhase:0.2)
        stats.locomotion(distance:0,dt:0.03,swimming:false,oldPhase:3,newPhase:3.2)
        stats.dirtyFootprint();stats.beganNap();stats.stoleCursor();stats.honked();stats.boombox()
        stats.delivered(.joke,window:false);stats.delivered(.advice,window:true);stats.delivered(.gif,window:true);stats.delivered(.meme,window:true)
        guard stats.snapshot.steps==2,stats.snapshot.walkingDistance==4,stats.snapshot.swimmingDistance==5,stats.snapshot.muddySteps==1,
              stats.snapshot.naps==1,stats.snapshot.cursorThefts==1,stats.snapshot.honks==1,stats.snapshot.boomboxes==1,
              stats.snapshot.contentCount==4,stats.snapshot.jokes==1,stats.snapshot.memes==1,stats.snapshot.gifs==1,stats.snapshot.advice==1,stats.snapshot.deliveries==3 else{return false}
        stats.flush()
        let restored=GooseStatistics(prefs:prefs)
        guard restored.snapshot==stats.snapshot else{return false}
        restored.clock(now:9000,visible:true,sleeping:false,wornHat:1)
        restored.clock(now:9001,visible:true,sleeping:false,wornHat:1)
        restored.suspend();restored.clock(now:9900,visible:true,sleeping:true,wornHat:1)
        guard restored.snapshot.runtime==6,restored.snapshot.hatWear[1]==3,restored.snapshot.sleepTime==1 else{return false}
        let frozen=GooseStatistics(prefs:prefs,recording:false)
        frozen.delivered(.joke,window:true);frozen.clock(now:1,visible:true,sleeping:false,wornHat:1);frozen.flush()
        return frozen.snapshot==GooseStatisticsSnapshot() && GooseStatistics(prefs:prefs).snapshot==restored.snapshot
    }
}
