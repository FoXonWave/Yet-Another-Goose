import Foundation
import CoreGraphics

/// Geometry of real displays, independent of AppKit and the animation loop.
/// Logical goose origins can pass through a shared monitor edge, but never
/// through an uncovered desktop gap. Intentional delivery exits bypass this.
struct GooseScreenMotion {
    static func finite(_ p:CGPoint)->Bool {p.x.isFinite && p.y.isFinite}
    static func contains(_ f:CGRect,_ p:CGPoint)->Bool {
        finite(p) && p.x>=f.minX && p.x<=f.maxX && p.y>=f.minY && p.y<=f.maxY
    }
    static func clampPoint(_ p:CGPoint,to f:CGRect)->CGPoint {
        guard finite(p) else{return CGPoint(x:f.midX,y:f.midY)}
        return CGPoint(x:min(f.maxX,max(f.minX,p.x)),y:min(f.maxY,max(f.minY,p.y)))
    }
    static func safeOrigin(_ p:CGPoint,visible f:CGRect,pet:CGSize)->CGPoint {
        let left=f.minX+min(10,max(0,f.width/2)),bottom=f.minY+min(7,max(0,f.height/2))
        let right=max(left,f.maxX-pet.width-10),top=max(bottom,f.maxY-pet.height-7)
        return clampPoint(p,to:CGRect(x:left,y:bottom,width:right-left,height:top-bottom))
    }
    static func nearestIndex(_ p:CGPoint,frames:[CGRect])->Int? {
        guard !frames.isEmpty else{return nil}
        if let i=frames.firstIndex(where:{contains($0,p)}) {return i}
        guard finite(p) else{return 0}
        func distance(_ f:CGRect)->CGFloat {let q=clampPoint(p,to:f);return hypot(q.x-p.x,q.y-p.y)}
        return frames.indices.min{distance(frames[$0])<distance(frames[$1])}
    }
    /// Repairs only normal locomotion; callers must not use it during an
    /// intentional offscreen delivery. An invalid origin invalidates its goal.
    static func repair(position:CGPoint,goal:CGPoint,frames:[CGRect],visible:[CGRect],pet:CGSize,fallback:CGPoint)->(position:CGPoint,goal:CGPoint,relocated:Bool) {
        guard !frames.isEmpty,frames.count==visible.count else{return (position,position,false)}
        if !frames.contains(where:{contains($0,position)}) {
            let origin=finite(position) ? position:fallback
            let index=nearestIndex(origin,frames:frames) ?? 0
            // Correct only the part outside the real display. Then walk to
            // a safe interior origin instead of snapping a whole goose-width.
            let boundary=clampPoint(origin,to:frames[index])
            let fixed=safeOrigin(boundary,visible:visible[index],pet:pet)
            return (boundary,fixed,true)
        }
        if !frames.contains(where:{contains($0,goal)}) {
            let target=finite(goal) ? goal:position
            let index=nearestIndex(target,frames:frames) ?? 0
            return (position,safeOrigin(target,visible:visible[index],pet:pet),false)
        }
        return (position,goal,false)
    }
    /// A line is safe exactly when its parametric intersections with the
    /// rectangles form a contiguous interval from t=0 through t=1.
    static func segmentCovered(from a:CGPoint,to b:CGPoint,frames:[CGRect])->Bool {
        guard finite(a),finite(b) else{return false}
        let dx=b.x-a.x,dy=b.y-a.y
        func interval(_ frame:CGRect)->(CGFloat,CGFloat)? {
            var low:CGFloat=0,high:CGFloat=1
            func clip(_ origin:CGFloat,_ delta:CGFloat,_ lo:CGFloat,_ hi:CGFloat)->Bool {
                if abs(delta)<0.000001 {return origin>=lo && origin<=hi}
                let t1=(lo-origin)/delta,t2=(hi-origin)/delta
                low=max(low,min(t1,t2));high=min(high,max(t1,t2))
                return low<=high
            }
            guard clip(a.x,dx,frame.minX,frame.maxX),clip(a.y,dy,frame.minY,frame.maxY) else{return nil}
            return (low,high)
        }
        let sections=frames.compactMap(interval).sorted{$0.0<$1.0}
        var covered:CGFloat=0
        for (lo,hi) in sections {
            if lo>covered+0.000001 {return false}
            covered=max(covered,hi)
            if covered>=1-0.000001 {return true}
        }
        return false
    }
    /// Return a point a few pixels inside the next display. The offset keeps
    /// the walk from stopping just before a seam on a small arrival radius.
    private static func portal(from a:CGRect,to b:CGRect,toward goal:CGPoint)->CGPoint? {
        let x0=max(a.minX,b.minX),x1=min(a.maxX,b.maxX),y0=max(a.minY,b.minY),y1=min(a.maxY,b.maxY)
        guard x1>=x0,y1>=y0 else{return nil}
        let w=x1-x0,h=y1-y0
        // A corner alone is not a traversable edge.
        if w<0.001 && h<0.001{return nil}
        if w<0.001 {
            let margin=min(10,h/2)
            let y=min(y1-margin,max(y0+margin,goal.y)),x=b.midX>a.midX ? min(b.maxX,x1+5):max(b.minX,x0-5)
            return CGPoint(x:x,y:y)
        }
        if h<0.001 {
            let margin=min(10,w/2)
            let x=min(x1-margin,max(x0+margin,goal.x)),y=b.midY>a.midY ? min(b.maxY,y1+5):max(b.minY,y0-5)
            return CGPoint(x:x,y:y)
        }
        return CGPoint(x:(x0+x1)/2,y:(y0+y1)/2)
    }
    static func waypoint(from start:CGPoint,to goal:CGPoint,frames:[CGRect])->CGPoint? {
        guard frames.contains(where:{contains($0,start)}),frames.contains(where:{contains($0,goal)}) else{return nil}
        if frames.contains(where:{contains($0,start) && contains($0,goal)}) || segmentCovered(from:start,to:goal,frames:frames){return goal}
        guard let a=nearestIndex(start,frames:frames),let b=nearestIndex(goal,frames:frames) else{return nil}
        if a==b{return goal}
        var queue=[a],visited:Set<Int>=[a],previous:[Int:Int]=[:]
        while !queue.isEmpty {
            let index=queue.removeFirst()
            if index==b{break}
            for next in frames.indices where !visited.contains(next) {
                if portal(from:frames[index],to:frames[next],toward:goal) != nil {
                    previous[next]=index;visited.insert(next);queue.append(next)
                }
            }
        }
        guard visited.contains(b) else{return nil}
        var next=b
        while let parent=previous[next],parent != a {next=parent}
        guard next != a,let cross=portal(from:frames[a],to:frames[next],toward:goal) else{return nil}
        if segmentCovered(from:start,to:cross,frames:frames){return cross}
        // When already beside a staggered edge, walking diagonally straight
        // to the point inside the next display could cross the gap too soon.
        // First approach the doorway on the current display, then cross it.
        let edge=clampPoint(cross,to:frames[a])
        if hypot(edge.x-start.x,edge.y-start.y)>0.001,
           segmentCovered(from:start,to:edge,frames:frames){return edge}
        return nil
    }
    static func fixtureChecks()->Bool {
        let one=CGRect(x:0,y:0,width:1440,height:900)
        let two=CGRect(x:1440,y:500,width:1920,height:1080)
        let three=CGRect(x:3360,y:900,width:1600,height:900)
        let separate=CGRect(x:1600,y:0,width:1200,height:800)
        let p=CGPoint(x:1320,y:180),q=CGPoint(x:1900,y:600)
        guard nearestIndex(CGPoint(x:1450,y:440),frames:[one,two])==0,
              !segmentCovered(from:p,to:q,frames:[one,two]),
              waypoint(from:p,to:q,frames:[one,separate])==nil,
              let first=waypoint(from:p,to:q,frames:[one,two]),first != q,
              contains(two,first),segmentCovered(from:p,to:first,frames:[one,two]),
              waypoint(from:first,to:q,frames:[one,two])==q,
              waypoint(from:CGPoint(x:100,y:100),to:CGPoint(x:300,y:300),frames:[one])==CGPoint(x:300,y:300) else{return false}
        let nearEdge=CGPoint(x:1439.5,y:100),otherGoal=CGPoint(x:1750,y:510)
        guard let doorway=waypoint(from:nearEdge,to:otherGoal,frames:[one,two]),
              doorway.x==one.maxX,contains(two,doorway),segmentCovered(from:nearEdge,to:doorway,frames:[one,two]),
              waypoint(from:doorway,to:otherGoal,frames:[one,two])==otherGoal else{return false}
        let corner=CGRect(x:1440,y:900,width:800,height:600)
        guard waypoint(from:p,to:CGPoint(x:1500,y:1000),frames:[one,corner])==nil else{return false}
        // Simulate a complete trip across three staggered displays at normal
        // frame increments; every individual step remains on a real display.
        let frames=[one,two,three],target=CGPoint(x:3900,y:1200)
        var pos=CGPoint(x:1200,y:160),reached=false
        for _ in 0..<4000 {
            guard let waypoint=waypoint(from:pos,to:target,frames:frames) else{return false}
            let d=hypot(waypoint.x-pos.x,waypoint.y-pos.y)
            if d<0.001 {if waypoint==target{reached=true;break};return false}
            let step=min(d,8)
            let next=CGPoint(x:pos.x+(waypoint.x-pos.x)/d*step,y:pos.y+(waypoint.y-pos.y)/d*step)
            guard segmentCovered(from:pos,to:next,frames:frames) else{return false}
            pos=next
        }
        guard reached else{return false}
        // Simulate a stale off-screen goal after pulling the cursor or a
        // monitor removal: repair locally, never jump toward the cursor.
        let stale=CGPoint(x:-120,y:740),pet=CGSize(width:194,height:156),mouse=CGPoint(x:3000,y:900)
        let recovered=repair(position:stale,goal:CGPoint(x:-900,y:740),frames:[one,two],visible:[one,two],pet:pet,fallback:mouse)
        guard recovered.relocated,contains(one,recovered.position),recovered.position.x==0,recovered.position.y==740,
              recovered.goal.x==10,recovered.goal.y==737,segmentCovered(from:recovered.position,to:recovered.goal,frames:[one,two]) else{return false}
        let stable=repair(position:recovered.position,goal:recovered.goal,frames:[one,two],visible:[one,two],pet:pet,fallback:mouse)
        guard !stable.relocated,stable.position==recovered.position,stable.goal==recovered.goal else{return false}
        let invalidGoal=repair(position:p,goal:stale,frames:[one,two],visible:[one,two],pet:pet,fallback:mouse)
        return !invalidGoal.relocated && invalidGoal.position==p && contains(one,invalidGoal.goal)
    }
}

