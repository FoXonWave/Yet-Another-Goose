import AppKit
import SwiftUI
import Combine
import SceneKit
import Metal

extension GooseRarity {
    var tint:Color {Color(red:Double((colorHex>>16)&255)/255,green:Double((colorHex>>8)&255)/255,blue:Double(colorHex&255)/255)}
}
enum GooseGachaPhase:Int {
    case idle,paying,spinning,dropping,lifting,opening,revealed
    var rolling:Bool {self != .idle && self != .revealed}
    var showingReel:Bool {self == .spinning || self == .dropping}
}

struct GooseGachaMachineIcon:View {
    var body:some View {
        if let url=Bundle.main.url(forResource:"GachaMachine",withExtension:"png"),let art=NSImage(contentsOf:url){
            Image(nsImage:art).resizable().scaledToFit().frame(width:62,height:62)
        }else{
            Image(systemName:"shippingbox.fill").font(.system(size:36)).foregroundStyle(.teal).frame(width:62,height:62)
        }
    }
}

@MainActor private final class GooseGachaPresentation:ObservableObject {
    @Published var phase:GooseGachaPhase
    @Published var prize:GooseHat?
    @Published var balance:Int
    @Published var owned:[Int]
    @Published var last:GooseHat?
    @Published var reel:GooseGachaReelPlan?
    @Published var reelStart:Date?
    @Published var instantReveal=false
    @Published var fireworksStart:Date?
    var task:Task<Void,Never>?
    var fireworksTask:Task<Void,Never>?
    var fireworksStarted=false
    func resetFireworks(){
        fireworksTask?.cancel();fireworksTask=nil;fireworksStart=nil;fireworksStarted=false
    }
    func launchFireworks(rarity:GooseRarity){
        guard !fireworksStarted else{return}
        fireworksStarted=true;fireworksStart=Date()
        fireworksTask=Task{@MainActor [weak self] in
            do {try await Task.sleep(for:.seconds(GooseFireworksPlan(rarity:rarity).duration))} catch {return}
            guard !Task.isCancelled else{return}
            self?.fireworksStart=nil;self?.fireworksTask=nil
        }
    }
    init(balance:Int,owned:[Int],last:GooseHat?,phase:GooseGachaPhase,prize:GooseHat?){
        self.balance=balance;self.owned=owned;self.last=last;self.phase=phase;self.prize=prize
    }
}

