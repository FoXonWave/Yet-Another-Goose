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
