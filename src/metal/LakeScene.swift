import MetalKit
import simd

// The main view, reflected view, lake walker and water hits share one camera.
// Right handed, +Y up. Metal NDC depth goes from 0 to 1.
struct LakeCamera {
    let eye: PetPoint
    let projection: PetMatrix

    init(aspect:Float, time:Float, focus:Float=0) {
        let depth:Float=6.68 + 0.18*sin(time*0.047) + max(0,1.28-aspect)*6.8 + max(0,aspect-1.9)*2.8 + max(0,0.82-aspect)*12
        eye=PetPoint(0.67*sin(time*0.056),1.72+0.028*sin(time*0.073),depth)
        let front=simd_normalize(PetPoint(0.03,1.25-focus,-3.68)-eye)
        let right=simd_normalize(simd_cross(front,PetPoint(0,1,0)))
        let up=simd_cross(right,front)
        let view=PetMatrix(rows:[
            SIMD4(right,-simd_dot(eye,right)),SIMD4(up,-simd_dot(eye,up)),
            SIMD4(-front,simd_dot(eye,front)),SIMD4(0,0,0,1)
        ])
        let f=1/min(tan(Float(0.38)),0.735/aspect)
        let z:Float=185/(0.04-185)
        let lens=PetMatrix(columns:(SIMD4(f/aspect,0,0,0),SIMD4(0,f,0,0),
                                    SIMD4(0,0,z,-1),SIMD4(0,0,0.04*z,0)))
        projection=lens*view
    }

    // LakeWindow reports normalized points from the bottom left.
    func waterPoint(_ point:CGPoint) -> PetPoint? {
        let clip=SIMD4<Float>(Float(point.x*2-1),Float(point.y*2-1),0.5,1)
        let world=projection.inverse * clip
        let ray=PetPoint(world.x,world.y,world.z)/world.w-eye
        guard ray.y < -0.0001 else { return nil }
        let p=eye-ray*(eye.y/ray.y)
        guard abs(p.x)<18, p.z > -24, p.z<12 else { return nil }
        return p
    }
}

@MainActor
final class LakeScene {
    private let surface: LakeWater
    private let rocks: LakeRocks
    private let spray: LakeSpray
    private let walker=LakeWalk()
    private let mirror=PetMatrix(diagonal:SIMD4(1,-1,1,1))
    private var reflected:MTLTexture?
    private var mirrorDepth:MTLTexture?
    private var priorFeet=[PetPoint]()
    private(set) var time:Float=0
    private(set) var camera=LakeCamera(aspect:1.6,time:0)
    private(set) var wader:WadePose?
    private var delta:Float=0
    private var visitor:SIMD4<Float>?
    var inWater:Bool { wader != nil || visitor != nil }
    var showActor=false
    #if METAL_CHECK
    private(set) var footfalls=0
    #endif

    init(device:MTLDevice) throws {
        surface=try LakeWater(device:device)
        rocks=try LakeRocks(device:device)
        spray=try LakeSpray(device:device)
    }

    func releaseBuffers() {
        reflected=nil
        mirrorDepth=nil
        priorFeet.removeAll(keepingCapacity:true)
    }

    func reset() {
        walker.reset()
        spray.reset()
        priorFeet.removeAll(keepingCapacity:true)
        wader=nil
    }

    func update(dt:Double,screen:CGSize,wading:Bool,paused:Bool,hidden:Bool,focus:Float=0,lens:LakeCamera?=nil) {
        let aspect=Float(screen.width/max(screen.height,1))
        delta=Float(dt)
        time+=delta
        camera=lens ?? LakeCamera(aspect:aspect,time:time,focus:focus)
        visitor=nil
        showActor = !hidden
        wader=wading ? walker.advance(dt:paused || hidden ? 0 : dt,aspect:aspect) : nil
        if paused || hidden { priorFeet.removeAll(keepingCapacity:true) }
    }

    @discardableResult func click(_ point:CGPoint) -> Bool {
        guard let p=camera.waterPoint(point),!rocks.contains(x:p.x,z:p.z),
              !rocks.intersects(from:camera.eye,to:p) else { return false }
        surface.addRipple(x:p.x,z:p.z,strength:0.064)
        return true
    }

