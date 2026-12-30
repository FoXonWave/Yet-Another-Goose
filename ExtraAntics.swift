import AppKit
import AVFoundation
import CoreGraphics

/// Rounded text balloon; its tail points to the projected 3D beak.
@MainActor final class SpeechBubbleView:NSView {
    var text=""
    var tailX:CGFloat=23
    var tailAtTop=false
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    static let padding:CGFloat=14
    static let tail:CGFloat=22
    static func sizeFor(_ s:String)->CGSize {
        let font=NSFont.systemFont(ofSize:13,weight:.medium)
        let attr:[NSAttributedString.Key:Any]=[.font:font]
        let intrinsic=(s as NSString).size(withAttributes:attr).width
        let w=min(254,max(112,intrinsic+42))
        let p=NSMutableParagraphStyle();p.lineSpacing=2
        let h=(s as NSString).boundingRect(with:NSSize(width:w-42,height:200),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font,.paragraphStyle:p]).height
        return CGSize(width:w,height:min(175,max(58,ceil(h)+31+tail)))
    }
    override func draw(_ dirtyRect:CGRect) {
        let w=bounds.width,h=bounds.height,tail=Self.tail
        let body=CGRect(x:4,y:tailAtTop ? tail : 4,width:w-8,height:h-tail-7)
        let fill=rgb(0xffffff,0.99)
        let tx=min(max(14,tailX),w-14)
        // Smooth speech balloon with exactly two separated thought dots.
        let p=NSBezierPath(roundedRect:body,xRadius:17,yRadius:17)
        NSGraphicsContext.saveGraphicsState()
        let shadow=NSShadow();shadow.shadowColor=rgb(0x111827,0.19);shadow.shadowBlurRadius=5;shadow.shadowOffset=CGSize(width:0,height:-2);shadow.set()
        fill.setFill();p.fill()
        NSGraphicsContext.restoreGraphicsState()
        let edge=tailAtTop ? body.minY:body.maxY
        let dir:CGFloat=tailAtTop ? -1:1
        NSGraphicsContext.saveGraphicsState()
        let dotShadow=NSShadow();dotShadow.shadowColor=rgb(0x111827,0.24);dotShadow.shadowBlurRadius=3;dotShadow.shadowOffset=CGSize(width:0,height:-1);dotShadow.set()
        ellipse(CGRect(x:tx-4,y:edge+dir*7-4,width:8,height:8),fill)
        ellipse(CGRect(x:tx-2.5+2,y:edge+dir*17-2.5,width:5,height:5),fill)
        NSGraphicsContext.restoreGraphicsState()
        let para=NSMutableParagraphStyle();para.alignment = .center;para.lineSpacing=2;para.lineBreakMode = .byWordWrapping
        let a:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:13,weight:.medium),.foregroundColor:rgb(0x252a31),.paragraphStyle:para]
        (text as NSString).draw(with:body.insetBy(dx:16,dy:10),options:[.usesLineFragmentOrigin,.usesFontLeading,.truncatesLastVisibleLine],attributes:a)
    }
}
struct BurrowTransition {
    let under:Bool
    let start:Double
    let duration:Double=1.60
    func progress(_ now:Double)->Double {max(0,min(1,(now-start)/duration))}
    func depth(_ now:Double)->CGFloat {
        let p=progress(now)
        let t=p<0.5 ? p*2 : (1-p)*2
        return CGFloat(t*t*(3-2*t))
    }
}

final class FootprintView:NSView {
    let angle:CGFloat
    let mirrored:Bool
    init(frame:CGRect,angle:CGFloat,mirrored:Bool){self.angle=angle;self.mirrored=mirrored;super.init(frame:frame)}
    required init?(coder:NSCoder){fatalError("init(coder:)")}
    override var isOpaque:Bool{false}
    override var isFlipped:Bool{true}
    override func draw(_ dirtyRect:CGRect) {
        NSGraphicsContext.saveGraphicsState()
        let t=NSAffineTransform();t.translateX(by:bounds.midX,yBy:bounds.midY);t.rotate(byRadians:angle);t.scale(by:bounds.width/23)
        if mirrored{t.scaleX(by:-1,yBy:1)}
        t.concat()
        // Wet muddy webbed-foot stamp, no outline, lightly irregular edges.
        let c=rgb(0x806044,0.55)
        let p=NSBezierPath();p.move(to:P(-2,7));p.curve(to:P(-6,-1),controlPoint1:P(-5,6),controlPoint2:P(-5,2))
        p.line(to:P(-10,-7));p.curve(to:P(-4,-8),controlPoint1:P(-9,-9),controlPoint2:P(-5,-10))
        p.line(to:P(-1,-4));p.line(to:P(0,-10));p.curve(to:P(4,-8),controlPoint1:P(2,-12),controlPoint2:P(4,-10))
        p.line(to:P(4,-4));p.line(to:P(9,-8));p.curve(to:P(10,-3),controlPoint1:P(12,-8),controlPoint2:P(12,-5))
        p.line(to:P(5,2));p.curve(to:P(-2,7),controlPoint1:P(3,6),controlPoint2:P(1,8));p.close()
        c.setFill();p.fill()
        ellipse(CGRect(x:-2,y:9,width:2,height:2),rgb(0x806044,0.32))
        NSGraphicsContext.restoreGraphicsState()
    }
}
struct MudTrack {let panel:GoosePanel;let born:Double;let lifespan:Double}