/// A bounded, distance-parametrized delivery route. The pet runs the wavy
/// curve itself, not a sequence of targets that it must stop at and turn.
struct GooseDeliveryCurve {
    let start:CGPoint
    let end:CGPoint
    let points:[CGPoint]
    let distances:[CGFloat]
    var length:CGFloat {distances.last ?? 0}

    init(from start:CGPoint,to end:CGPoint,screen:CGRect,pet:CGSize,vertical:Bool=false,seed:UInt64) {
        self.start=start;self.end=end
        let span=hypot(end.x-start.x,end.y-start.y)
        // A deterministic PRNG also lets offline fixtures exercise the same
        // generator as the production random journeys.
        var state=seed
        func random()->CGFloat {
            state=state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state>>32)&0xffff_ffff)/CGFloat(UInt32.max)
        }
        let amplitude=min(100,max(22,span*0.15))*(0.72+random()*0.42)
        let cycles=0.8+random()*0.85
        let phase=random()*2*CGFloat.pi
        let phase2=random()*2*CGFloat.pi
        let n=max(100,min(500,Int(ceil(span/3))))
        let low=vertical ? screen.minX+8:screen.minY+8
        let high=max(low,vertical ? screen.maxX-pet.width-8:screen.maxY-pet.height-8)
        let startCross=vertical ? start.x:start.y
        let endCross=vertical ? end.x:end.y
        func wave(_ t:CGFloat)->CGFloat {
            let envelope=pow(sin(CGFloat.pi*t),2)
            return envelope*(0.83*sin(2*CGFloat.pi*cycles*t+phase)+0.17*sin(2*CGFloat.pi*t+phase2))*amplitude
        }
        // Limit the entire wave rather than clipping individual points.
        // A hard clamp introduces flat segments and visible angle changes.
        // Expand the allowed window only enough to retain actual endpoints.
        let minCross=min(low,startCross,endCross),maxCross=max(high,startCross,endCross)
        var scale:CGFloat=1
        for i in 1..<n {
            let t=CGFloat(i)/CGFloat(n),base=startCross+(endCross-startCross)*t,w=wave(t)
            if w>0.001 {scale=min(scale,(maxCross-base)/w)}
            if w < -0.001 {scale=min(scale,(base-minCross)/(-w))}
        }
        scale=max(0,min(1,scale))
        var p=[start],d:[CGFloat]=[0]
        for i in 1...n {
            let t=CGFloat(i)/CGFloat(n)
            let offset=wave(t)*scale
            let next=i==n ? end:CGPoint(x:start.x+(end.x-start.x)*t+(vertical ? offset:0),
                                          y:start.y+(end.y-start.y)*t+(vertical ? 0:offset))
            let prev=p[p.count-1]
            p.append(next);d.append(d[d.count-1]+hypot(next.x-prev.x,next.y-prev.y))
        }
        points=p;distances=d
    }
    func point(at distance:CGFloat)->CGPoint {
        guard length>0,distance>0 else{return start}
        guard distance<length else{return end}
        var lo=0,hi=distances.count-1
        while hi-lo>1 {
            let mid=(lo+hi)/2
            if distances[mid]<=distance {lo=mid}else{hi=mid}
        }
        let t=(distance-distances[lo])/max(0.000001,distances[hi]-distances[lo])
        return CGPoint(x:points[lo].x+(points[hi].x-points[lo].x)*t,
                       y:points[lo].y+(points[hi].y-points[lo].y)*t)
    }
    func heading(at distance:CGFloat)->CGFloat {
        let delta=min(3,max(0.1,length*0.01))
        let a=point(at:max(0,distance-delta)),b=point(at:min(length,distance+delta))
        return atan2(b.y-a.y,b.x-a.x)
    }
}

