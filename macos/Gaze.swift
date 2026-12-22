import AppKit
import MetalKit
import ImageIO
import simd

// The panel uses AppKit screen coordinates (Y up). The sphere uses Y down.
// Limit the joint's range before filtering so even a cross-display jump
// follows the short path within the socket.
struct Gaze {
    static func target(_ location: NSPoint, in frame: NSRect) -> SIMD2<Float> {
        guard frame.width > 0, frame.height > 0 else { return .zero }
        let scale = max(frame.width/1648,frame.height/941)
        let eyeX = frame.midX + 4*scale
        let eyeY = frame.midY + 32.5*scale
        let dx = location.x-eyeX, dy = eyeY-location.y
        let x = max(-1,min(1,dx / (dx > 0 ? frame.maxX-eyeX : eyeX-frame.minX)))
        let y = max(-1,min(1,dy / (dy > 0 ? eyeY-frame.minY : frame.maxY-eyeY)))
        let h = 0.244*tanh(1.28*Double(x))/tanh(1.28)
        let v = 0.157*tanh(1.35*Double(y))/tanh(1.35)
        return SIMD2(Float(h)/sqrt(1+0.48*Float(y*y)),Float(v)/sqrt(1+0.36*Float(x*x)))
    }
    private(set) var angle = SIMD2<Float>.zero
    private var velocity = SIMD2<Float>.zero
    private(set) var weight: Float = 1
    private var fastFor: Float = 0.36
    private var fresh = true
    private var lastPoint: NSPoint?
    private var lastMotion: CFTimeInterval?
    static let idleDelay: CFTimeInterval = 1
    private(set) var resting = true
    mutating func resync() {
        fresh = true
        fastFor = 0.36
        lastPoint = nil
        lastMotion = nil
    }
    // A stationary cursor on first draw or wake should leave the gaze at rest.
    // Use real time for inactivity, independent of the display's frame rate.
    mutating func sample(_ point: NSPoint?, in frame: NSRect, now: CFTimeInterval, dt: Float) -> Int {
        guard let point else {
            lastMotion = nil
            lastPoint = nil
            resting = false
            return update(target: .zero, following: false, dt: dt)
        }
        if let old = lastPoint {
            let dx = old.x-point.x, dy = old.y-point.y
            if dx*dx+dy*dy >= 0.25 {
                lastMotion = now
                lastPoint = point
            }
        } else { lastPoint = point }
        resting = lastMotion.map { now-$0 >= Self.idleDelay } ?? true
        let aim = resting ? SIMD2<Float>.zero : Self.target(point, in: frame)
        return update(target: aim, following: true, dt: dt, returning: resting)
    }
    mutating func update(target: SIMD2<Float>, following: Bool, dt: Float, returning: Bool = false) -> Int {
        let goal: Float = following ? 1 : 0
        if fresh {
            angle = target
            velocity = .zero
            weight = goal
            fresh = false
        }
        let deviation = angle-target
        if simd_length_squared(deviation) > 0.000000053 || abs(weight-goal)>0.001 { fastFor = 0.35 }
        // Analytical critically damped spring, stable at either refresh rate.
        let omega: Float = returning ? 12 : 36
        let decay = exp(-omega*dt)
        let q = velocity + omega*deviation
        angle = target + (deviation+q*dt)*decay
        velocity = (velocity-q*(omega*dt))*decay
        if returning && simd_length_squared(angle) < 2.5e-9 {
            angle = .zero
            velocity = .zero
        }
        weight += (goal-weight)*(1-exp(-17*dt))
        if abs(weight-goal)<0.0002 { weight = goal }
        fastFor -= dt
        return fastFor > 0 ? 60 : 20
    }
}

enum GazeIssue: Error { case texture(String), gpu, resource, renderer }
struct Uniforms {
    var time, width, height, tracking, x, y: Float
    var a: Float = 0
    var b: Float = 0
}

