import CoreGraphics
import Foundation

@main struct OrbitLayoutTests {
    static func main() {
        var cases=0, markers=0
        for screen in [CGRect(x:8,y:33,width:1424,height:816),
                       CGRect(x:-1912,y:-682,width:1904,height:1056),
                       CGRect(x:1300,y:240,width:400,height:630),
                       CGRect(x:-192,y:77,width:238,height:170)] {
            for dx in [-1.0,0.1,0.35,0.5,0.93,1.5] {
                for dy in [-1.0,0.08,0.5,0.83,1.5] {
                    for size:CGFloat in [96,124,200] {
                        let anchor=CGPoint(x:screen.minX+screen.width*dx,y:screen.minY+screen.height*dy)
                        let rest=OrbitLayout(center:anchor,diameter:size,count:0,in:screen)
                        precondition(rest.steps.isEmpty && screen.contains(rest.frame))
                        for count in [1,2,3,4,6,9,12,16,20,21,41,120,401] {
                            let layout=OrbitLayout(center:anchor,diameter:size,count:count,in:screen)
                            let hub=layout.hub
                            precondition(layout.steps.count==count && rest.hub==hub && screen.contains(layout.frame))
                            precondition(layout.containsHub(CGPoint(x:layout.localHub.midX,y:layout.localHub.midY)))
                            let bounds=CGRect(origin:.zero,size:layout.frame.size)
                            precondition(bounds.contains(layout.localHub))
                            for (i,r) in layout.steps.enumerated() {
                                let local=layout.local(r)
                                precondition(r.width>0 && r.width==r.height && screen.contains(r) && bounds.contains(local))
                                precondition(hypot(hub.midX-r.midX,hub.midY-r.midY)>(hub.width+r.width)/2)
                                if i<10 || i==count-1 {
                                    precondition(layout.step(at:CGPoint(x:local.midX,y:local.midY))==i)
                                }
                                for other in layout.steps.prefix(i) {
                                    precondition(hypot(other.midX-r.midX,other.midY-r.midY)>r.width)
                                }
                            }
                            cases+=1
                            markers+=count
                        }
                    }
                }
            }
        }
        print("PASS · \(cases) layouts, \(markers) secondary circles, no overlap, no clipping, stable hub and exact hit indices")
    }
}
