import Foundation
import CoreGraphics

// Screen coordinates use a bottom-left origin. The view and the bitmap renderer
// share the same top-left local coordinates. The hub does not move on expansion.
struct OrbitLayout {
    let frame, hub: CGRect
    let steps: [CGRect]
    let layers: Int

    var localHub: CGRect { local(hub) }
    func local(_ rect:CGRect) -> CGRect {
        CGRect(x:rect.minX-frame.minX,y:frame.maxY-rect.maxY,width:rect.width,height:rect.height)
    }
    func step(at point:CGPoint) -> Int? {
        let global=CGPoint(x:point.x+frame.minX,y:frame.maxY-point.y)
        return steps.firstIndex { rect in
            hypot(global.x-rect.midX,global.y-rect.midY)<=rect.width/2+min(1,rect.width*0.06)
        }
    }
    func containsHub(_ point:CGPoint) -> Bool {
        hypot(point.x-localHub.midX,point.y-localHub.midY)<=hub.width/2
    }
    static func hub(at center:CGPoint,diameter:CGFloat,in area:CGRect) -> CGRect {
        // Leave space along at least one axis for the outer ring. Beside a
        // Dock the corridor can be narrow, but it extends up the whole screen.
        let short=min(area.width,area.height), long=max(area.width,area.height)
        let d=min(diameter,floor(min(short-6,long*0.54)))
        let bounds=area.insetBy(dx:3,dy:3)
        let x=max(bounds.minX,min((center.x-d/2).rounded(),bounds.maxX-d))
        let y=max(bounds.minY,min((center.y-d/2).rounded(),bounds.maxY-d))
        return CGRect(x:x,y:y,width:d,height:d)
    }

    init(center:CGPoint,diameter:CGFloat,count:Int,in area:CGRect) {
        let main=Self.hub(at:center,diameter:diameter,in:area)
        hub=main
        guard count>0 else {
            frame=main.insetBy(dx:-3,dy:-3)
            steps=[]
            layers=0
            return
        }
        let origin=CGPoint(x:main.midX,y:main.midY)
        let plan=Self.arrange(count:count,center:origin,core:main.width/2,in:area)
        layers=plan.bands.count
        let d=plan.diameter
        var result=[CGRect]()
        result.reserveCapacity(count)
        var envelope=main
        var available=plan.bands.reduce(0){$0+$1.capacity}
        // Divide the remaining items proportionally, avoiding a sparse last tier.
        for band in plan.bands {
            let remaining=count-result.count
            let share=Int((CGFloat(remaining)*CGFloat(band.capacity)/CGFloat(available)).rounded())
            let n=min(band.capacity,remaining,max(1,share))
            available-=band.capacity
            guard n>0 else {continue}
            for i in 0..<n {
                let angle=band.start + (CGFloat(i)+(band.full ? 0:0.5))*band.span/CGFloat(n)
                let x=origin.x+band.radius*sin(angle)
                let y=origin.y+band.radius*cos(angle)
                let r=CGRect(x:x-d/2,y:y-d/2,width:d,height:d)
                result.append(r)
                envelope=envelope.union(r)
            }
        }
        steps=result
        frame=envelope.insetBy(dx:-3,dy:-3).integral.intersection(area)
    }

    private struct Band {
        let start,span,radius:CGFloat
        let capacity:Int
        var full:Bool {abs(span-2*CGFloat.pi)<1e-7}
    }
    private struct Plan {
        let diameter:CGFloat
        let bands:[Band]
        let score:CGFloat
    }

    // Intersect a circle of candidate centers with the inset screen rectangle.
    // Splitting at the exact boundary angles avoids off-screen or overlapping
    // markers at corners, and allows more than one arc on a narrow display.
    private static func bands(center:CGPoint,radius r:CGFloat,allowed box:CGRect,pitch:CGFloat)->[Band] {
        let turn=2*CGFloat.pi
        let angle=2*asin(min(1,pitch/(2*r)))
        func band(_ start:CGFloat,_ end:CGFloat)->Band? {
            let n=Int(floor((end-start)/angle))
            return n>0 ? Band(start:start,span:end-start,radius:r,capacity:n):nil
        }
        if center.x-r>=box.minX && center.x+r<=box.maxX &&
           center.y-r>=box.minY && center.y+r<=box.maxY {
            return [band(0,turn)!]
        }
        var cuts:[CGFloat]=[0,turn]
        for x in [box.minX,box.maxX] {
            let v=(x-center.x)/r
            if abs(v)<1 {
                let a=asin(v)
                cuts.append(a<0 ? turn+a:a)
                cuts.append(.pi-a)
            }
        }
        for y in [box.minY,box.maxY] {
            let v=(y-center.y)/r
            if abs(v)<1 {
                let a=acos(v)
                cuts.append(a)
                cuts.append(turn-a)
            }
        }
        cuts.sort()
        var arcs=[(CGFloat,CGFloat)]()
        for (a,b) in zip(cuts,cuts.dropFirst()) where b-a>1e-9 {
            let mid=(a+b)/2
            let test=CGPoint(x:center.x+r*sin(mid),y:center.y+r*cos(mid))
            if box.contains(test) {arcs.append((a,b))}
        }
        if arcs.count>1,arcs[0].0==0,arcs.last!.1==turn {
            let last=arcs.removeLast()
            arcs[0].0=last.0-turn
        }
        return arcs.compactMap {band($0.0,$0.1)}
    }

    private static func arrange(count:Int,center:CGPoint,core:CGFloat,in area:CGRect)->Plan {
        let far=hypot(max(center.x-area.minX,area.maxX-center.x),
                      max(center.y-area.minY,area.maxY-center.y))
        let maxSize=min(54,floor(core*0.88))
        var best:Plan?
        var d=maxSize
        while d>0 {
            let gap=min(9,d*0.19)
            let pitch=d+gap
            let pad=d/2+3
            let box=area.insetBy(dx:pad,dy:pad)
            var radius=core+min(11,0.38*d)+d/2
            var remaining=count
            var rings=[Band]()
            let penalty:CGFloat=1900/d
            while radius<=far && remaining>0 {
                let score=radius+d/2+penalty
                if let best,score>=best.score {break}
                let spans=bands(center:center,radius:radius,allowed:box,pitch:pitch)
                rings.append(contentsOf:spans)
                remaining-=spans.reduce(0){$0+$1.capacity}
                if remaining<=0 {best=Plan(diameter:d,bands:rings,score:score)}
                radius+=pitch
            }
            if let best,penalty+core>=best.score {break}
            d=d>8 ? d-1:d*0.80
        }
        // The main disc occupies at most 54% of the long side, so a finite
        // list always fits as diameter decreases, including on small screens.
        return best!
    }
}