/// Cruise at approximately constant world-space speed, with smooth
/// acceleration only at departure and braking only at the final destination.
struct GooseDeliveryMotion {
    let curve:GooseDeliveryCurve
    let speed:CGFloat
    let ramp:Double
    let duration:Double
    private(set) var elapsed:Double=0
    private(set) var distance:CGFloat=0
    var progress:CGFloat {curve.length>0 ? distance/curve.length:1}
    init(curve:GooseDeliveryCurve,speed:CGFloat) {
        self.curve=curve;self.speed=max(1,speed)
        let cruise=Double(curve.length/max(1,speed))
        ramp=min(0.40,cruise)
        duration=cruise+ramp
    }
    mutating func advance(dt:Double)->(point:CGPoint,heading:CGFloat,moved:CGFloat,done:Bool) {
        let old=distance
        elapsed=min(duration,elapsed+max(0,min(0.045,dt)))
        func integral(_ t:Double)->Double {
            guard ramp>0 else{return t}
            let u=max(0,min(1,t/ramp))
            // Integral of smoothstep velocity (zero acceleration at joins).
            return ramp*(pow(u,3)-0.5*pow(u,4))
        }
        if elapsed>=duration {distance=curve.length}
        else if elapsed<ramp {distance=speed*CGFloat(integral(elapsed))}
        else if elapsed>duration-ramp {distance=curve.length-speed*CGFloat(integral(duration-elapsed))}
        else {distance=speed*CGFloat(elapsed-ramp*0.5)}
        return (curve.point(at:distance),curve.heading(at:distance),max(0,distance-old),elapsed>=duration)
    }
}

