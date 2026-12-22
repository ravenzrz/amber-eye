import AppKit
import MetalKit
import simd

let base = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("build/root/AmberEye.app/Contents/Resources")
let renderer = try EyeRenderer(resources:base)
let w=1470,h=956
let frame=NSRect(x:0,y:0,width:w,height:h)
let corner = CGPoint(x:1469, y:955)
let opposite = CGPoint(x:0, y:0)
for fps in [20, 30, 60, 120] {
    let dt = 1 / Double(fps)
    var gaze = Gaze()
    func step(_ point: NSPoint?, _ n: Int) {
        _ = gaze.sample(point, in: frame, now: Double(n)*dt, dt: Float(dt))
    }
    step(opposite, -1)
    precondition(gaze.angle == .zero)
    for n in 0..<fps { step(corner, n) }
    precondition(!gaze.resting && simd_length(gaze.angle-Gaze.target(corner, in:frame))<0.00001)
    var d = simd_length(gaze.angle)
    for n in fps..<(fps*2) {
        step(corner, n)
        precondition(gaze.resting && simd_length(gaze.angle) <= d)
        d = simd_length(gaze.angle)
        if n == fps { precondition(d > 0.19) }
        if n == fps+fps/2 { precondition(d > 0 && d < 0.005) }
    }
    precondition(gaze.angle == .zero && gaze.weight == 1)
    for n in (2*fps)..<(3*fps) { step(corner, n) }
    precondition(gaze.angle == .zero)
    step(opposite, 3*fps)
    precondition(!gaze.resting && gaze.angle.x<0 && gaze.angle.y>0)
    for n in (3*fps+1)..<(4*fps+fps/5) { step(opposite,n) }
    precondition(gaze.resting)
    let prior = gaze.angle
    step(corner, 4*fps+fps/5)
    precondition(!gaze.resting && gaze.angle.x > prior.x && gaze.angle.y < prior.y)
    for n in (5*fps)..<(6*fps) { step(nil,n) }
    precondition(gaze.weight == 0)
    for n in (6*fps)..<(7*fps) { step(corner,n) }
    precondition(gaze.angle == .zero && gaze.weight == 1)
    gaze.resync()
    step(opposite, 10*fps)
    precondition(gaze.angle == .zero)
    print("Idle delay, smooth return, restart, interruption and wake passed at",fps,"fps")
}
let image=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:2*w,height:2*h,mipmapped:false)
image.usage = .renderTarget
image.storageMode = .shared
let target=renderer.device.makeTexture(descriptor:image)!
var spring=Gaze()
var cache=[Double]()
var pixels=[UInt8](repeating:0,count:w*h*16)
var midpoints=[(x:Int,y:Int)]()
for loc in [CGPoint(x:0,y:955),CGPoint(x:735,y:955),CGPoint(x:1469,y:955),
                  CGPoint(x:0,y:478),CGPoint(x:735,y:510.5),CGPoint(x:1469,y:478),
                  CGPoint(x:0,y:0),CGPoint(x:735,y:0),CGPoint(x:1469,y:0)] {
    autoreleasepool {
        let point=Gaze.target(loc,in:frame)
        var maxError=simd_length(spring.angle-point)
        for _ in 0..<48 {
            _ = spring.update(target:point,following:true,dt:1.0/60)
            let error=simd_length(spring.angle-point)
            precondition(error < maxError + 0.000001)
            maxError=error
        }
        precondition(simd_length(spring.angle-point)<0.00001)
        let cmd=renderer.encode(target,time:1,weight:spring.weight,gaze:spring.angle)!
        cmd.commit()
        cmd.waitUntilCompleted()
        precondition(cmd.status == .completed)
        cache.append(1000*(cmd.gpuEndTime-cmd.gpuStartTime))
        target.getBytes(&pixels,bytesPerRow:w*8,from:MTLRegionMake2D(0,0,w*2,h*2),mipmapLevel:0)
        // The narrow black slit is the only continuous dark run inside the amber aperture at y=887.
        var best=(start:0,length:0)
        var span=0
        for x in 930..<2010 {
            let red=pixels[4*(887*w*2+x)+2]
            if red<43 {span+=1;if span>best.length{best=(x-span+1,span)}} else {span=0}
        }
        let cx=best.start+best.length/2
        var ySum=0, count=0
        for y in 415..<1330 {
            for x in (cx-90)...(cx+90) where pixels[4*(y*w*2+x)+2]<43 {
                ySum+=y;count+=1
            }
        }
        precondition(count>1000)
        midpoints.append((cx,ySum/count))
    }
}
for row in 0..<3 {
    precondition(midpoints[row*3].x<midpoints[row*3+1].x-170 && midpoints[row*3+1].x<midpoints[row*3+2].x-170)
    precondition(midpoints[row].y<midpoints[row+3].y-38 && midpoints[row+3].y<midpoints[row+6].y-38)
}
for _ in 0..<45 {
    _ = spring.update(target:.zero,following:false,dt:1/60)
}
precondition(spring.weight == 0)
let baseline=renderer.encode(target,time:1,weight:spring.weight,gaze:spring.angle)!
baseline.commit()
baseline.waitUntilCompleted()
target.getBytes(&pixels,bytesPerRow:w*8,from:MTLRegionMake2D(0,0,w*2,h*2),mipmapLevel:0)
print("Slit centers from synthetic screen positions",midpoints)
print("Median GPU draw at 2940 by 1912", cache.sorted()[4], "ms")