// Isolated images of the authored 3D hats. The reel never renders a new
// SceneKit scene for every moving card.
@MainActor private enum GooseReelArt {
    static let hats:[GooseHat:NSImage]=Dictionary(uniqueKeysWithValues:GooseHat.allCases.compactMap { hat in
        guard let url=Bundle.main.url(forResource:"GachaHat-\(hat.rawValue)",withExtension:"png"),
              let image=NSImage(contentsOf:url) else{return nil}
        return (hat,image)
    })
}
private struct GooseReelCapsule:View {
    let hat:GooseHat
    let selected:Bool
    var body:some View {
        ZStack {
            Circle().fill(.white.opacity(0.04))
            Circle().fill(LinearGradient(colors:[.white.opacity(0.25),.clear,.white.opacity(0.07)],startPoint:.topLeading,endPoint:.bottomTrailing))
            Circle().strokeBorder(.white.opacity(0.34),lineWidth:1)
            if let art=GooseReelArt.hats[hat] {
                Image(nsImage:art).resizable().scaledToFit().frame(width:45,height:41).offset(y:-3)
            }
            Circle().fill(LinearGradient(colors:[hat.rarity.tint,hat.rarity.tint.opacity(0.65)],startPoint:.top,endPoint:.bottomTrailing))
                .mask(alignment:.bottom){Rectangle().frame(height:23)}
            Capsule().fill(hat.rarity.tint.opacity(0.96)).frame(width:47,height:3).offset(y:0)
            Circle().strokeBorder(.white.opacity(0.24),lineWidth:1)
        }.frame(width:51,height:51)
         .shadow(color:hat.rarity.tint.opacity(selected ? 0.55:0.1),radius:selected ? 10:3)
    }
}
private struct GooseRarityReel:View {
    let plan:GooseGachaReelPlan
    let started:Date
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/30)) { timeline in
            let elapsed=timeline.date.timeIntervalSince(started)
            let position=plan.position(elapsed:elapsed)
            let centered=plan.centered(elapsed:elapsed)
            VStack(spacing:5){
                ZStack {
                    RoundedRectangle(cornerRadius:12).fill(.black.opacity(0.82))
                    GeometryReader { geometry in
                        let stride:CGFloat=92
                        let count=Int(geometry.size.width/stride/2)+2
                        let middle=Int(position.rounded())
                        let lo=max(0,middle-count)
                        let hi=min(plan.hats.count-1,middle+count)
                        ForEach(lo...hi,id:\.self){index in
                            let hat=plan.hats[index]
                            VStack(spacing:2){
                                GooseReelCapsule(hat:hat,selected:index==middle)
                                RoundedRectangle(cornerRadius:2).fill(hat.rarity.tint).frame(height:4).padding(.horizontal,8)
                            }
                            .padding(5)
                            .frame(width:84,height:70)
                            .background(hat.rarity.tint.opacity(index==middle ? 0.22:0.075),in:RoundedRectangle(cornerRadius:8))
                            .overlay{RoundedRectangle(cornerRadius:8).strokeBorder(hat.rarity.tint.opacity(index==middle ? 0.8:0.25),lineWidth:index==middle ? 1.5:0.7)}
                            .position(x:geometry.size.width/2+CGFloat(Double(index)-position)*stride,y:geometry.size.height/2)
                        }
                    }
                    .mask{LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:0.13),.init(color:.black,location:0.87),.init(color:.clear,location:1)],startPoint:.leading,endPoint:.trailing)}
                    VStack(spacing:0){
                        Image(systemName:"triangle.fill").font(.system(size:11,weight:.heavy)).rotationEffect(.degrees(180))
                        Rectangle().frame(width:2).opacity(0.85)
                        Image(systemName:"triangle.fill").font(.system(size:11,weight:.heavy))
                    }.foregroundStyle(Color(red:1,green:0.81,blue:0.37)).shadow(color:.orange,radius:4)
                    .allowsHitTesting(false).frame(height:87)
                }.frame(height:82).clipShape(RoundedRectangle(cornerRadius:12))
                 .overlay{RoundedRectangle(cornerRadius:12).strokeBorder(centered.rarity.tint.opacity(0.68),lineWidth:1)}
                Text(centered.rarity.title.uppercased())
                    .font(.system(size:12,weight:.heavy,design:.monospaced)).tracking(2.0)
                    .foregroundStyle(centered.rarity.tint)
            }
        }.accessibilityLabel("Рулетка доступных шапок")
    }
}
private struct GooseGachaRays:View {
    var tint:Color
    var time:Double
    var strength:Double
    var body:some View {
        Canvas { context,size in
            let center=CGPoint(x:size.width/2,y:size.height*0.50)
            let extent=min(size.width,size.height)
            for index in 0..<18 {
                let theta=Double(index)*Double.pi/9+time*0.86
                let length=extent*(0.37+0.16*Double(index%4)/3)
                let width=0.028+Double(index%3)*0.013
                var ray=Path()
                ray.move(to:CGPoint(x:center.x+cos(theta-width)*extent*0.18,y:center.y+sin(theta-width)*extent*0.18))
                ray.addLine(to:CGPoint(x:center.x+cos(theta-width)*length,y:center.y+sin(theta-width)*length))
                ray.addLine(to:CGPoint(x:center.x+cos(theta+width)*length,y:center.y+sin(theta+width)*length))
                ray.addLine(to:CGPoint(x:center.x+cos(theta+width)*extent*0.18,y:center.y+sin(theta+width)*extent*0.18))
                ray.closeSubpath()
                context.fill(ray,with:.color(tint.opacity(strength*(0.28+0.13*Double(index%4)))))
            }
        }.allowsHitTesting(false)
    }
}
/// A rising, rotating double helix with depth-ordered strokes and small
/// free-floating particles. Authored procedurally; no game assets are used.
private struct GooseGachaHelix:View {
    let tint:Color
    let time:Double
    let front:Bool
    let intensity:Double
    var body:some View {
        Canvas { context,size in
            let w=Double(size.width),h=Double(size.height)
            let base=CGPoint(x:w*0.47,y:h*0.81)
            let radius=min(w,h)*0.48
            for strand in 0..<2 {
                var path=Path()
                var drawing=false
                for i in 0...116 {
                    let t=Double(i)/116
                    let theta=t*Double.pi*3.8-time*3.4+Double(strand)*Double.pi
                    let r=radius*(0.14+0.86*pow(t,0.74))
                    let depth=cos(theta)
                    let p=CGPoint(x:base.x+sin(theta)*r,y:base.y-h*0.74*t+depth*(5+20*t))
                    let visible=front ? depth>=0:depth<0
                    if visible {
                        if drawing{path.addLine(to:p)}else{path.move(to:p);drawing=true}
                    }else{drawing=false}
                }
                let color=strand == 0 ? Color(red:1,green:0.90,blue:0.58):tint
                let strength=intensity*(front ? 0.65:0.44)
                context.stroke(path,with:.color(color.opacity(strength*0.10)),style:StrokeStyle(lineWidth:18,lineCap:.round,lineJoin:.round))
                context.stroke(path,with:.color(color.opacity(strength*0.36)),style:StrokeStyle(lineWidth:10,lineCap:.round,lineJoin:.round))
                context.stroke(path,with:.color(color.opacity(strength)),style:StrokeStyle(lineWidth:4.2,lineCap:.round,lineJoin:.round))
                context.stroke(path,with:.color(.white.opacity(strength*0.57)),style:StrokeStyle(lineWidth:1.5,lineCap:.round,lineJoin:.round))
            }
            if front {
                for i in 0..<32 {
                    let seed=Double((i*71+13)%97)/97
                    let u=(time*(0.40+0.45*seed)+Double(i)*0.177).truncatingRemainder(dividingBy:1)
                    let age=u<0 ? u+1:u
                    let direction=Double((i*37)%101)*2*Double.pi/101
                    let x=base.x+sin(direction)*radius*age*(0.75+seed*0.65)
                    let y=base.y-h*age*(0.48+seed*0.30)+cos(direction)*30*age
                    let alpha=sin(age*Double.pi)*intensity*0.70
                    let s=2.3+seed*3.9
                    if i%4==0 {
                        let coinWidth=s*(0.38+0.62*abs(cos(time*5+Double(i))))
                        let rect=CGRect(x:x-coinWidth/2,y:y-s/2,width:coinWidth,height:s)
                        context.fill(Path(ellipseIn:rect),with:.color(Color.yellow.opacity(alpha)))
                        context.stroke(Path(ellipseIn:rect),with:.color(.white.opacity(alpha*0.75)),lineWidth:0.6)
                    } else {
                        var star=Path()
                        star.move(to:CGPoint(x:x-s,y:y));star.addLine(to:CGPoint(x:x-s*0.19,y:y-s*0.19))
                        star.addLine(to:CGPoint(x:x,y:y-s));star.addLine(to:CGPoint(x:x+s*0.19,y:y-s*0.19))
                        star.addLine(to:CGPoint(x:x+s,y:y));star.addLine(to:CGPoint(x:x+s*0.19,y:y+s*0.19))
                        star.addLine(to:CGPoint(x:x,y:y+s));star.addLine(to:CGPoint(x:x-s*0.19,y:y+s*0.19));star.closeSubpath()
                        context.fill(star,with:.color((i%3==0 ? tint:.white).opacity(alpha)))
                    }
                }
            }
        }.allowsHitTesting(false)
    }
}
private struct GooseGachaBackdrop:View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan:GooseGachaReelPlan?
    let started:Date?
    let reveal:GooseRarity?
    var body:some View {
        ZStack {
            RadialGradient(colors:[.black.opacity(0.48),.black.opacity(0.73),.black.opacity(0.91)],center:.center,startRadius:24,endRadius:660)
            if let plan,let started {
                TimelineView(.animation(minimumInterval:1.0/24)) { timeline in
                    let elapsed=timeline.date.timeIntervalSince(started)
                    let position=plan.position(elapsed:elapsed)
                    let low=min(plan.hats.count-1,Int(position))
                    let high=min(plan.hats.count-1,low+1)
                    let f=position-Double(low)
                    let a=plan.hats[low].rarity.tint
                    let b=plan.hats[high].rarity.tint
                    // Soft, continuously interpolated low-luminance color
                    // changes, never a high-contrast full-screen strobe.
                    let pulse=0.24+0.08*sin(elapsed*2*Double.pi*1.1)
                    ZStack {
                        RadialGradient(colors:[a.opacity(pulse*(1-f)),a.opacity(0.06*(1-f)),.clear],center:.center,startRadius:10,endRadius:650)
                        RadialGradient(colors:[b.opacity(pulse*f),b.opacity(0.06*f),.clear],center:.center,startRadius:10,endRadius:650)
                        GooseGachaRays(tint:a,time:elapsed,strength:0.15*(1-f))
                        GooseGachaRays(tint:b,time:elapsed,strength:0.15*f)
                        GooseGachaRays(tint:b,time:-elapsed*0.65+0.13,strength:0.055)
                    }
                }
            } else if let reveal {
                RadialGradient(colors:[reveal.tint.opacity(0.33),reveal.tint.opacity(0.12),.clear],center:.center,startRadius:10,endRadius:650)
                TimelineView(.animation(minimumInterval:1.0/24,paused:reduceMotion)){timeline in
                    let time=reduceMotion ? 0:timeline.date.timeIntervalSinceReferenceDate
                    GooseGachaRays(tint:reveal.tint,time:time.truncatingRemainder(dividingBy:Double.pi*2/0.86),strength:0.25)
                    GooseGachaRays(tint:reveal.tint,time:-time.truncatingRemainder(dividingBy:Double.pi*2/(0.86*0.65))*0.65,strength:0.09)
                }
            }
        }
    }
}