/// Select a real exposed edge of the source monitor. At a shared monitor
/// boundary prefer another free horizontal edge or, if needed, top/bottom.
struct GooseDeliveryExit {
    let point:CGPoint
    let side:CGFloat
    let vertical:Bool
    var isExposed:Bool=true
    static func choose(screen:CGRect,physical:CGRect,otherFrames:[CGRect],position:CGPoint,pet:CGSize,jitter:CGFloat)->Self {
        var options=[(Self,CGFloat)]()
        let preferred:CGFloat=position.x+pet.width/2<screen.midX ? -1:1
        func candidates(low:CGFloat,high:CGFloat,near:CGFloat)->[CGFloat] {
            let hi=max(low,high),p=max(low,min(hi,near+jitter))
            var values=[p,low,hi]
            if hi-low>1 {
                let n=max(1,Int(ceil((hi-low)/32)))
                values += (0...n).map {low+(hi-low)*CGFloat($0)/CGFloat(n)}
            }
            return values
        }
        func clear(_ box:CGRect)->Bool {
            otherFrames.allSatisfy {f in let r=f.intersection(box);return r.isNull || r.width<0.5 || r.height<0.5}
        }
        let exitPad:CGFloat=36
        for sign:CGFloat in [-1,1] {
            for y in candidates(low:screen.minY+12,high:screen.maxY-pet.height-12,near:position.y) {
                let x=sign<0 ? physical.minX-pet.width-25:physical.maxX+25
                let box=CGRect(x:sign<0 ? x:physical.maxX,y:y-exitPad,width:pet.width+25,height:pet.height+2*exitPad)
                guard clear(box) else{continue}
                let score=hypot(x-position.x,y-position.y)+(sign==preferred ? 0:55)+abs(y-position.y-jitter)*0.36
                options.append((Self(point:CGPoint(x:x,y:y),side:sign,vertical:false),score))
            }
            for x in candidates(low:screen.minX+12,high:screen.maxX-pet.width-12,near:position.x) {
                let y=sign<0 ? physical.minY-pet.height-25:physical.maxY+25
                let box=CGRect(x:x-exitPad,y:sign<0 ? y:physical.maxY,width:pet.width+2*exitPad,height:pet.height+25)
                guard clear(box) else{continue}
                let score=hypot(x-position.x,y-position.y)+130+abs(x-position.x-jitter)*0.36
                options.append((Self(point:CGPoint(x:x,y:y),side:preferred,vertical:true),score))
            }
        }
        // Prefer horizontal delivery unless there is no exposed horizontal
        // edge on this monitor (which can occur in a multi-monitor row).
        if let best=options.filter({!$0.0.vertical}).min(by:{$0.1<$1.1}) ?? options.min(by:{$0.1<$1.1}){return best.0}
        let y=max(screen.minY+12,min(position.y+jitter,screen.maxY-pet.height-12))
        return Self(point:CGPoint(x:preferred<0 ? physical.minX-pet.width-25:physical.maxX+25,y:y),side:preferred,vertical:false,isExposed:false)
    }
    static func fixtureChecks()->Bool {
        let screen=CGRect(x:0,y:0,width:1440,height:900),pet=CGSize(width:194,height:156)
        let left=CGRect(x:-1440,y:0,width:1440,height:900),right=CGRect(x:1440,y:0,width:1440,height:900)
        let position=CGPoint(x:250,y:400)
        let chosen=choose(screen:screen,physical:screen,otherFrames:[],position:position,pet:pet,jitter:20)
        guard !chosen.vertical,chosen.side == -1,chosen.point.x < -pet.width else{return false}
        let adjacent=choose(screen:screen,physical:screen,otherFrames:[left],position:position,pet:pet,jitter:20)
        guard !adjacent.vertical,adjacent.side == 1,adjacent.point.x>screen.maxX else{return false}
        let mid=choose(screen:screen,physical:screen,otherFrames:[left,right],position:position,pet:pet,jitter:20)
        guard mid.vertical,mid.point.y<screen.minY-pet.height || mid.point.y>screen.maxY else{return false}
        for seed in 0..<12 {
            for e in [chosen,adjacent,mid] {
                let curve=GooseDeliveryCurve(from:position,to:e.point,screen:screen,pet:pet,vertical:e.vertical,seed:UInt64(seed))
                let other=GooseDeliveryCurve(from:position,to:e.point,screen:screen,pet:pet,vertical:e.vertical,seed:UInt64(seed+1))
                guard curve.start==position,curve.end==e.point,curve.points != other.points,
                      curve.length>hypot(e.point.x-position.x,e.point.y-position.y) else{return false}
                var m=GooseDeliveryMotion(curve:curve,speed:220)
                var previous=position,heading:CGFloat?,maxStep:CGFloat=0,reached=false
                for _ in 0..<2000 {
                    let sample=m.advance(dt:1/60)
                    let step=hypot(sample.point.x-previous.x,sample.point.y-previous.y)
                    if let h=heading,abs(atan2(sin(sample.heading-h),cos(sample.heading-h)))>0.18{return false}
                    if step>220/60+0.015{return false}
                    maxStep=max(maxStep,step);heading=sample.heading;previous=sample.point
                    if sample.done {reached=true;if step>0.3{return false};break}
                }
                guard reached,previous==e.point,maxStep>2.8 else{return false}
            }
        }
        return true
    }
}