final class EyeRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let globe, finish: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let images: [MTLTexture]
    private let index: MTLBuffer
    private let indices: Int
    private var color: MTLTexture?
    private var z: MTLTexture?
    private var dimensions = CGSize.zero
    private var last: CFTimeInterval?
    private var time: Double = 0
    private var spring = Gaze()
    var atRest: Bool { spring.resting && spring.angle == .zero }
    var following = true
    private let slots = DispatchSemaphore(value: 2)
    private(set) var frameCount = 0
    private(set) var readPointer = false
    private(set) var lastCompleted: MTLCommandBuffer?
    private static func texture(_ device: MTLDevice,_ queue: MTLCommandQueue,_ url: URL) throws -> MTLTexture {
        guard let source=CGImageSourceCreateWithURL(url as CFURL, nil), let image=CGImageSourceCreateImageAtIndex(source,0,nil) else {
            throw GazeIssue.texture(url.lastPathComponent)
        }
        let w=image.width, h=image.height
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm, width:w, height:h, mipmapped:true)
        d.storageMode = .shared
        d.usage = .shaderRead
        guard let result=device.makeTexture(descriptor:d),
              let space=CGColorSpace(name:CGColorSpace.sRGB),
              let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data=ctx.data else {throw GazeIssue.texture(url.lastPathComponent)}
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        result.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:data,bytesPerRow:w*4)
        guard let cmd=queue.makeCommandBuffer(),let b=cmd.makeBlitCommandEncoder() else {throw GazeIssue.gpu}
        b.generateMipmaps(for:result)
        b.endEncoding()
        cmd.commit()
        return result
    }

    init(resources: URL) throws {
        guard let dev=MTLCreateSystemDefaultDevice(), let commands=dev.makeCommandQueue() else { throw GazeIssue.gpu }
        device=dev
        queue=commands
        let source=try String(contentsOf:resources.appendingPathComponent("eye.metal"),encoding:.utf8)
        let lib=try dev.makeLibrary(source:source,options:nil)
        func pipe(_ vs: String,_ fs: String,_ depthTest: Bool) throws -> MTLRenderPipelineState {
            let pd=MTLRenderPipelineDescriptor()
            pd.vertexFunction=lib.makeFunction(name:vs)
            pd.fragmentFunction=lib.makeFunction(name:fs)
            pd.colorAttachments[0].pixelFormat=depthTest ? .rgba16Float : .bgra8Unorm
            pd.depthAttachmentPixelFormat=depthTest ? .depth32Float : .invalid
            return try dev.makeRenderPipelineState(descriptor:pd)
        }
        globe=try pipe("surface","tissue",true)
        finish=try pipe("screen","finish",false)
        let zd=MTLDepthStencilDescriptor()
        zd.depthCompareFunction = .less
        zd.isDepthWriteEnabled = true
        guard let depthState=dev.makeDepthStencilState(descriptor:zd) else {throw GazeIssue.renderer}
        depth=depthState
        images=try ["eye.png","shut.png","moor.png","clear.png"].map{try Self.texture(dev,commands,resources.appendingPathComponent($0))}
        var ii=[UInt32]()
        let nx=280, ny=112
        ii.reserveCapacity(nx*ny*6)
        for y in 0..<ny {
            for x in 0..<nx {
                let k=y*(nx+1)+x
                for j in [0,1,nx+1,1,nx+2,nx+1] { ii.append(UInt32(k+j)) }
            }
        }
        indices=ii.count
        guard let ib=dev.makeBuffer(bytes:ii,length:ii.count*4,options:.storageModeShared) else { throw GazeIssue.gpu }
        index=ib
        super.init()
    }

    func resync() { last=nil;spring.resync() }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {resync()}

    func encode(_ destination: MTLTexture, time: Float, weight: Float, gaze: SIMD2<Float>) -> MTLCommandBuffer? {
        let w=destination.width, h=destination.height
        if dimensions != CGSize(width:w,height:h) || color == nil || z == nil {
            let cd=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:w,height:h,mipmapped:true)
            cd.storageMode = .private
            cd.usage = [.renderTarget,.shaderRead]
            color=device.makeTexture(descriptor:cd)
            let zd=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float,width:w,height:h,mipmapped:false)
            zd.storageMode = .memoryless
            zd.usage = .renderTarget
            z=device.makeTexture(descriptor:zd)
            dimensions=CGSize(width:w,height:h)
        }
        guard let color=color, let z=z,let cmd=queue.makeCommandBuffer() else {return nil}
        var s=Uniforms(time:time,width:Float(w),height:Float(h),tracking:weight,x:gaze.x,y:gaze.y)
        let d=MTLRenderPassDescriptor()
        d.colorAttachments[0].texture=color
        d.colorAttachments[0].loadAction = .clear
        d.colorAttachments[0].storeAction = .store
        d.depthAttachment.texture=z
        d.depthAttachment.clearDepth=1
        d.depthAttachment.loadAction = .clear
        d.depthAttachment.storeAction = .dontCare
        guard let e=cmd.makeRenderCommandEncoder(descriptor:d) else {return nil}
        e.setRenderPipelineState(globe)
        e.setDepthStencilState(depth)
        e.setVertexTexture(images[1],index:1)
        for (i,t) in images.enumerated() {e.setFragmentTexture(t, index:i)}
        e.setVertexBytes(&s,length:MemoryLayout<Uniforms>.stride,index:0)
        e.setFragmentBytes(&s,length:MemoryLayout<Uniforms>.stride,index:0)
        e.drawIndexedPrimitives(type:.triangle,indexCount:indices,indexType:.uint32,indexBuffer:index,indexBufferOffset:0,instanceCount:3)
        e.endEncoding()
        guard let b=cmd.makeBlitCommandEncoder() else {return nil}
        b.generateMipmaps(for:color)
        b.endEncoding()
        let out=MTLRenderPassDescriptor()
        out.colorAttachments[0].texture=destination
        out.colorAttachments[0].loadAction = .dontCare
        out.colorAttachments[0].storeAction = .store
        guard let post=cmd.makeRenderCommandEncoder(descriptor:out) else {return nil}
        post.setRenderPipelineState(finish)
        post.setFragmentTexture(color,index:3)
        post.setFragmentBytes(&s,length:MemoryLayout<Uniforms>.stride,index:0)
        post.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        post.endEncoding()
        return cmd
    }
    func draw(in view: MTKView) {
        guard let window=view.window, !view.isPaused, view.drawableSize.width>0, view.drawableSize.height>0 else {return}
        guard slots.wait(timeout:.now()) == .success else {return}
        guard let target=view.currentDrawable else {slots.signal();return}
        let now=CACurrentMediaTime()
        let dt=min(0.085,max(0.00001,now-(last ?? now)))
        last=now
        time=(time+dt).truncatingRemainder(dividingBy:24)
        let location: NSPoint? = following ? NSEvent.mouseLocation : nil
        if location != nil { readPointer = true }
        let fps=spring.sample(location, in: window.frame, now: now, dt: Float(dt))
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond=fps }
        guard let cmd=encode(target.texture,time:Float(time),weight:spring.weight,gaze:spring.angle) else {slots.signal();return}
        cmd.present(target)
        let semaphore=slots
        cmd.addCompletedHandler { buffer in
            semaphore.signal()
            if let error=buffer.error {NSLog("Metal error %@",error.localizedDescription)}
        }
        cmd.commit()
        frameCount += 1
        lastCompleted = cmd
    }
}