    func setVisitor(position:PetPoint,size:Float,grounded:Bool) {
        if grounded { visitor=SIMD4(position.x,position.z,size*0.37,0.58) }
        else { visitor=nil;priorFeet.removeAll(keepingCapacity:true) }
    }

    func screenPoint(_ p:PetPoint,screen:CGSize)->CGPoint {
        let q=camera.projection*SIMD4(p,1)
        return CGPoint(x:CGFloat(1+q.x/q.w)*screen.width/2,y:CGFloat(1-q.y/q.w)*screen.height/2)
    }
    func strike(at point:CGPoint,screen:CGSize,strong:Bool) {
        let tap=CGPoint(x:point.x/screen.width,y:1-point.y/screen.height)
        guard let p=camera.waterPoint(tap) else { return }
        surface.addRipple(x:p.x,z:p.z,strength:strong ? 0.10:0.075)
        for i in 0..<(strong ? 8:3) {
            spray.emit(x:p.x+0.17*cos(Float(i)*2.4),z:p.z+0.17*sin(Float(i)*2.4),strength:1)
        }
    }
    func blast(_ p:PetPoint) {
        surface.addRipple(x:p.x,z:p.z,strength:0.105)
        for i in 0..<12 {
            spray.emit(x:p.x+0.63*cos(Float(i)*0.524),z:p.z+0.63*sin(Float(i)*0.524),strength:1)
        }
    }

    func contact(_ feet:[PetPoint],model:PetMatrix) {
        guard delta>0,showActor,inWater else { return }
        let fresh=priorFeet.count != feet.count
        if fresh { priorFeet=Array(repeating:.zero,count:feet.count) }
        for (i,local) in feet.enumerated() {
            let world=model * SIMD4<Float>(local,1)
            let p=PetPoint(world.x,world.y,world.z)
            let last=priorFeet[i]
            priorFeet[i]=p
            guard !fresh,last.y>0,p.y<=0 else { continue }
            let travel=last.y-p.y
            let hit=last+(p-last)*(last.y/travel)
            guard !rocks.contains(x:hit.x,z:hit.z) else { continue }
            let intensity=min(1,0.34+0.15*travel/delta)
            surface.addRipple(x:hit.x,z:hit.z,strength:0.031*intensity)
            spray.emit(x:hit.x,z:hit.z,strength:intensity)
            #if METAL_CHECK
            footfalls+=1
            #endif
        }
    }

    // Only the local rocks and a wading pet need a reflection. A half-size
    // target is enough for the rippled image. There is no second scene graph.
    func reflect(_ command:MTLCommandBuffer, size:CGSize, drawPet:(MTLRenderCommandEncoder,PetMatrix)->Void) {
        let k=min(0.55,1024/max(size.width,size.height))
        let w=max(1,Int(size.width*k)),h=max(1,Int(size.height*k))
        if reflected?.width != w || reflected?.height != h || mirrorDepth==nil {
            let texture=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false)
            texture.storageMode = .private
            texture.usage=[.renderTarget,.shaderRead]
            reflected=command.device.makeTexture(descriptor:texture)
            texture.storageMode=command.device.supportsFamily(.apple1) ? .memoryless : .private
            texture.usage = .renderTarget
            texture.pixelFormat = .depth32Float
            mirrorDepth=command.device.makeTexture(descriptor:texture)
        }
        guard let reflected,let mirrorDepth else { return }
        let pass=MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=reflected
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture=mirrorDepth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth=1
        guard let encoder=command.makeRenderCommandEncoder(descriptor:pass) else { return }
        let view=camera.projection*mirror
        rocks.draw(encoder:encoder,projection:view,mirrored:true,time:time)
        if showActor && inWater { drawPet(encoder,view) }
        encoder.endEncoding()
    }

    func draw(in encoder:MTLRenderCommandEncoder) {
        var shadow=visitor ?? SIMD4<Float>.zero
        if showActor,let body=wader {
            shadow=SIMD4(body.position.x,body.position.z,body.size*0.37,0.58)
        }
        surface.draw(encoder:encoder,projection:camera.projection,eye:camera.eye,
                     time:time,reflection:reflected,shadow:shadow)
        rocks.draw(encoder:encoder,projection:camera.projection,mirrored:false,time:time)
    }

    func droplets(in encoder:MTLRenderCommandEncoder) {
        spray.draw(encoder:encoder,projection:camera.projection,dt:delta)
        delta=0
    }
}