/// The goose panics only if caught in the act of leaving a fresh trail.
/// Its state machine is independent from cursor theft and ordinary teasing.
struct GooseMudPanic {
    enum Reaction {case none,started,running,ended}
    private(set) var deadline:Double?
    private(set) var cooldownUntil:Double=0
    private var lastPursuit:Double=0
    private var lastMouse:CGPoint?
    private var heading:CGFloat?
    private var speed:CGFloat=0
    var active:Bool {deadline != nil}
    var busy:Bool {active || (heading != nil && speed>4)}

    mutating func stop(now:Double,cooldown:Double=3) {
        if active{cooldownUntil=max(cooldownUntil,now+cooldown)}
        deadline=nil;heading=nil;speed=0
    }

    /// Compare the two cursor samples against the *same* goose centre. Its
    /// own movement therefore cannot turn a stationary pointer into pursuit.
    mutating func observe(now:Double,dt:Double,mouse:CGPoint,center:CGPoint,
                           scale:CGFloat,fresh:Bool,allowed:Bool,mayStart:Bool,duration:Double)->Reaction {
        let previous=lastMouse;lastMouse=mouse
        let scale=max(0.45,scale)
        let distance=hypot(mouse.x-center.x,mouse.y-center.y)
        let toward=previous.map {hypot($0.x-center.x,$0.y-center.y)-distance} ?? 0
        let approaching=toward>max(0.24,CGFloat(dt)*18)
        if active {
            if allowed,now<(deadline ?? now),distance<max(180,255*scale) {
                if approaching {lastPursuit=now}
                if now-lastPursuit<0.75 {return .running}
            }
            if allowed {
                deadline=nil;cooldownUntil=max(cooldownUntil,now+3)
            }else{stop(now:now)}
            return .ended
        }
        if !allowed,busy{stop(now:now)}
        guard allowed,mayStart,fresh,now>=cooldownUntil,distance<max(85,125*scale),approaching else{return .none}
        deadline=now+max(3,min(7,duration));lastPursuit=now
        heading=nil;speed=0
        return .started
    }