/// A bounded, time-based water wake in global screen coordinates. The wake
/// stays behind the toy when it turns and dissipates independently of mud.
struct GooseWakeTrail {
    struct Ripple {
        let point:CGPoint
        let heading:CGFloat
        let born:Double
        let scale:CGFloat
        let variant:Int
        func progress(at now:Double)->CGFloat {CGFloat(max(0,min(1,(now-born)/GooseWakeTrail.lifetime)))}
    }
    static let lifetime=1.45
    private(set) var ripples=[Ripple]()
    private var travelled:CGFloat=0
    private var sequence=0
    mutating func reset(){ripples.removeAll();travelled=0}
    mutating func advance(now:Double,anchor:CGPoint,delta:CGPoint,scale:CGFloat,swimming:Bool) {
        ripples.removeAll{now-$0.born>=Self.lifetime}
        let d=hypot(delta.x,delta.y)
        if !swimming {travelled=0;return}
        if d>100 {reset();return}
        guard d>0.05 else{return}
        travelled+=d
        let spacing=max(12,[22.0,25,21,27,23][sequence%5]*scale)
        guard travelled>=spacing else{return}
        travelled=travelled.truncatingRemainder(dividingBy:spacing)
        let heading=atan2(delta.y,delta.x)
        let behind=max(6,15*scale)
        ripples.append(Ripple(point:P(anchor.x-cos(heading)*behind,anchor.y-sin(heading)*behind),heading:heading,born:now,scale:scale,variant:sequence%7))
        sequence=(sequence+1)%35
        if ripples.count>16 {ripples.removeFirst(ripples.count-16)}
    }
    static func fixtureChecks()->Bool {
        var trail=Self()
        for i in 0..<100 {
            trail.advance(now:Double(i)*0.02,anchor:P(CGFloat(i)*3,100),delta:P(3,0),scale:1,swimming:true)
        }
        guard let first=trail.ripples.first,let last=trail.ripples.last,trail.ripples.count<=16,
              first.born<last.born,last.heading==0,last.point.x<297,first.progress(at:2)>last.progress(at:2),Set(trail.ripples.map{$0.variant}).count>2 else{return false}
        trail.advance(now:4,anchor:P(300,100),delta:.zero,scale:1,swimming:false)
        guard trail.ripples.isEmpty else{return false}
        trail.advance(now:5,anchor:P(100,100),delta:P(20,0),scale:1,swimming:true)
        trail.advance(now:5.1,anchor:P(500,100),delta:P(400,0),scale:1,swimming:true)
        return trail.ripples.isEmpty
    }
}
final class GooseWakeView:NSView {
    var ripples=[GooseWakeTrail.Ripple]()
    var origin:CGPoint = .zero
    var now=0.0
    override var isOpaque:Bool{false}
    override func draw(_ dirtyRect:CGRect) {
        for r in ripples {
            let t=r.progress(at:now),alpha=min(1,t*9+0.22)*pow(1-t,1.4)*[0.92,0.73,1.10,0.86,0.77,1.0,0.88][r.variant]
            guard alpha>0.01 else{continue}
            let width=(13+15*t)*r.scale*[0.92,1.06,0.82,1.16,0.97,1.04,0.88][r.variant]
            let depth=(5+8*t)*r.scale*[1.05,0.75,1.22,0.88,1.15,0.93,1.02][r.variant]
            let asymmetry:[CGFloat]=[0.97,0.80,1.03,0.91,1.10,0.87,1.0]
            let opposite=width*asymmetry[r.variant]
            NSGraphicsContext.saveGraphicsState()
            let transform=NSAffineTransform()
            transform.translateX(by:r.point.x-origin.x,yBy:r.point.y-origin.y)
            transform.rotate(byRadians:r.heading)
            transform.concat()
            // Curved V-like water ripples, expanding gently outwards.
            let arc=NSBezierPath();arc.move(to:P(depth*0.45,-width))
            arc.curve(to:P(-depth,0),controlPoint1:P(-depth*0.30,-width*0.72),controlPoint2:P(-depth,-width*0.35))
            arc.curve(to:P(depth*0.45,opposite),controlPoint1:P(-depth,opposite*0.35),controlPoint2:P(-depth*0.30,opposite*0.72))
            arc.lineCapStyle = .round
            rgb(0x57b8e3,0.33*alpha).setStroke();arc.lineWidth=max(1.8,2.7*r.scale);arc.stroke()
            rgb(0xd9f8ff,0.68*alpha).setStroke();arc.lineWidth=max(0.75,1.15*r.scale);arc.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}


final class DustView:NSView {
    var progress:CGFloat=0
    var emerging=false
    override var isFlipped:Bool{true}
    override var isOpaque:Bool{false}
    override func draw(_ rect:CGRect){
        let t=progress
        let alpha=max(0,sin(t * .pi))
        for i in 0..<9 {
            let angle=CGFloat(i)*(.pi/4)+0.13
            let r=CGFloat(5+i%3*4)+t*26
            let x=bounds.midX+cos(angle)*r, y=bounds.midY+sin(angle)*r*0.5
            let s=CGFloat(3+i%4*2)*(1-0.5*t)
            ellipse(CGRect(x:x-s/2,y:y-s/2,width:s,height:s),rgb(0x9a7854,alpha*0.52))
        }
    }
}

@MainActor extension GooseApp {
    func setupExtraEffects() {
        dustPanel=makePanel(rect:CGRect(x:0,y:0,width:90,height:60))
        dustView.frame=CGRect(origin:.zero,size:dustPanel.frame.size)
        dustPanel.contentView=dustView
        dustPanel.level=panel.level
        fxPanel=makePanel(rect:CGRect(x:0,y:0,width:220,height:220))
        fxView.frame=CGRect(origin:.zero,size:fxPanel.frame.size);fxPanel.contentView=fxView
    }
    func clearTracks() {
        tracks.forEach{$0.panel.orderOut(nil)}
        tracks.removeAll()
        clearWaterWake()
        dustPanel?.orderOut(nil)
        muddySteps=0;distanceSinceTrack=0;lastFootPlanted=[false,false]
    }
    func clearWaterWake(){
        wakeTrail.reset();wakePanel?.orderOut(nil);wakeView.ripples=[]
    }
    func updateWaterWake(now:Double,from previous:CGPoint) {
        guard bodyStyle.isRubber,!hidden,let panel else{if !wakeTrail.ripples.isEmpty{clearWaterWake()};return}
        if layerTransition != nil || goose.burrow>0.1 || dragOffset != nil || !panel.isVisible {clearWaterWake();return}
        let delta=P(position.x-previous.x,position.y-previous.y)
        let water=goose.waterAnchor
        wakeTrail.advance(now:now,anchor:P(position.x+water.x,position.y+water.y),delta:delta,scale:sizeFactor,swimming:goose.walking && !isNapping && !goose.lifted)
        guard !wakeTrail.ripples.isEmpty else{wakePanel?.orderOut(nil);return}
        // A single bounded, click-through panel instead of a window per wave.
        // It follows only the short wake, never captures desktop contents.
        let bounds=wakeTrail.ripples.reduce(CGRect.null){rect,r in
            let pad=42*r.scale
            return rect.union(CGRect(x:r.point.x-pad,y:r.point.y-pad,width:pad*2,height:pad*2))
        }.integral
        if wakePanel==nil {
            let created=makePanel(rect:bounds);created.contentView=wakeView;wakePanel=created
        }
        guard let wakePanel else{return}
        let level=NSWindow.Level(rawValue:panel.level.rawValue-1)
        if wakePanel.level != level{wakePanel.level=level}
        if wakePanel.frame != bounds {wakePanel.setFrame(bounds,display:false)}
        wakeView.frame=CGRect(origin:.zero,size:bounds.size)
        wakeView.origin=bounds.origin;wakeView.ripples=wakeTrail.ripples;wakeView.now=now
        wakeView.needsDisplay=true
        if !wakePanel.isVisible {wakePanel.orderFrontRegardless()}
    }
    func updateTracks(now:Double,from previous:CGPoint) {
        if now>=nextTrackFade {nextTrackFade=now+0.075; tracks.removeAll { t in
            let age=now-t.born
            if age>=t.lifespan {t.panel.orderOut(nil);return true}
            let alpha=CGFloat(min(1,max(0,(t.lifespan-age)/7)))
            if abs(t.panel.alphaValue-alpha)>0.015{t.panel.alphaValue=alpha}
            return false
        }
        }
        let planted=goose.plantedFeet
        let touchdown=planted.indices.first{ i in planted[i] && (i>=lastFootPlanted.count || !lastFootPlanted[i]) }
        lastFootPlanted=planted
        guard dragOffset==nil,mudEnabled,goose.hasFeet,goose.walking,goose.burrow<0.1,layerTransition==nil else{return}
        let dx=position.x-previous.x,dy=position.y-previous.y,d=hypot(dx,dy)
        guard d>0.1,d<100 else{return}
        let forced=now<=forceMudUntil
        distanceSinceTrack+=d
        if distanceSinceTrack<max(5,(144*sizeFactor)*(forced ? 0.048:0.075)){return}
        // Stamp when a real 3D foot touches the ground. Fallback distance ensures sparse trails.
        if touchdown==nil && distanceSinceTrack<max(10,(144*sizeFactor)*(forced ? 0.085:0.15)){return}
        distanceSinceTrack=0
        if !forced && muddySteps==0 {
            if now<nextMud{return}
            muddySteps=Int.random(in:7...14);nextMud=now+Double.random(in:mudInterval)
        }
        if !forced {muddySteps-=1};trackFlip.toggle()
        let scale=sizeFactor
        let anchors=goose.footAnchors
        let index=touchdown ?? (trackFlip ? 0:1)
        let headings=goose.footHeadings
        let angle=index<headings.count ? headings[index] : atan2(dy,dx)+(pull != nil ? .pi : 0)
        let foot=index<anchors.count ? anchors[index] : P(petSize.width*0.46,petSize.height*0.1)
        let footX=position.x+foot.x
        let footY=position.y+foot.y
        let sz=max(7,11.5*scale)
        let p=makePanel(rect:CGRect(x:footX-sz/2,y:footY-sz/2,width:sz,height:sz))
        p.level=NSWindow.Level(rawValue:panel.level.rawValue-1)
        p.contentView=FootprintView(frame:CGRect(x:0,y:0,width:sz,height:sz),angle:-angle+CGFloat.pi/2,mirrored:index==1)
        p.orderFrontRegardless()
        // Identical lifetime per stamp ensures the oldest always dissolves first.
        tracks.append(MudTrack(panel:p,born:now,lifespan:19))
        if statisticsActive,p.isVisible {gooseStatistics.dirtyFootprint()}
        if tracks.count>64 {tracks.removeFirst().panel.orderOut(nil)}
    }
    @objc func toggleMud(){mudEnabled.toggle();prefs.set(mudEnabled,forKey:"mudEnabled");if !mudEnabled{clearTracks()}}
    @objc func toggleHonk(){honkEnabled.toggle();prefs.set(honkEnabled,forKey:"honkEnabled");if !honkEnabled{honkPlayer?.stop();honkUntil=0;honkRemaining=0;goose.honk=0}}
    @objc func honkNow(){enqueue(.honk)}
    @objc func settingsQuack(){
        let now=Date().timeIntervalSinceReferenceDate
        // Explicit preview: a single quiet quack, not a new queued antic.
        guard honkEnabled,!synth.isSpeaking,honkRemaining==0,now>=honkUntil else{return}
        playHonk(now:now,quietQuack:true,countStatistics:false)
    }
    func triggerHonk(now:Double,force:Bool=false) {
        guard featureEnabled(.sounds),!hidden,!isNapping,goose.burrow<0.2,journey==nil || force else{return}
        guard honkEnabled || force else{return}
        honkRemaining=force ? Int.random(in:2...4) : Int.random(in:1...3)
        nextHonk=now+Double.random(in:35...85)
        playHonk(now:now)
    }
    /// Chat quacks are short, quiet punctuation, not an extra random honk
    /// action. They never interrupt queued/manual sounds or speech synthesis.
    func updateChatQuack(now:Double,pose:GooseChatPose) {
        if chatQuackActive && now>=honkUntil {chatQuackActive=false}
        if pose == .none || !honkEnabled || !featureEnabled(.sounds) {
            if chatQuackActive {
                honkPlayer?.stop();honkUntil=0;goose.honk=0;chatQuackActive=false
            }
            nextChatQuack=Double.greatestFiniteMagnitude
        } else if pose == .speaking {
            if lastChatPose != .speaking || nextChatQuack==Double.greatestFiniteMagnitude {
                // Even the shortest reply reveal lasts about 300 ms.
                nextChatQuack=now+Double.random(in:0.12...0.22)
            }
            if now>=nextChatQuack && !synth.isSpeaking && honkRemaining==0 && now>=honkUntil {
                playHonk(now:now,quietQuack:true)
                chatQuackActive=true
                nextChatQuack=now+Double.random(in:4.5...7.0)
            }
        } else {
            // Let a short quack finish naturally if reveal ends first.
            nextChatQuack=Double.greatestFiniteMagnitude
        }
        lastChatPose=pose
    }
    func playHonk(now:Double,quietQuack:Bool=false,countStatistics:Bool=true) {
        guard featureEnabled(.sounds) else{honkRemaining=0;return}
        honkRemaining=max(0,honkRemaining-1)
        honkStart=now;honkUntil=now+0.85
        if countStatistics && statisticsActive && !isNapping && panel?.isVisible==true {gooseStatistics.honked()}
        let testing=CommandLine.arguments.contains(where:{$0.hasPrefix("--probe-") || $0=="--smoke-ui"})
        if honkEnabled && !testing && soundVolume*honkVolume>0 {
            let name=quietQuack ? ["quack","honk-high"].randomElement()! : ["honk","quack","honk-low","honk-high"].randomElement()!
            if let url=Bundle.main.url(forResource:name,withExtension:"wav"),let player=try? AVAudioPlayer(contentsOf:url){
                honkPlayer=player;honkBaseVolume=quietQuack ? 0.13 : 0.26;player.volume=honkBaseVolume*Float(soundVolume*honkVolume);player.enableRate=true;player.rate=Float.random(in:0.93...1.08);player.prepareToPlay();player.play()
                honkUntil=now+max(0.85,player.duration/Double(player.rate)+0.17)
            }
        }
    }
    func updateHonk(now:Double) {
        if isNapping {goose.honk=0;return}
        if now<honkUntil {
            let progress=max(0,min(1,(now-honkStart)/max(0.1,honkUntil-honkStart)))
            goose.honk=CGFloat(sin(progress * .pi)*0.85+0.15)
        } else {
            goose.honk=0
            if honkRemaining>0 && now<honkUntil+0.15 {return}
            if honkRemaining>0 && now>=honkUntil+0.15 {playHonk(now:now);return}
            // Automatic honks are dispatched by the shared action queue.
        }
    }
    func randomRemark()->GooseRemark {
        let levels:[[String]]=[
            ["Га! Хороший день для маленького перерыва и большой порции крошек.","Я рядом. Если понадобится помощь, у меня есть две лапы и много энтузиазма.","Мир стал немного уютнее: здесь есть гусь.","Гусиный комплимент: сегодня ты молодец."],
            ["Я бы принёс чай, но с лапами это рискованная операция.","Ты занят, а я заведую моральной поддержкой. Га!","Надеюсь, твой день такой же мягкий, как моё пузо.","Если нужна компания, я назначаю себя твоим гусём."],
            ["Я не мешаю. Я просто распределяю хаос по рабочему столу.","У меня сегодня план: один процент пользы, девяносто девять процентов гуся.","Я бы помог, но у меня лапки. Зато очень важные лапки.","Встал на клавиатуру. Кажется, теперь я senior-разработчик."],
            ["Твой курсор слишком свободолюбив. Я исправлюсь. Ой, то есть исправлю его.","Считай, что это незапрошенный аудит. Замечание одно: мало хлеба.","Гуси не опаздывают. Это расписание приходит слишком рано.","Я на страже продуктивности. Своей, конечно."],
            ["В моём резюме написано: специалист по осложнениям. Твои — мой карьерный рост.","Ты думал, это твой компьютер? Какая очаровательная теория.","Мой план безупречен. Просто не всем дано понимать гусей.","Я бы объяснил, но крылья заняты аплодисментами самому себе."],
            ["Я не вызвал хаос. Я оптимизировал твою скучную реальность.","С разрешениями всё отлично. Разрешение гуся на твою продуктивность пока ожидается.","Я мог бы стать менеджером. Но зачем понижать себя в должности?","Гениальность не требует рук. Остальным остаётся клавиатура."]
        ]
        let level=max(0,min(5,sarcasmLevel))
        let typo=["asdas sorry nasnd hard to type withh feet","ghhhhhh... sorry. Beak slipped.","пппривеет... лапы не попадают по кнопкам."]
        let lines=levels[level]+(Double.random(in:0..<1)<0.12 ? typo:[])
        let line=lines.filter{$0 != lastRandomLine}.randomElement() ?? lines[0]
        lastRandomLine=line
        return GooseRemark(text:line,meme:false,source:"Свободная реплика")
    }
    @objc func toggleRandomRemarks(){randomRemarksEnabled.toggle();prefs.set(randomRemarksEnabled,forKey:"randomRemarksEnabled")}
}

/// Short rolling motion-energy detector. Mere proximity or a single warp
/// never counts as teasing. No global event monitor or key logging.
struct GooseGesture {
    enum Reaction { case grab, flee, hearts }
    private var previous:CGPoint?
    private var lastTime=0.0
    private var samples:[(time:Double,distance:CGFloat)]=[]
    private var lastTrigger = -100.0
    mutating func sample(now:Double,mouse:CGPoint,near:Bool)->Bool {
        defer {previous=mouse;lastTime=now}
        guard near,let previous,now-lastTime<0.15 else{samples=[];return false}
        let distance=hypot(mouse.x-previous.x,mouse.y-previous.y)
        if distance<95 {samples.append((now,distance))}
        else {samples=[];return false}
        samples.removeAll{now-$0.time>0.35}
        guard now-lastTrigger>3.5,samples.count>=4,
              samples.reduce(0,{$0+$1.distance})>=100 else{return false}
        lastTrigger=now;samples=[];return true
    }
    static func reaction(roll:Double,prank:Bool,grabChance:Double=0.27)->Reaction {
        if prank {return roll<grabChance ? .grab : roll<grabChance+(1-grabChance)*0.43 ? .flee : .hearts}
        return roll<0.55 ? .flee : .hearts
    }
}

/// Original compact coin emblem, drawn at a 128-point art board. The
/// crowned duck is a high-contrast silhouette for small UI sizes.
enum QuackCoinArt {
    static func draw(in rect:CGRect) {
        NSGraphicsContext.saveGraphicsState()
        let scale=min(rect.width,rect.height)/128
        let tr=NSAffineTransform();tr.translateX(by:rect.midX-64*scale,yBy:rect.midY-64*scale);tr.scale(by:scale);tr.concat()
        let edge=NSBezierPath(ovalIn:CGRect(x:3,y:3,width:122,height:122))
        rgb(0x8e4c0c).setFill();edge.fill()
        let rim=NSBezierPath(ovalIn:CGRect(x:6,y:8,width:116,height:116))
        NSGradient(colors:[rgb(0xffef96),rgb(0xf6b838),rgb(0xd68113)])?.draw(in:rim,angle:90)
        rgb(0xffdd70).setStroke();rim.lineWidth=2;rim.stroke()
        let inner=NSBezierPath(ovalIn:CGRect(x:15,y:17,width:98,height:98))
        NSGradient(colors:[rgb(0xffe87a),rgb(0xffcb45),rgb(0xed9f20)])?.draw(in:inner,angle:90)
        rgb(0xae620f).setStroke();inner.lineWidth=4;inner.stroke()
        let inside=NSBezierPath(ovalIn:CGRect(x:20,y:22,width:88,height:88))
        rgb(0xffed91).withAlphaComponent(0.72).setStroke();inside.lineWidth=1.5;inside.stroke()
        // Royal portrait engraving: graceful neck, broad bill and a single
        // monocle, all contained inside the circular field. The silhouette
        // remains recognizable even when the fine chain becomes subpixel.
        let duck=NSBezierPath();duck.move(to:P(37,43))
        duck.curve(to:P(49,57),controlPoint1:P(39,48),controlPoint2:P(47,49))
        duck.curve(to:P(55,75),controlPoint1:P(52,63),controlPoint2:P(53,70))
        duck.curve(to:P(74,87),controlPoint1:P(58,85),controlPoint2:P(66,89))
        duck.curve(to:P(88,77),controlPoint1:P(82,87),controlPoint2:P(87,82))
        duck.line(to:P(90,70))
        duck.curve(to:P(85,62),controlPoint1:P(90,66),controlPoint2:P(87,64))
        duck.curve(to:P(76,44),controlPoint1:P(81,52),controlPoint2:P(76,50))
        duck.curve(to:P(86,38),controlPoint1:P(77,42),controlPoint2:P(82,40))
        duck.curve(to:P(64,29),controlPoint1:P(81,32),controlPoint2:P(73,29))
        duck.curve(to:P(37,43),controlPoint1:P(52,29),controlPoint2:P(43,34));duck.close()
        rgb(0x8e470d).setFill();duck.fill()
        rgb(0xffe991).setStroke();duck.lineWidth=1.3;duck.stroke()
        // Full bill rather than a pointed beak, kept visually separated
        // from the neck by the darker recessed engraving.
        let bill=NSBezierPath();bill.move(to:P(86,75));bill.curve(to:P(100,70),controlPoint1:P(91,73),controlPoint2:P(97,72))
        bill.curve(to:P(101,64),controlPoint1:P(103,68),controlPoint2:P(104,66))
        bill.curve(to:P(87,63),controlPoint1:P(98,62),controlPoint2:P(91,62))
        bill.curve(to:P(86,75),controlPoint1:P(86,66),controlPoint2:P(85,70));bill.close()
        rgb(0xc7781b).setFill();bill.fill();rgb(0xffe991).setStroke();bill.lineWidth=1.25;bill.stroke()
        let monocle=NSBezierPath(ovalIn:CGRect(x:70,y:73,width:10,height:10))
        rgb(0xffe991).setStroke();monocle.lineWidth=1.65;monocle.stroke()
        ellipse(CGRect(x:74,y:77,width:2.6,height:2.6),rgb(0xffe991))
        let chain=NSBezierPath();chain.move(to:P(79,74));chain.curve(to:P(68,49),controlPoint1:P(85,62),controlPoint2:P(72,61));chain.lineCapStyle = .round
        rgb(0xffe991).setStroke();chain.lineWidth=1.25;chain.stroke()
        let crown=NSBezierPath();crown.move(to:P(65.6,87));crown.line(to:P(62.4,96.4));crown.line(to:P(70.4,92.5));crown.line(to:P(76,100.3));crown.line(to:P(81.6,92.5));crown.line(to:P(90.4,96.4));crown.line(to:P(86.4,87));crown.close()
        rgb(0x8e470d).setFill();crown.fill()
        rgb(0xffe991).setStroke();crown.lineWidth=1.2;crown.lineJoinStyle = .round;crown.stroke()
        for dot in [P(62.4,97.2),P(76,101.1),P(90.4,97.2)] {ellipse(CGRect(x:dot.x-2,y:dot.y-2,width:4,height:4),rgb(0x8e470d))}
        NSGraphicsContext.restoreGraphicsState()
    }
    static let image:NSImage = {
        if let url=Bundle.main.url(forResource:"QuackCoin",withExtension:"png"),let asset=NSImage(contentsOf:url){return asset}
        return NSImage(size:CGSize(width:128,height:128),flipped:false){ rect in draw(in:rect);return true }
    }()
}

final class GooseFXView:NSView {
    var head=CGPoint.zero,bill=CGPoint.zero
    var honk:CGFloat=0,heart:CGFloat=0,anger:CGFloat=1,thinking=false,sleeping=false
    var time:CGFloat=0
    var coinAmount=0
    var coinProgress:CGFloat=1
    override var isOpaque:Bool{false}
    override func draw(_ dirtyRect:CGRect) {
        if honk>0 {
            // Three short white rays in the direction of the real bill.
            let angle=atan2(bill.y-head.y,bill.x-head.x)
            for i in -1...1 {
                let a=angle+CGFloat(i)*0.43
                let offset=6+honk*15
                let start=P(bill.x+cos(a)*offset,bill.y+sin(a)*offset)
                let end=P(start.x+cos(a)*(10+CGFloat(1-abs(i))*5),start.y+sin(a)*(10+CGFloat(1-abs(i))*5))
                let ray=NSBezierPath();ray.move(to:start);ray.line(to:end);ray.lineCapStyle = .round
                // A very faint shadow makes the white strokes visible on white windows.
                NSGraphicsContext.saveGraphicsState()
                let shadow=NSShadow();shadow.shadowColor=NSColor.black.withAlphaComponent(0.30);shadow.shadowBlurRadius=2;shadow.set()
                NSColor.white.withAlphaComponent(min(1,honk*1.9)).setStroke();ray.lineWidth=2.6;ray.stroke()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        if heart>0 && heart<1 {
            for i in 0..<4 {
                let t=max(0,min(1,(heart-Double(i)*0.085)/0.75))
                if t<=0 || t>=1 {continue}
                let x=head.x+CGFloat(i-1)*14+sin(t*5+CGFloat(i))*5
                let y=head.y+10+t*45
                let size:CGFloat=12+CGFloat(i%2)*4
                NSGraphicsContext.saveGraphicsState()
                let transform=NSAffineTransform();transform.translateX(by:x,yBy:y);transform.scale(by:size/20);transform.concat()
                let p=NSBezierPath();p.move(to:P(0,-7));p.curve(to:P(-10,3),controlPoint1:P(-5,-3),controlPoint2:P(-10,-1))
                p.curve(to:P(0,6),controlPoint1:P(-10,11),controlPoint2:P(-3,12))
                p.curve(to:P(10,3),controlPoint1:P(3,12),controlPoint2:P(10,11))
                p.curve(to:P(0,-7),controlPoint1:P(10,-1),controlPoint2:P(5,-3));p.close()
                rgb(i%2==0 ? 0xf05b7a:0xff9fb0, min(1,t*8)*(1-t)).setFill();p.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        if anger>0 && anger<1 {
            let t=anger
            let alpha=min(1,t*12)*min(1,(1-t)*4)
            let center=P(head.x+16+sin(time*8)*1.5,head.y+19+t*12)
            let scale=1+sin(t*CGFloat.pi)*0.32
            NSGraphicsContext.saveGraphicsState()
            let tr=NSAffineTransform();tr.translateX(by:center.x,yBy:center.y);tr.scale(by:scale);tr.concat()
            let p=NSBezierPath()
            for sx:CGFloat in [-1,1] {for sy:CGFloat in [-1,1] {
                p.move(to:P(sx*7,sy*1))
                p.curve(to:P(sx*1,sy*7),controlPoint1:P(sx*2.5,sy*1.5),controlPoint2:P(sx*1.5,sy*2.5))
            }}
            p.lineCapStyle = .round;p.lineWidth=3.2
            let shadow=NSShadow();shadow.shadowColor=rgb(0x842026,alpha*0.34);shadow.shadowBlurRadius=2;shadow.set()
            rgb(0xf14751,alpha).setStroke();p.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }
        if sleeping {
            for i in 0..<3 {
                let t=(time*0.48+CGFloat(i)/3).truncatingRemainder(dividingBy:1)
                let alpha=min(1,t*5)*(1-t)
                let pos=P(head.x+12+t*22,head.y+9+t*49)
                let label=i==0 ? "Z":"z"
                (label as NSString).draw(at:pos,withAttributes:[.font:NSFont.systemFont(ofSize:11+t*10,weight:.bold),.foregroundColor:rgb(0x799bd7,alpha)])
            }
        }
        if coinAmount>0 && coinProgress>=0 && coinProgress<1 {
            // Short, non-blocking reward drift; positive rewards only. The
            // same crown/duck icon appears in the persistent wallet.
            let t=coinProgress
            let alpha=min(1,t*12)*min(1,(1-t)*2.6)
            let x=head.x-7+sin(t*2.2)*4
            // The reward drifts continuously upward and dissolves, with
            // enough transparent panel height to keep it fully visible.
            let y=head.y+15+76*t
            NSGraphicsContext.saveGraphicsState()
            let shadow=NSShadow();shadow.shadowColor=rgb(0x201006,alpha*0.44);shadow.shadowBlurRadius=3;shadow.shadowOffset=CGSize(width:0,height:-1);shadow.set()
            let label="+\(coinAmount)" as NSString
            let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:17,weight:.heavy),.foregroundColor:rgb(0xffd452,alpha),.strokeColor:rgb(0x6a3b0e,alpha),.strokeWidth:-2.8]
            let textWidth=label.size(withAttributes:attrs).width
            let width=textWidth+22
            let start=x-width/2
            label.draw(at:P(start,y),withAttributes:attrs)
            QuackCoinArt.image.draw(in:CGRect(x:start+textWidth+3,y:y-1,width:21,height:21),from:.zero,operation:.sourceOver,fraction:alpha)
            NSGraphicsContext.restoreGraphicsState()
        }
        if thinking {
            // Elliptical orbit of stars, paired with head wobble in the 3D rig.
            for i in 0..<3 {
                let a=time*3+CGFloat(i)*2*CGFloat.pi/3
                let x=head.x+cos(a)*23,y=head.y+17+sin(a)*8
                let r:CGFloat=3.0+(sin(a)+1)*1.1
                let star=NSBezierPath()
                for j in 0..<8 {
                    let a2=CGFloat(j)*CGFloat.pi/4
                    let rad=j%2==0 ? r:r*0.32
                    let point=P(x+cos(a2)*rad,y+sin(a2)*rad)
                    if j==0{star.move(to:point)}else{star.line(to:point)}
                }
                star.close();rgb(0xffd16a,0.68+0.25*sin(a)).setFill();star.fill()
            }

        }
    }
}

@MainActor extension GooseApp {
    /// Rare idle scene. A manual action asks the goose to return before
    /// being dispatched; dragging cancels at its present visible position.
    func cancelEdgeHide(now:Double,restore:Bool) {
        guard edgeHide != nil else{return}
        edgeHide=nil;nextEdgeHide=now+Double.random(in:160...420)
        if restore {
            position=clampGoal(position,screen:screenFor(position));goal=position
            walkingSpeed=0;goose.walking=false
            if panel != nil {placeGoose();goose.syncPose()}
        }
    }
    @discardableResult func tickEdgeHide(now:Double,dt:Double,allowStart:Bool)->Bool {
        if var scene=edgeHide {
            // If a monitor is removed, its old invisible coordinates are
            // invalid. Recover at the nearest actual monitor once.
            guard NSScreen.screens.contains(where:{$0.frame==scene.physical}),scene.pet==petSize,!hidden,!isNapping else {
                cancelEdgeHide(now:now,restore:true);return false
            }
            if dragOffset != nil {
                cancelEdgeHide(now:now,restore:false);return false
            }
            let manual=interactionMenuVisible || chatInProgress || follow || GooseUpdater.shared.isPresentingAlert || actionQueue.entries.contains(where:{$0.manual})
            if manual || journey != nil || pull != nil || chaseAt != nil || layerTransition != nil {scene.requestReturn(now:now)}
            let sample=scene.advance(now:now,dt:dt)
            position=sample.point;goal=position
            goose.walking=sample.walking;walkingSpeed=sample.distance/max(0.001,dt)
            if let angle=sample.heading {
                let heading=angle+(sample.backward ? CGFloat.pi:0)
                goose.screenHeading=heading
                if abs(cos(heading))>0.025{goose.facing=cos(heading)>0 ? 1:-1}
            }
            if sample.distance>0 {advanceGait(distance:sample.distance,dt:dt,backward:sample.backward)}
            else {goose.phase+=dt*1.7*goose.effectiveTempo}
            if sample.done {
                edgeHide=nil;walkingSpeed=0
                nextMove=now+2.5;nextLayer=max(nextLayer,now+12)
                nextEdgeHide=now+Double.random(in:160...420)
                if !hidden,!panel.isVisible {panel.orderFrontRegardless()}
            }else{edgeHide=scene}
            return true
        }
        guard allowStart,now>=nextEdgeHide,!hidden,!actionBusy,!contextThinking,
              !follow,!returningHome,now>=fleeUntil,!actualUnder,!goose.walking,
              actionQueue.isEmpty,!goose.thinking,bubble?.isVisible != true,
              activeIdleRoutine==nil,NSEvent.pressedMouseButtons==0 else{return false}
        let display=screenFor(position)
        let others=NSScreen.screens.map(\.frame).filter{$0 != display.frame}
        guard let scene=GooseEdgeHide(now:now,position:position,physical:display.frame,
                    screen:display.visibleFrame,otherFrames:others,pet:petSize,
                    seed:UInt64.random(in:UInt64.min...UInt64.max)) else {
            nextEdgeHide=now+70;return false
        }
        cancelIdleRoutine();edgeHide=scene;walkingSpeed=0;goal=position
        return true
    }
    private func finishMudPanic(now:Double) {
        goal=position;returningHome=false
        fleeUntil=0;nextMove=max(nextMove,now+1.5)
        reactionUntil=max(reactionUntil,now+3)
        nextPrank=max(nextPrank,now+3)
        actionQueue.remove{!$0.manual && $0.action == .steal}
    }
    @discardableResult func tickMudPanic(now:Double,dt:Double,mouse:CGPoint)->Bool {
        guard mudPanic.busy else{return false}
        let display=screenFor(position)
        let result=mudPanic.advance(dt:dt,position:position,mouse:mouse,visible:display.visibleFrame,pet:petSize,scale:sizeFactor)
        let distance=hypot(result.point.x-position.x,result.point.y-position.y)
        position=result.point;goal=position;walkingSpeed=result.speed
        goose.screenHeading=result.heading
        if abs(cos(result.heading))>0.025{goose.facing=cos(result.heading)>0 ? 1:-1}
        goose.walking=distance>0.01
        if distance>0{advanceGait(distance:distance,dt:dt)}
        return true
    }
    func reactToMouse(now:Double,dt:Double,mouse:CGPoint) {
        let center=P(position.x+petSize.width/2,position.y+petSize.height/2)
        let near=hypot(mouse.x-center.x,mouse.y-center.y)<125*sizeFactor
        let safe = edgeHide==nil && !hidden && !interactionMenuVisible && !GooseUpdater.shared.isPresentingAlert && !chatInProgress && !isNapping && activeTask==nil && !manualPrank && dragOffset==nil && journey==nil && layerTransition==nil && chaseAt==nil && pull==nil && !contextThinking && !actualUnder && NSEvent.pressedMouseButtons==0
        let allowed=safe && actionQueue.isEmpty && honkRemaining==0 && now>=honkUntil
        let fresh=muddySteps>0 || (tracks.last.map{now-$0.born<=1.1} ?? false)
        let panic=mudPanic.observe(now:now,dt:dt,mouse:mouse,center:center,scale:sizeFactor,fresh:fresh,
            allowed:safe && mudEnabled && goose.hasFeet,mayStart:allowed,duration:Double.random(in:3...7))
        switch panic {
        case .started:
            cancelIdleRoutine();returningHome=false;fleeUntil=0
            actionQueue.remove{!$0.manual && $0.action == .steal}
            _=gesture.sample(now:now,mouse:mouse,near:false)
            return
        case .running:
            _=gesture.sample(now:now,mouse:mouse,near:false)
            return
        case .ended:
            finishMudPanic(now:now);_=gesture.sample(now:now,mouse:mouse,near:false)
            return
        case .none:break
        }
        let triggered=gesture.sample(now:now,mouse:mouse,near:near && allowed)
        guard triggered,allowed,now>reactionUntil else{return}
        reactionUntil=now+5
        switch GooseGesture.reaction(roll:Double.random(in:0..<1),prank:prankEnabled && hotkey.registered && now>=nextPrank,grabChance:temperament.grabChance) {
        case .grab:
            chaseMoving=true;chaseAt=now;manualPrank=false;cursorRewardManual=false;applyLayer(forceFront:true)
        case .flee:
            let dx=center.x-mouse.x,dy=center.y-mouse.y,len=max(8,hypot(dx,dy))
            let frame=screenFor(center)
            goal=clampGoal(P(position.x+dx/len*220,position.y+dy/len*170+CGFloat.random(in:-35...35)),screen:frame)
            fleeUntil=now+1.3;nextMove=fleeUntil+1.8
        case .hearts:
            heartStart=now;goal=position;nextMove=now+2
        }
    }
    func updateFX(now:Double) {
        guard let fxPanel else{return}
        let hearts=(now-heartStart)/1.45
        let think=goose.thinking
        let sleep=isNapping
        let anger=(now-angerStart)/1.55
        let angry=angerStart>0 && anger>0 && anger<1 && !sleep
        let coinProgress=(now-coinRewardAt)/1.9
        let coin=coinRewardAmount>0 && coinRewardAt>0 && coinProgress>=0 && coinProgress<1
        guard !hidden,!actualUnder,goose.burrow<0.2,(goose.honk>0 || (hearts>0 && hearts<1) || think || sleep || coin || angry) else{fxPanel.orderOut(nil);return}
        // Anchor the effect panel to the head, not the entire desktop.
        let head=goose.headAnchor,bill=goose.beakAnchor
        let origin=P(position.x+head.x-110,position.y+head.y-60)
        if hypot(fxPanel.frame.minX-origin.x,fxPanel.frame.minY-origin.y)>0.45{fxPanel.setFrameOrigin(origin)}
        let level=NSWindow.Level(rawValue:panel.level.rawValue+2);if fxPanel.level != level{fxPanel.level=level}
        fxView.head=P(110,60);fxView.bill=P(110+bill.x-head.x,60+bill.y-head.y)
        fxView.honk=goose.honk;fxView.heart=CGFloat(max(0,min(1,hearts)));fxView.anger=angry ? CGFloat(anger):1;fxView.thinking=think;fxView.sleeping=sleep
        fxView.coinAmount=coin ? coinRewardAmount:0;fxView.coinProgress=CGFloat(max(0,min(1,coinProgress)))
        // Ambient thinking is visual only; the chat owns its textual progress.
        fxView.time=CGFloat(now.truncatingRemainder(dividingBy:1000))
        fxView.needsDisplay=true
        if !fxPanel.isVisible{fxPanel.orderFrontRegardless()}
    }
}