/// Deterministic timed volleys, independent of the wallet and prize animation.
struct GooseFireworksPlan {
    let rarity:GooseRarity
    var count:Int {rarity.rawValue+2}
    let launchDuration=0.32
    let burstDuration=1.48
    let spacing=0.39
    var duration:Double {Double(count-1)*spacing+launchDuration+burstDuration}
    func center(_ index:Int)->CGPoint {
        let locations:[CGPoint]=[.init(x:0.23,y:0.27),.init(x:0.77,y:0.22),.init(x:0.14,y:0.46),.init(x:0.86,y:0.43),.init(x:0.32,y:0.14),.init(x:0.68,y:0.13)]
        return locations[index]
    }
    func localTime(_ index:Int,elapsed:Double)->Double {elapsed-Double(index)*spacing}
    static func fixtureChecks()->Bool {
        for (index,rarity) in GooseRarity.allCases.enumerated() {
            let plan=Self(rarity:rarity)
            guard plan.count==index+2,plan.duration>1,plan.duration<4,
                  plan.localTime(0,elapsed:0)==0,
                  abs(plan.localTime(plan.count-1,elapsed:plan.duration)-(plan.launchDuration+plan.burstDuration))<0.0001 else{return false}
            let centers=(0..<plan.count).map{plan.center($0)}
            guard centers.allSatisfy({(0.1...0.9).contains($0.x) && (0.1...0.5).contains($0.y)}),Set(centers.map{String(describing:$0)}).count==plan.count else{return false}
        }
        return true
    }
}