    /// Smooth steering keeps heading changes bounded and looks ahead for
    /// room to run. At a wall, turn along it rather than clamp an outward
    /// destination every frame. Stay on the actual display.
    mutating func advance(dt:Double,position:CGPoint,mouse:CGPoint,visible:CGRect,pet:CGSize,scale:CGFloat)->(point:CGPoint,heading:CGFloat,speed:CGFloat) {
        let t=CGFloat(max(0,min(0.045,dt)))
        let lower=GooseScreenMotion.safeOrigin(CGPoint(x:-CGFloat.greatestFiniteMagnitude,y:-CGFloat.greatestFiniteMagnitude),visible:visible,pet:pet)
        let upper=GooseScreenMotion.safeOrigin(CGPoint(x:CGFloat.greatestFiniteMagnitude,y:CGFloat.greatestFiniteMagnitude),visible:visible,pet:pet)
        let box=CGRect(x:lower.x,y:lower.y,width:max(0,upper.x-lower.x),height:max(0,upper.y-lower.y))
        let center=CGPoint(x:position.x+pet.width/2,y:position.y+pet.height/2)
        let away=atan2(center.y-mouse.y,center.x-mouse.x)
        let cruise=max(235,min(365,288*(0.85+0.15*scale)))
        if active {speed+=(cruise-speed)*(1-exp(-t*9))}
        else {speed*=exp(-t*16)}
        let ahead=max(42,min(158,cruise*0.49))
        func angleDifference(_ a:CGFloat,_ b:CGFloat)->CGFloat {atan2(sin(a-b),cos(a-b))}
        func clearance(_ angle:CGFloat)->CGFloat {
            let dx=cos(angle),dy=sin(angle)
            let x=dx>0.00001 ? (box.maxX-position.x)/dx : dx < -0.00001 ? (box.minX-position.x)/dx:.infinity
            let y=dy>0.00001 ? (box.maxY-position.y)/dy : dy < -0.00001 ? (box.minY-position.y)/dy:.infinity
            return max(0,min(x,y))
        }
        let nearest=GooseScreenMotion.clampPoint(position,to:box)
        if hypot(nearest.x-position.x,nearest.y-position.y)>0.001 {
            // The pet is allowed to start near a real shared monitor edge;
            // walk it gently into its local safe rectangle, never teleport.
            let angle=atan2(nearest.y-position.y,nearest.x-position.x)
            let d=hypot(nearest.x-position.x,nearest.y-position.y),step=min(d,speed*t)
            heading=angle
            return (CGPoint(x:position.x+cos(angle)*step,y:position.y+sin(angle)*step),angle,speed)
        }
        let old=heading ?? away
        if !active {
            let room=clearance(old),step=min(speed*t,room)
            if speed<=4 || room<=0.001 {heading=nil;speed=0}
            return (CGPoint(x:position.x+cos(old)*step,y:position.y+sin(old)*step),old,t>0 ? step/t:0)
        }
        var selected=old,best:CGFloat = -.infinity
        // Include tangents relative to the requested escape, to the last
        // heading, and screen axes. Continuity discourages alternating
        // left/right around corners.
        let directions=(0..<24).map{away+CGFloat($0)*2*CGFloat.pi/24} + [old,0,CGFloat.pi/2,CGFloat.pi,-CGFloat.pi/2]
        for angle in directions {
            let free=min(1,clearance(angle)/ahead)
            let score=2.2*free+1.32*cos(angleDifference(angle,away))+0.78*cos(angleDifference(angle,old))-(free<0.12 ? 2.2:0)
            if score>best{best=score;selected=angle}
        }
        let turn=angleDifference(selected,old)
        var actual=old+min(6.8*t,max(-6.8*t,turn))
        if heading==nil{actual=selected}
        heading=actual
        let room=clearance(actual)
        // Don't move past a real edge even while the model is turning.
        let step=min(speed*t,room)
        let next=CGPoint(x:position.x+cos(actual)*step,y:position.y+sin(actual)*step)
        return (next,actual,t>0 ? step/t:0)
    }
}

extension GooseMudPanic {
    static func fixtureChecks()->Bool {
        let f=CGRect(x:0,y:0,width:1000,height:760),p=CGSize(width:194,height:156)
        let center=CGPoint(x:520,y:340)
        var state=Self()
        guard state.observe(now:0,dt:1/60,mouse:CGPoint(x:760,y:340),center:center,scale:1,fresh:false,allowed:true,mayStart:true,duration:5) == .none,
              state.observe(now:0.02,dt:1/60,mouse:CGPoint(x:620,y:340),center:center,scale:1,fresh:false,allowed:true,mayStart:true,duration:5) == .none,
              state.observe(now:0.04,dt:1/60,mouse:CGPoint(x:610,y:340),center:center,scale:1,fresh:true,allowed:true,mayStart:true,duration:5) == .started,
              state.active,state.deadline==5.04 else{return false}
        var x=CGPoint(x:423,y:262),previous=x,heading:CGFloat?
        let initial=x
        for i in 1...180 {
            let now=0.04+Double(i)/60
            let c=CGPoint(x:x.x+p.width/2,y:x.y+p.height/2)
            let mouse=CGPoint(x:c.x+95,y:c.y)
            // realistic moving chase. When rounding a corner, the new
            // mouse may no longer close, so only inspect step dynamics here.
            let step=state.advance(dt:1/60,position:x,mouse:mouse,visible:f,pet:p,scale:1)
            x=step.point
            if let h=heading,abs(atan2(sin(step.heading-h),cos(step.heading-h)))>0.116{return false}
            if hypot(x.x-previous.x,x.y-previous.y)>6.2 || GooseScreenMotion.safeOrigin(x,visible:f,pet:p) != x{return false}
            heading=step.heading;previous=x
            _=now
        }
        guard hypot(x.x-initial.x,x.y-initial.y)>80 else{return false}
        // A stationary pointer stops the chase and cannot immediately
        // re-trigger it, even with a trail still fresh.
        let m=CGPoint(x:610,y:340)
        guard state.observe(now:0.5,dt:1/60,mouse:m,center:center,scale:1,fresh:true,allowed:true,mayStart:true,duration:5) == .running,
              state.observe(now:0.81,dt:1/60,mouse:m,center:center,scale:1,fresh:true,allowed:true,mayStart:true,duration:5) == .ended,
              !state.active,state.cooldownUntil>3,
              state.observe(now:1,dt:1/60,mouse:CGPoint(x:605,y:340),center:center,scale:1,fresh:true,allowed:true,mayStart:true,duration:5) == .none,
              state.observe(now:4,dt:1/60,mouse:CGPoint(x:600,y:340),center:center,scale:1,fresh:true,allowed:false,mayStart:true,duration:5) == .none else{return false}
        var duration=Self()
        _=duration.observe(now:10,dt:1/60,mouse:CGPoint(x:650,y:340),center:center,scale:1,fresh:true,allowed:true,mayStart:true,duration:7)
        guard duration.observe(now:10.1,dt:1/60,mouse:CGPoint(x:620,y:340),center:center,scale:1,fresh:true,allowed:true,mayStart:true,duration:7) == .started,
              duration.deadline==17.1,
              duration.observe(now:17.1,dt:1/60,mouse:CGPoint(x:610,y:340),center:center,scale:1,fresh:true,allowed:true,mayStart:true,duration:7) == .ended else{return false}
        return true
    }
}