/// Lightweight, original firework particles on the layer behind the cabinet.
/// Each volley has a curved launch trace, a rapid bloom, then falling sparks.
private struct GooseFireworksFrame:View {
    let plan:GooseFireworksPlan
    let elapsed:Double
    var body:some View {
        Canvas { context,size in
            let w=Double(size.width),h=Double(size.height)
            let tint=plan.rarity.tint
            let radius=min(w*0.16,h*0.27)
            for i in 0..<plan.count {
                let t=plan.localTime(i,elapsed:elapsed)
                guard t>=0,t<plan.launchDuration+plan.burstDuration else{continue}
                let center=plan.center(i),cx=Double(center.x)*w,cy=Double(center.y)*h
                if t<plan.launchDuration {
                    let f=t/plan.launchDuration
                    let e=1-pow(1-f,1.35)
                    let sx=w*(i%2==0 ? 0.39:0.61),sy=h*0.96
                    let x=sx+(cx-sx)*e,y=sy+(cy-sy)*e
                    var trace=Path();trace.move(to:CGPoint(x:sx+(cx-sx)*max(0,e-0.15),y:sy+(cy-sy)*max(0,e-0.15)))
                    trace.addLine(to:CGPoint(x:x,y:y))
                    context.stroke(trace,with:.color(tint.opacity(0.35)),style:StrokeStyle(lineWidth:5,lineCap:.round))
                    context.stroke(trace,with:.color(tint.opacity(0.96)),style:StrokeStyle(lineWidth:1.8,lineCap:.round))
                    context.fill(Path(ellipseIn:CGRect(x:x-3,y:y-3,width:6,height:6)),with:.color(.white.opacity(0.88)))
                    continue
                }
                let age=(t-plan.launchDuration)/plan.burstDuration
                let expansion=1-pow(1-age,2.45)
                let gravity=radius*0.48*age*age
                let fade=pow(max(0,1-age),0.88)
                let flash=max(0,1-age*7)
                let centerRadius=7+radius*0.18*expansion
                context.fill(Path(ellipseIn:CGRect(x:cx-centerRadius,y:cy-centerRadius,width:centerRadius*2,height:centerRadius*2)),with:.radialGradient(Gradient(colors:[tint.opacity(0.40*flash),.clear]),center:CGPoint(x:cx,y:cy),startRadius:0,endRadius:centerRadius))
                let count=34+plan.rarity.rawValue*3
                for p in 0..<count {
                    let seed=Double((p*73+i*37+17)%101)/101
                    let theta=Double(p)*2*Double.pi/Double(count)+Double(i)*0.71+seed*0.24
                    let length=radius*(0.54+0.50*seed)
                    let dx=cos(theta)*length,dy=sin(theta)*length
                    let x=cx+dx*expansion,y=cy+dy*expansion+gravity
                    let prior=max(0,age-0.115),trail=1-pow(1-prior,2.45)
                    let tx=cx+dx*trail,ty=cy+dy*trail+radius*0.48*prior*prior
                    let shimmer=0.76+0.24*sin(Double(p)*1.31+age*23)
                    let alpha=fade*shimmer
                    var ray=Path();ray.move(to:CGPoint(x:tx,y:ty));ray.addLine(to:CGPoint(x:x,y:y))
                    let width=1.5+seed*1.0
                    context.stroke(ray,with:.color(tint.opacity(alpha*0.40)),style:StrokeStyle(lineWidth:width*3,lineCap:.round))
                    context.stroke(ray,with:.color(tint.opacity(alpha*0.92)),style:StrokeStyle(lineWidth:width,lineCap:.round))
                    let s=1.8+seed*2.2
                    context.fill(Path(ellipseIn:CGRect(x:x-s/2,y:y-s/2,width:s,height:s)),with:.color(tint.opacity(alpha)))
                    if p%5==0 {context.fill(Path(ellipseIn:CGRect(x:x-0.7,y:y-0.7,width:1.4,height:1.4)),with:.color(.white.opacity(alpha*0.67)))}
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
private struct GooseGachaFireworks:View {
    let plan:GooseFireworksPlan
    let start:Date
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/30)) { timeline in
            GooseFireworksFrame(plan:plan,elapsed:timeline.date.timeIntervalSince(start))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The machine opens in-place over the Settings content. Only display effects
/// are skippable; ownership and debit were committed before the first coin.
@MainActor struct GooseGachaView:View {
    let initialBalance:Int
    let initialOwned:[Int]
    let onRoll:()->GooseGachaReceipt?
    let onEquip:(GooseHat)->Void
    let onClose:()->Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var presentation:GooseGachaPresentation
    private let autoFixtureSpin:Bool
    private let fixture:Bool
    init(balance:Int,owned:[Int],lastHat:GooseHat?,onRoll:@escaping()->GooseGachaReceipt?,onEquip:@escaping(GooseHat)->Void,onClose:@escaping()->Void,
         fixturePhase:GooseGachaPhase = .idle,fixturePrize:GooseHat?=nil,fixtureTime:Double?=nil,autoFixtureSpin:Bool=false){
        initialBalance=balance;initialOwned=owned;self.onRoll=onRoll;self.onEquip=onEquip;self.onClose=onClose
        _presentation=StateObject(wrappedValue:GooseGachaPresentation(balance:balance,owned:owned,last:lastHat,phase:fixturePhase,prize:fixturePrize))
        self.autoFixtureSpin=autoFixtureSpin;fixture=fixtureTime != nil
    }
    private var canRoll:Bool {
        !presentation.phase.rolling && presentation.balance>=GooseGacha.cost && !GooseGacha.candidates(owned:presentation.owned).isEmpty
    }
    private var gold:Color{Color(red:1,green:0.79,blue:0.36)}
    private var reveal:GooseRarity? { [.opening,.revealed,.lifting].contains(presentation.phase) ? presentation.prize?.rarity:nil }
    private var showReel:Bool {presentation.phase.showingReel && presentation.reel != nil && presentation.reelStart != nil}
    var body:some View {
        ZStack {
            GooseGachaBackdrop(plan:showReel ? presentation.reel:nil,started:showReel ? presentation.reelStart:nil,reveal:reveal)
                .ignoresSafeArea().contentShape(Rectangle()).onTapGesture{}
                .allowsHitTesting(true)
            VStack(spacing:0){
                HStack {
                    VStack(alignment:.leading,spacing:3){
                        Text("Кряк-автомат").font(.system(size:25,weight:.heavy,design:.rounded))
                        Text("Коллекция шапок").font(.system(size:12,weight:.medium)).foregroundStyle(.white.opacity(0.58))
                    }
                    Spacer()
                    HStack(spacing:7){
                        Image(nsImage:QuackCoinArt.image).resizable().frame(width:29,height:29)
                        Text(presentation.balance.formatted()).font(.system(size:22,weight:.bold,design:.rounded)).monospacedDigit()
                    }.foregroundStyle(gold)
                    Button(action:onClose){
                        Image(systemName:"xmark").font(.system(size:17,weight:.semibold)).frame(width:42,height:42).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Закрыть автомат")
                }.padding(.horizontal,27).padding(.top,19)
                ZStack(alignment:.bottom) {
                    if !reduceMotion,let start=presentation.fireworksStart,let hat=presentation.prize {
                        GooseGachaFireworks(plan:GooseFireworksPlan(rarity:hat.rarity),start:start)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                    helix(front:false)
                    GooseMachine3DView(phase:presentation.phase,prize:presentation.prize,owned:presentation.owned,animate:!fixture && !reduceMotion && !presentation.instantReveal,spin:spin)
                        .frame(maxWidth:710,maxHeight:.infinity)
                        .padding(.top,showReel ? 98:0)
                        .accessibilityLabel("Трёхмерный капсульный автомат")
                    helix(front:true)
                    if showReel,let plan=presentation.reel,let start=presentation.reelStart{
                        VStack {
                            GooseRarityReel(plan:plan,started:start).frame(maxWidth:720).padding(.horizontal,18)
                            Spacer(minLength:0)
                        }.padding(.top,8)
                         .transition(.move(edge:.top).combined(with:.opacity))
                         .allowsHitTesting(false)
                    }
                    if [.opening,.revealed].contains(presentation.phase),let hat=presentation.prize {
                        VStack(spacing:5){
                            Text(hat.rarity.title.uppercased()).font(.system(size:14,weight:.heavy,design:.monospaced)).tracking(2.6)
                                .foregroundStyle(hat.rarity.tint).shadow(color:hat.rarity.tint.opacity(0.8),radius:10)
                            Text(hat.title).font(.system(size:29,weight:.heavy,design:.rounded)).foregroundStyle(.white)
                                .shadow(color:.black.opacity(0.8),radius:6)
                        }
                        .padding(.bottom,8)
                        .transition(.scale(scale:0.7).combined(with:.opacity))
                        .allowsHitTesting(false)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                controls
            }
        }.foregroundStyle(.white)
        .onAppear{
            _=GooseReelArt.hats
            if autoFixtureSpin{Task{@MainActor in
                try? await Task.sleep(for:.seconds(2.0));spin()
                if CommandLine.arguments.contains("--probe-gacha-skip"){
                    try? await Task.sleep(for:.seconds(1.0));skip()
                    try? await Task.sleep(for:.seconds(0.4));spin()
                    try? await Task.sleep(for:.seconds(0.4));skip()
                }
            }}
        }
        .onDisappear{presentation.task?.cancel();presentation.resetFireworks()}
        .onChange(of:initialBalance){_,new in presentation.balance=new}
        .onChange(of:initialOwned){_,new in presentation.owned=new}
    }
    @ViewBuilder private func helix(front:Bool)->some View {
        if !reduceMotion && showReel,let start=presentation.reelStart {
            TimelineView(.animation(minimumInterval:1.0/30)){timeline in
                let elapsed=max(0,timeline.date.timeIntervalSince(start))
                let tint=presentation.reel?.centered(elapsed:elapsed).rarity.tint ?? gold
                GooseGachaHelix(tint:tint,time:elapsed,front:front,intensity:0.86)
            }.frame(maxWidth:900,maxHeight:.infinity).allowsHitTesting(false).transition(.opacity)
        }
    }
    private var controls:some View {
        VStack(spacing:8){
            if presentation.phase.rolling {
                HStack(spacing:16){
                    Text(presentation.phase == .paying ? "Монетки летят в автомат…" : presentation.phase.showingReel ? "Капсулы перемешиваются…" : "Лови свою капсулу!")
                        .font(.system(size:15,weight:.semibold,design:.rounded)).foregroundStyle(.white.opacity(0.85))
                    Button("Пропустить",action:skip).buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal,10).padding(.vertical,6)
                        .background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:7))
                }
            } else if presentation.phase == .revealed {
                HStack(spacing:12){
                    Button(action:onClose){
                        Label("Забрать",systemImage:"checkmark").font(.system(size:16,weight:.bold,design:.rounded))
                            .padding(.vertical,10).padding(.horizontal,25).foregroundStyle(.black)
                            .background(gold,in:RoundedRectangle(cornerRadius:11))
                    }.buttonStyle(.plain)
                    Button(action:spin){
                        HStack(spacing:7){
                            Text("Получить ещё одну").font(.system(size:15,weight:.semibold,design:.rounded))
                            Image(nsImage:QuackCoinArt.image).resizable().frame(width:18,height:18)
                            Text(GooseGacha.cost.formatted()).monospacedDigit().bold()
                        }.padding(.vertical,10).padding(.horizontal,14)
                         .background(.white.opacity(0.10),in:RoundedRectangle(cornerRadius:11))
                         .overlay{RoundedRectangle(cornerRadius:11).strokeBorder(gold.opacity(0.55),lineWidth:1)}
                    }.buttonStyle(.plain).disabled(!canRoll).opacity(canRoll ? 1:0.4)
                }
            } else {
                Button(action:spin){
                    HStack(spacing:6){Image(systemName:"arrow.triangle.2.circlepath").font(.system(size:15,weight:.semibold))
                        Text("Повернуть ручку").font(.system(size:16,weight:.bold,design:.rounded))
                        Image(nsImage:QuackCoinArt.image).resizable().frame(width:20,height:20)
                        Text(GooseGacha.cost.formatted()).font(.system(size:17,weight:.heavy,design:.rounded)).monospacedDigit()}
                        .foregroundStyle(gold).padding(7).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!canRoll).opacity(canRoll ? 1:0.40)
            }
            if !presentation.phase.rolling {
                if presentation.balance<GooseGacha.cost {
                    Text("Не хватает \(GooseGacha.cost-presentation.balance) крякойнов").font(.system(size:12)).foregroundStyle(.orange)
                } else if GooseGacha.candidates(owned:presentation.owned).isEmpty {
                    Text("Коллекция собрана!").font(.system(size:12,weight:.semibold)).foregroundStyle(.mint)
                }
            }
            HStack(spacing:15){
                let probabilities=GooseGacha.odds(owned:presentation.owned)
                ForEach(GooseRarity.allCases){tier in
                    HStack(spacing:4){
                        Circle().fill(tier.tint).frame(width:8,height:8)
                        Text(probabilities[tier.rawValue],format:.percent.precision(.fractionLength(0...1)))
                            .monospacedDigit().font(.system(size:11,weight:.medium))
                    }.foregroundStyle(tier.tint)
                    .help(tier.title+" — шанс среди оставшихся шапок")
                }
            }
            Text("Без повторов • только крякойны • выигрыш сохраняется сразу")
                .font(.system(size:10)).foregroundStyle(.white.opacity(0.50))
        }.padding(.bottom,17)
    }
    private func skip(){
        guard presentation.phase.rolling,let prize=presentation.prize else{return}
        presentation.task?.cancel();presentation.task=nil
        presentation.instantReveal=true
        if !reduceMotion {presentation.launchFireworks(rarity:prize.rarity)}
        if presentation.reelStart==nil {presentation.reelStart=Date()}
        withAnimation(.easeOut(duration:0.18)){
            presentation.phase = .revealed;presentation.last=prize
        }
    }
    private func spin(){
        guard canRoll else{return}
        let previousOwned=presentation.owned
        guard let receipt=onRoll() else{return}
        presentation.task?.cancel()
        presentation.resetFireworks()
        presentation.instantReveal=false
        presentation.balance=receipt.balance;presentation.owned=receipt.owned;presentation.prize=receipt.hat
        let duration=autoFixtureSpin ? 4.7:Double.random(in:3...7)
        presentation.reel=GooseGachaReelPlan(owned:previousOwned,winner:receipt.hat,duration:duration)
        presentation.reelStart=nil
        if reduceMotion {
            presentation.instantReveal=true;presentation.phase = .revealed;presentation.last=receipt.hat;return
        }
        presentation.phase = .paying
        presentation.task=Task{@MainActor in
            func pause(_ seconds:Double) async -> Bool {
                do {try await Task.sleep(for:.seconds(seconds));return !Task.isCancelled}catch{return false}
            }
            guard await pause(0.78) else{return}
            presentation.reelStart=Date()
            withAnimation(.easeInOut(duration:0.20)){presentation.phase = .spinning}
            guard await pause(duration-0.82) else{return}
            presentation.phase = .dropping
            guard await pause(0.82) else{return}
            if !reduceMotion {presentation.launchFireworks(rarity:receipt.hat.rarity)}
            withAnimation(.easeOut(duration:0.22)){presentation.phase = .lifting}
            guard await pause(0.65) else{return}
            withAnimation(.easeInOut(duration:0.40)){presentation.phase = .opening}
            guard await pause(0.62) else{return}
            withAnimation(.spring(response:0.34,dampingFraction:0.72)){presentation.phase = .revealed;presentation.last=receipt.hat}
        }
    }
}

/// Real-scene test fixture. Snapshots are scene-only; the visible integration
/// fixture is implemented in GooseSettingsFixture over synthetic Settings.
@MainActor enum GooseGachaFixture {
    static func render()->Bool {
        let machine=GooseGachaScene(owned:[0,1])
        guard machine.dynamicCapsuleCount==24 else{return false}
        guard let device=MTLCreateSystemDefaultDevice() else{return false}
        let renderer=SCNRenderer(device:device,options:nil);renderer.scene=machine.scene;renderer.pointOfView=machine.camera
        let img=renderer.snapshot(atTime:0,with:CGSize(width:480,height:580),antialiasingMode:.multisampling4X)
        guard let tiff=img.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff),let png=rep.representation(using:.png,properties:[:]) else{return false}
        try? png.write(to:URL(fileURLWithPath:"/tmp/goose-gacha-3d-machine.png"))
        let sample=ImageRenderer(content:ZStack {
            Color(red:0.055,green:0.045,blue:0.06)
            GooseFireworksFrame(plan:GooseFireworksPlan(rarity:.legendary),elapsed:1.12)
            Image(nsImage:img).resizable().scaledToFit().frame(height:480)
        }.frame(width:760,height:540))
        sample.scale=1
        if let art=sample.nsImage,let tiff=art.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff),let bytes=bitmap.representation(using:.png,properties:[:]) {
            try? bytes.write(to:URL(fileURLWithPath:"/tmp/goose-gacha-fireworks-preview.png"))
        }
        return png.count>10000 && GooseFireworksPlan.fixtureChecks()
    }
}