/// A self-contained, bounded hide-and-peek idle scene. No content, card or
/// reward is attached to it. CPU-only test fixtures exercise its actual path.
struct GooseEdgeHide {
    enum Phase:Equatable {case outbound,hidden,peeking,peekHold,retracting,returning}
    private(set) var phase:Phase = .outbound
    let physical:CGRect
    let screen:CGRect
    let pet:CGSize
    let edge:GooseDeliveryExit
    let peek:CGPoint
    let home:CGPoint
    let began:Double
    let returnAt:Double
    let hardDeadline:Double
    private(set) var position:CGPoint
    private var motion:GooseDeliveryMotion?
    private var nextAt:Double=0
    private var seed:UInt64
    private(set) var peeks=0
    var isReturning:Bool {phase == .returning}
    init?(now:Double,position:CGPoint,physical:CGRect,screen:CGRect,otherFrames:[CGRect],pet:CGSize,seed:UInt64) {
        let exit=GooseDeliveryExit.choose(screen:screen,physical:physical,otherFrames:otherFrames,position:position,pet:pet,jitter:0)
        guard exit.isExposed,hypot(exit.point.x-position.x,exit.point.y-position.y)<1250 else{return nil}
        self.seed=seed
        self.position=position;self.physical=physical;self.screen=screen;self.pet=pet;edge=exit;began=now
        returnAt=now+19+Double(seed%1801)/100
        hardDeadline=now+57
        if exit.vertical {
            let bottom=exit.point.y<physical.minY
            peek=CGPoint(x:exit.point.x,y:bottom ? physical.minY-pet.height*0.68:physical.maxY-pet.height*0.32)
            home=GooseScreenMotion.safeOrigin(CGPoint(x:exit.point.x,y:bottom ? screen.minY+42:screen.maxY-pet.height-42),visible:screen,pet:pet)
        } else {
            let left=exit.side<0
            peek=CGPoint(x:left ? physical.minX-pet.width*0.68:physical.maxX-pet.width*0.32,y:exit.point.y)
            home=GooseScreenMotion.safeOrigin(CGPoint(x:left ? screen.minX+55:screen.maxX-pet.width-55,y:exit.point.y),visible:screen,pet:pet)
        }
        let curve=GooseDeliveryCurve(from:position,to:exit.point,screen:screen,pet:pet,vertical:exit.vertical,seed:seed)
        motion=GooseDeliveryMotion(curve:curve,speed:215)
    }
    mutating private func roll(_ low:Double,_ high:Double)->Double {
        seed=seed &* 6364136223846793005 &+ 1442695040888963407
        return low+(high-low)*Double((seed>>32)&0xffff_ffff)/Double(UInt32.max)
    }
    mutating private func route(to point:CGPoint,speed:CGFloat,phase:Phase) {
        _=roll(0,1)
        motion=GooseDeliveryMotion(curve:GooseDeliveryCurve(from:position,to:point,screen:screen,pet:pet,vertical:edge.vertical,seed:seed),speed:speed)
        self.phase=phase
    }
    mutating func requestReturn(now:Double) {
        if phase != .returning {route(to:home,speed:245,phase:.returning)}
    }
    /// Normal route steps last only seconds. The outer deadline also protects
    /// against a stalled timer (e.g. laptop sleep) and guarantees visibility.
    mutating func advance(now:Double,dt:Double)->(point:CGPoint,heading:CGFloat?,distance:CGFloat,walking:Bool,backward:Bool,done:Bool) {
        if now>=hardDeadline {
            position=home
            return (home,nil,0,false,false,true)
        }
        if now>=returnAt {requestReturn(now:now)}
        if phase == .hidden {
            if now>=nextAt {route(to:peek,speed:138,phase:.peeking)}
            else {return (position,nil,0,false,false,false)}
        }else if phase == .peekHold {
            if now>=nextAt {route(to:edge.point,speed:142,phase:.retracting)}
            else{return (position,nil,0,false,false,false)}
        }
        guard var active=motion else{return (position,nil,0,false,false,false)}
        let old=position,sample=active.advance(dt:dt)
        position=sample.point;motion=active
        let backward=phase == .retracting
        if sample.done {
            motion=nil
            switch phase {
            case .outbound,.retracting:
                phase = .hidden;nextAt=now+roll(2.0,4.4)
            case .peeking:
                peeks+=1;phase = .peekHold;nextAt=now+roll(0.9,2.2)
            case .returning:
                return (position,sample.heading, hypot(position.x-old.x,position.y-old.y),false,false,true)
            default:break
            }
        }
        return (position,sample.heading,hypot(position.x-old.x,position.y-old.y),!sample.done,backward,false)
    }
    static func fixtureChecks()->Bool {
        let frame=CGRect(x:0,y:0,width:1440,height:900),pet=CGSize(width:194,height:156)
        let left=CGRect(x:-1440,y:0,width:1440,height:900),right=CGRect(x:1440,y:0,width:1440,height:900)
        for (neighbors,pos) in [([CGRect](),CGPoint(x:170,y:350)),([left,right],CGPoint(x:700,y:150))]{
            for seed in [0,91,534] {
                guard var hide=Self(now:0,position:pos,physical:frame,screen:frame,otherFrames:neighbors,pet:pet,seed:UInt64(seed)) else{return false}
                var phases=Set<String>(),last=pos,reached=false
                for i in 1...3600 {
                    let now=Double(i)/60,s=hide.advance(now:now,dt:1/60)
                    phases.insert(String(describing:hide.phase))
                    if hypot(s.point.x-last.x,s.point.y-last.y)>245/60+0.03 {return false}
                    last=s.point
                    if s.done {
                        guard now<57, hide.peeks>0,s.point==hide.home,GooseScreenMotion.safeOrigin(s.point,visible:frame,pet:pet)==s.point,
                              phases.contains("hidden"),phases.contains("peeking"),phases.contains("peekHold"),phases.contains("retracting"),phases.contains("returning") else{return false}
                        reached=true;break
                    }
                }
                guard reached else{return false}
            }
        }
        guard var cancelled=Self(now:0,position:CGPoint(x:180,y:350),physical:frame,screen:frame,otherFrames:[],pet:pet,seed:1) else{return false}
        _=cancelled.advance(now:0.02,dt:0.02)
        cancelled.requestReturn(now:0.03)
        guard cancelled.isReturning else{return false}
        let forced=cancelled.advance(now:80,dt:0.01)
        return forced.done && forced.point==cancelled.home
    }
}
