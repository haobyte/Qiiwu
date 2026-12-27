import MetalKit
import ImageIO
import simd

@MainActor
final class MetalRenderer {
    private enum RenderError: Error {
        case deviceUnavailable, invalidMesh, allocationFailed, invalidAtlas
    }

    // This layout matches Vertex in the shader. Keep full precision for
    // positions and UVs, including UV seams in a 4K texture.
    struct Vertex {
        var position: SIMD3<Float>
        var uv: SIMD2<Float>
        var normal: SIMD4<Int16>
        var joints: SIMD4<UInt16>
        var weights: SIMD4<UInt16>
    }

    private struct Uniforms {
        var model: simd_float4x4
        var projection: simd_float4x4
        var active: SIMD4<UInt32>
    }

    // Quantize only deltas, not the base mesh. One scale per morph keeps
    // eyelid-sized displacements precise regardless of character size.
    struct Delta {
        let offset,normal: SIMD4<Int16>
    }
    struct Region {
        let first,last,base: Int
        let scale,weight: Float
    }

    struct Part {
        let offset, count: Int
        let atlas: MTLTexture
        let tint: SIMD4<Float>
        let twoSided: Bool
    }
    struct Assets {
        let vertices: MTLBuffer
        let indices: MTLBuffer
        let count: Int
        let joints: Int
        let parts: [Part]
        let deltas: MTLBuffer?
        let regions: [Region]
    }

    private static let maxJoints = 256
    private var activeRegions = [SIMD4<Float>](repeating:.zero,count:64)
    private weak var view: MTKView?
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let singleSample: MTLRenderPipelineState
    private let desktopSamples: Int
    private let depth: MTLDepthStencilState
    private let palettes: [MTLBuffer]
    private let available = DispatchSemaphore(value: 2)
    private var next = 0
    private var assets: Assets?
    private var broken: BattleDebris?
    private let effects: BattleFX
    var drawBackdrop: ((MTLRenderCommandEncoder) -> Void)?
    #if METAL_CHECK
    let timing=LakeTiming()
    #endif
    #if METAL_CHECK || APP_CHECK
    var capture = false
    var frameImage: CGImage?
    #endif

    init(view: MTKView) throws {
        guard let device = view.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { throw RenderError.deviceUnavailable }
        self.view = view
        self.device = device
        self.queue = queue
        view.device = device
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.framebufferOnly = true
        #if METAL_CHECK || APP_CHECK
        view.framebufferOnly = CommandLine.arguments.contains("--measure")
        #endif
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.depthStencilPixelFormat = .depth32Float
        if device.supportsFamily(.apple1) { view.depthStencilStorageMode = .memoryless }
        view.sampleCount = device.supportsTextureSampleCount(4) ? 4 : 1

        effects = try BattleFX(device:device, desktopSamples:view.sampleCount)
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "skinVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "shadePet")
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        descriptor.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        let color=descriptor.colorAttachments[0]!
        color.isBlendingEnabled=true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        desktopSamples = view.sampleCount
        descriptor.rasterSampleCount = 1
        singleSample = try device.makeRenderPipelineState(descriptor: descriptor)
        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .lessEqual
        depthDescriptor.isDepthWriteEnabled = true
        guard let state = device.makeDepthStencilState(descriptor: depthDescriptor) else {
            throw RenderError.allocationFailed
        }
        depth = state
        palettes = try (0..<2).map { _ in
            guard let buffer = device.makeBuffer(length: Self.maxJoints * MemoryLayout<simd_float4x4>.stride,
                                                 options: [.storageModeShared, .cpuCacheModeWriteCombined])
            else { throw RenderError.allocationFailed }
            return buffer
        }
    }

    var textureWidth:Int { assets?.parts.first?.atlas.width ?? 0 }

    func clearModel() {
        assets=nil; broken=nil
        effects.shield=nil
    }

    func loadShield(_ bytes:Data?) throws {
        guard let bytes else { effects.shield=nil; return }
        effects.shield=nil
        effects.shield=try BattleShield(device:device,bytes:bytes)
    }

    func load(_ mesh: MetalMesh, fullTexture:Bool=false) throws {
        assets=try upload(mesh,fullTexture:fullTexture)
        broken=nil
    }

    private func upload(_ mesh: MetalMesh,fullTexture:Bool) throws -> Assets {
        let count = mesh.positions.count
        guard count > 0, mesh.uv.count == count, mesh.normals.count == count,
              mesh.joints.count == count, mesh.weights.count == count,
              !mesh.indices.isEmpty, mesh.indices.count.isMultiple(of: 3),
              mesh.indices.allSatisfy({ Int($0) < count }) else { throw RenderError.invalidMesh }
        let storage: MTLResourceOptions = [.storageModeShared, .cpuCacheModeWriteCombined]
        guard let vertices = device.makeBuffer(length: count * MemoryLayout<Vertex>.stride, options: storage),
              let indices = mesh.indices.withUnsafeBytes({ bytes in
                  device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count, options: storage)
              }) else { throw RenderError.allocationFailed }
        let dst = vertices.contents().bindMemory(to: Vertex.self, capacity: count)
        var lastJoint: UInt16 = 0
        for i in 0..<count {
            let n = mesh.normals[i], w = mesh.weights[i], joints = mesh.joints[i]
            guard n.x.isFinite, n.y.isFinite, n.z.isFinite, w.x.isFinite, w.y.isFinite,
                  w.z.isFinite, w.w.isFinite else { throw RenderError.invalidMesh }
            lastJoint = max(lastJoint, joints.max())
            let normal = simd_clamp(SIMD4<Float>(n, 0), .init(repeating: -1), .one)
            let weights = simd_clamp(w, .zero, .one)
            dst[i] = Vertex(position: mesh.positions[i], uv: mesh.uv[i],
                            normal: SIMD4<Int16>((normal * 32767).rounded(.toNearestOrEven)), joints: joints,
                            weights: SIMD4<UInt16>((weights * 65535).rounded(.toNearestOrEven)))
        }
        guard lastJoint < Self.maxJoints else { throw RenderError.invalidMesh }
        // Finish the replacement before dropping the last renderable model.
        // The decoder and its temporary source pixels die at the pool boundary.
        var images=[Data:MTLTexture]()
        func texture(_ data:Data?) throws -> MTLTexture {
            guard let data else { return effects.white }
            if let cached=images[data] { return cached }
            let tex=try autoreleasepool { try atlasTexture(data, fullTexture:fullTexture) }
            guard tex.textureType == .type2D else { throw RenderError.invalidAtlas }
            images[data]=tex
            return tex
        }
        let entries = mesh.parts.isEmpty
            ? [MetalPart(firstIndex:0,indexCount:mesh.indices.count,image:mesh.image,color:.one,doubleSided:true)]
            : mesh.parts
        let parts=try entries.map { part in
            guard part.firstIndex>=0,part.firstIndex<=mesh.indices.count,part.indexCount>0,
                  part.indexCount<=mesh.indices.count-part.firstIndex else { throw RenderError.invalidMesh }
            return try Part(offset:part.firstIndex*4,count:part.indexCount,atlas:texture(part.image),
                            tint:part.color,twoSided:part.doubleSided)
        }
        let (deltas,regions)=try uploadMorphs(mesh.morphs,count:count)
        return Assets(vertices:vertices,indices:indices,count:mesh.indices.count,
                      joints:Int(lastJoint)+1,parts:parts,deltas:deltas,regions:regions)
    }

    private func uploadMorphs(_ targets:[MetalMorph],count:Int) throws -> (MTLBuffer?,[Region]) {
        guard targets.count<=64 else { throw RenderError.invalidMesh }
        let total=targets.reduce(0){ $0 + $1.offsets.count }
        guard total>0 else { return (nil,[]) }
        guard total<=1_600_000,let buffer=device.makeBuffer(length:total*MemoryLayout<Delta>.stride,
                                                             options:[.storageModeShared,.cpuCacheModeWriteCombined])
        else { throw RenderError.allocationFailed }
        let dst=buffer.contents().bindMemory(to:Delta.self,capacity:total)
        var regions=[Region](),cursor=0
        for morph in targets {
            let n=morph.offsets.count
            guard morph.startVertex>=0,morph.startVertex<=count,n<=count-morph.startVertex,
                  morph.normals.isEmpty || morph.normals.count==n else { throw RenderError.invalidMesh }
            var peak:Float=1e-10
            for v in morph.offsets { peak=max(peak,simd_abs(v).max()) }
            for v in morph.normals { peak=max(peak,simd_abs(v).max()) }
            guard peak.isFinite else { throw RenderError.invalidMesh }
            let scale=peak/32767
            func pack(_ v:SIMD3<Float>) -> SIMD4<Int16> {
                let clipped=simd_clamp(v/scale,.init(repeating:-32767),.init(repeating:32767))
                return SIMD4<Int16>(SIMD4(clipped,0).rounded(.toNearestOrEven))
            }
            regions.append(Region(first:morph.startVertex,last:morph.startVertex+n,base:cursor,
                                  scale:scale,weight:morph.weight))
            for i in 0..<n {
                let normal:SIMD4<Int16> = morph.normals.isEmpty ? .zero:pack(morph.normals[i])
                dst[cursor]=Delta(offset:pack(morph.offsets[i]),normal:normal)
                cursor+=1
            }
        }
        return (buffer,regions)
    }

    private func atlasTexture(_ data:Data, fullTexture:Bool) throws -> MTLTexture {
        let options: [MTKTextureLoader.Option:Any] = [
            .origin: MTKTextureLoader.Origin.topLeft, .SRGB: true, .generateMipmaps: true,
            .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode: MTLStorageMode.private.rawValue
        ]
        let loader=MTKTextureLoader(device:device)
        if fullTexture { return try loader.newTexture(data:data,options:options) }
        // The desktop rig is usually under 300 physical pixels high.
        // Decode at the requested size, without a second full-size surface.
        let settings:[CFString:Any] = [
            kCGImageSourceThumbnailMaxPixelSize:1024,
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceShouldCache:false
        ]
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,settings as CFDictionary)
        else { throw RenderError.invalidAtlas }
        // JPEG thumbnails may contain undefined padding in the fourth
        // channel. Metal needs an explicit coverage value for every texel.
        let w=image.width,h=image.height,row=((w*4+255)/256)*256
        let layout=CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let bytes=device.makeBuffer(length:row*h,options:.storageModeShared),
              let space=CGColorSpace(name:CGColorSpace.sRGB),
              let rgba=CGContext(data:bytes.contents(),width:w,height:h,bitsPerComponent:8,
                                 bytesPerRow:row,space:space,bitmapInfo:layout)
        else { throw RenderError.invalidAtlas }
        rgba.setBlendMode(.copy)
        rgba.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        // Explicit sRGB matches the full-size JPEG path. Some CGImage
        // loader paths otherwise sample the colour bytes as linear.
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm_srgb,
            width:w,height:h,mipmapped:true)
        desc.storageMode = .private
        desc.usage = .shaderRead
        guard let texture=device.makeTexture(descriptor:desc),let cmd=queue.makeCommandBuffer(),
              let blit=cmd.makeBlitCommandEncoder() else { throw RenderError.allocationFailed }
        blit.copy(from:bytes,sourceOffset:0,sourceBytesPerRow:row,sourceBytesPerImage:row*h,
                  sourceSize:MTLSize(width:w,height:h,depth:1),to:texture,destinationSlice:0,
                  destinationLevel:0,destinationOrigin:MTLOrigin())
        blit.generateMipmaps(for:texture)
        blit.endEncoding()
        cmd.commit()
        return texture
    }

    // Never allocate a Retina-sized multisample surface for the background.
    // Keep the small pet window at its original backing scale and antialiasing.
    private(set) var lakeSize:CGSize?
    func configure(lake: Bool, size: CGSize) {
        guard let view else { return }
        view.releaseDrawables()
        view.autoResizeDrawable = !lake
        view.sampleCount = lake ? 1 : desktopSamples
        lakeSize=nil
        if lake {
            let factor = min(1, sqrt(2_100_000 / max(1, size.width*size.height)))
            view.drawableSize = CGSize(width:max(1,(size.width*factor).rounded()),
                                       height:max(1,(size.height*factor).rounded()))
            lakeSize=view.drawableSize
        }
    }


    // Shared by thumbnails, mirror and presentation. Only the draw's
    // palette and mesh buffers are referenced by the command buffer.
    private func encode(_ encoder:MTLRenderCommandEncoder, assets:Assets, palette:MTLBuffer,
                        model:PetMatrix, projection:PetMatrix, light:SIMD4<Float>,
                        samples:Int, battle:BattleFrame?=nil, fragments:BattleDebris?=nil, ridge:SIMD2<Float> = .zero,
                        morphWeights:[Float]=[]) {
        encoder.setRenderPipelineState(samples==1 ? singleSample : pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(assets.vertices,offset:0,index:0)
        encoder.setVertexBuffer(palette,offset:0,index:1)
        var active=0
        for (i,r) in assets.regions.enumerated() {
            let w=i<morphWeights.count ? morphWeights[i]:r.weight
            if w.isFinite && abs(w)>1e-6 && r.last>r.first {
                activeRegions[active]=SIMD4(Float(r.first),Float(r.last),Float(r.base),w*r.scale)
                active+=1
            }
        }
        // A valid binding is required even on frames with no active targets.
        encoder.setVertexBuffer(assets.deltas ?? assets.vertices,offset:0,index:3)
        activeRegions.withUnsafeBytes { data in
            encoder.setVertexBytes(data.baseAddress!,length:max(1,active)*16,index:4)
        }
        var brightness=light
        encoder.setFragmentBytes(&brightness,length:16,index:0)
        var fx=SIMD4<Float>(battle?.overload ?? 0,battle?.charge ?? 0,battle?.blink ?? 0,0)
        if fragments != nil { fx = .zero }
        encoder.setFragmentBytes(&fx,length:16,index:2)
        var haze=ridge
        encoder.setFragmentBytes(&haze,length:8,index:3)
        func piece(_ matrix:PetMatrix,_ tint:SIMD4<Float>,_ map:MTLTexture,_ buffer:MTLBuffer,_ offset:Int,_ count:Int) {
            var frame=Uniforms(model:matrix,projection:projection,active:SIMD4(UInt32(active),0,0,0)),color=tint
            encoder.setVertexBytes(&frame,length:MemoryLayout<Uniforms>.stride,index:2)
            encoder.setFragmentTexture(map,index:0)
            encoder.setFragmentBytes(&color,length:16,index:1)
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:count,indexType:.uint32,
                                          indexBuffer:buffer,indexBufferOffset:offset)
        }
        if let fragments,let battle,let part=assets.parts.first {
            var tint=part.tint
            tint.w*=battle.fade
            for segment in fragments.segments {
                let matrix=fragments.transform(segment,time:battle.burst,model:model,lake:battle.world != nil)
                piece(matrix,tint,part.atlas,fragments.indices,segment.offset,segment.count)
            }
        } else {
            for part in assets.parts {
                piece(model,part.tint,part.atlas,assets.indices,part.offset,part.count)
            }
        }
    }

    private func readback(_ buffer:MTLBuffer,width:Int,height:Int,row:Int)->CGImage? {
        let bytes=Data(bytes:buffer.contents(),count:row*height)
        guard let provider=CGDataProvider(data:bytes as CFData),
              let space=CGColorSpace(name:CGColorSpace.sRGB) else { return nil }
        let flags=CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:row,
                       space:space,bitmapInfo:CGBitmapInfo(rawValue:flags),provider:provider,
                       decode:nil,shouldInterpolate:false,intent:.defaultIntent)
    }

    func thumbnail(mesh:MetalMesh,bones:[PetMatrix],model:PetMatrix,projection:PetMatrix,guardian:Bool,morphWeights:[Float]=[]) throws -> Data {
        let asset=try upload(mesh,fullTexture:false)
        let w=216,h=152,row=1024
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false)
        d.storageMode = .private; d.usage = .renderTarget
        guard let target=device.makeTexture(descriptor:d) else { throw RenderError.allocationFailed }
        d.pixelFormat = .depth32Float
        guard bones.count>=asset.joints, let z=device.makeTexture(descriptor:d),
              let command=queue.makeCommandBuffer(),
              let pixels=device.makeBuffer(length:row*h,options:.storageModeShared),
              let palette=bones.withUnsafeBytes({ bytes in
                  device.makeBuffer(bytes:bytes.baseAddress!,length:asset.joints*64,options:.storageModeShared)
              }) else { throw RenderError.allocationFailed }
        let pass=MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture=z;pass.depthAttachment.loadAction = .clear;pass.depthAttachment.clearDepth=1
        guard let encoder=command.makeRenderCommandEncoder(descriptor:pass) else { throw RenderError.allocationFailed }
        encode(encoder,assets:asset,palette:palette,model:model,projection:projection,
               light:SIMD4(0.24,guardian ? 1:0,0,0),samples:1,morphWeights:morphWeights)
        encoder.endEncoding()
        guard let blit=command.makeBlitCommandEncoder() else { throw RenderError.allocationFailed }
        blit.copy(from:target,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),
                  sourceSize:MTLSize(width:w,height:h,depth:1),to:pixels,destinationOffset:0,
                  destinationBytesPerRow:row,destinationBytesPerImage:row*h)
        blit.endEncoding()
        command.commit();command.waitUntilCompleted()
        guard command.status == .completed,let image=readback(pixels,width:w,height:h,row:row),
              let data=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else {
            throw RenderError.invalidAtlas
        }
        return data
    }

    func draw(bones: [simd_float4x4], model: simd_float4x4, projection: simd_float4x4,
              pulse: Float, guardian: Bool, lake: LakeScene?, battle: BattleFrame?=nil, ridge:Float=0,lip:Float=0,
              morphWeights:[Float]=[], moveTo:CGPoint?=nil) {
        guard let view,let assets,bones.count>=assets.joints else { return }
        #if METAL_CHECK || APP_CHECK
        // A scripted seek can submit several frames in one display interval.
        // Only readback requests must wait for a free palette.
        guard available.wait(timeout:capture ? .now() + .seconds(2) : .now()) == .success else { return }
        #else
        guard available.wait(timeout:.now()) == .success else { return }
        #endif
        if view.presentsWithTransaction != (moveTo != nil) { view.presentsWithTransaction = moveTo != nil }
        if let lakeSize,view.drawableSize != lakeSize { view.drawableSize=lakeSize }
        guard let command=queue.makeCommandBuffer(),let pass=view.currentRenderPassDescriptor,
              let drawable=view.currentDrawable else { available.signal();return }
        pass.depthAttachment.storeAction = .dontCare
        let palette=palettes[next]
        next=(next+1)%palettes.count
        bones.withUnsafeBytes { bytes in
            palette.contents().copyMemory(from:bytes.baseAddress!,byteCount:assets.joints*64)
        }
        let visible=(lake?.showActor != false) && (battle?.visible != false)
        let direct=battle?.direction.direct == true
        let disintegrating=direct && (battle?.burst ?? -1)>=0 && (battle?.fade ?? 0)>0 && battle?.born != true
        if direct,let battle,battle.hit>=0,battle.fade>0,!battle.born {
            if broken==nil { broken=BattleDebris(device:device,assets:assets) }
        } else { broken=nil }
        let showDebris=disintegrating && broken != nil
        if battle?.finished==true { effects.shield=nil }
        func encodePet(_ encoder:MTLRenderCommandEncoder,_ transform:PetMatrix,_ reflected:Bool) {
            guard visible || showDebris else { return }
            let light=SIMD4<Float>(pulse,guardian ? 1:0,reflected ? 1:0,lake?.inWater == true ? 1:0)
            encode(encoder,assets:assets,palette:palette,model:model,projection:transform,light:light,
                   samples:reflected ? 1:view.sampleCount,battle:battle,fragments:showDebris ? broken:nil,
                   ridge:reflected ? .zero:SIMD2(ridge,lip*Float(drawable.texture.height)),morphWeights:morphWeights)
        }
        if let lake { lake.reflect(command,size:view.drawableSize) { encodePet($0,$1,true) } }
        guard let encoder=command.makeRenderCommandEncoder(descriptor:pass) else {
            available.signal();return
        }
        if let lake { lake.draw(in:encoder) }
        else if view.sampleCount==1 { drawBackdrop?(encoder) }
        encodePet(encoder,projection,false)
        lake?.droplets(in:encoder)
        if let battle { effects.draw(encoder,battle,samples:view.sampleCount) }
        encoder.endEncoding()
        #if METAL_CHECK || APP_CHECK
        let width=drawable.texture.width,height=drawable.texture.height
        let stride=((width*4+255)/256)*256
        var copy:MTLBuffer?
        if capture,let pixels=device.makeBuffer(length:stride*height,options:.storageModeShared),
           let blit=command.makeBlitCommandEncoder() {
            blit.copy(from:drawable.texture,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),
                      sourceSize:MTLSize(width:width,height:height,depth:1),to:pixels,
                      destinationOffset:0,destinationBytesPerRow:stride,destinationBytesPerImage:stride*height)
            blit.endEncoding()
            copy=pixels
        }
        #endif
        if moveTo == nil { command.present(drawable) }
        #if METAL_CHECK
        command.addCompletedHandler { [timing,available] buffer in
            timing.completed(buffer)
            available.signal()
        }
        #else
        command.addCompletedHandler { [available] _ in available.signal() }
        #endif
        command.commit()
        if let moveTo {
            // Never move a window carrying the previous frame if Metal
            // skipped this draw. Pair the new local pose and panel origin.
            command.waitUntilScheduled()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.window?.setFrameOrigin(moveTo)
            drawable.present()
            CATransaction.commit()
        }
        #if METAL_CHECK || APP_CHECK
        if let copy {
            command.waitUntilCompleted()
            if command.status == .completed { frameImage=readback(copy,width:width,height:height,row:stride) }
        }
        #endif
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex {
        float3 position;
        float2 uv;
        short4 normal;
        ushort4 joints;
        ushort4 weights;
    };
    struct Frame { float4x4 model, projection; uint4 active; };
    struct Delta { short4 offset, normal; };
    struct Raster { float4 position [[position]]; float2 uv; half3 normal; float height; };
    vertex Raster skinVertex(uint id [[vertex_id]], device const Vertex *vertices [[buffer(0)]],
                             constant float4x4 *bones [[buffer(1)]], constant Frame &f [[buffer(2)]],
                             device const Delta *delta [[buffer(3)]], constant float4 *region [[buffer(4)]]) {
        const Vertex v = vertices[id];
        float3 position=v.position,n=float3(v.normal.xyz)/32767.f;
        for(uint i=0;i<f.active.x;++i){
            float4 info=region[i];
            if(id>=uint(info.x) && id<uint(info.y)){
                Delta morph=delta[uint(info.z)+id-uint(info.x)];
                position+=float3(morph.offset.xyz)*info.w;
                n+=float3(morph.normal.xyz)*info.w;
            }
        }
        float4 w = float4(v.weights);
        float total = dot(w, float4(1));
        w = total > 0 ? w / total : float4(1,0,0,0);
        float4x4 skin = bones[v.joints.x]*w.x + bones[v.joints.y]*w.y
                      + bones[v.joints.z]*w.z + bones[v.joints.w]*w.w;
        Raster out;
        float4 world=f.model * (skin * float4(position,1));
        out.position = f.projection * world;
        out.height = world.y;
        float3 normal = (f.model * (skin * float4(n,0))).xyz;
        out.normal = half3(normal * rsqrt(max(dot(normal,normal),1e-12)));
        out.uv = v.uv;
        return out;
    }

    fragment half4 shadePet(Raster in [[stage_in]], texture2d<half> atlas [[texture(0)]],
                            constant float4 &light [[buffer(0)]], constant float4 &tint [[buffer(1)]],
                            constant float4 &fx [[buffer(2)]],
                            constant float2 &haze [[buffer(3)]]) {
        if (light.z>0 && in.height<0.) discard_fragment();
        if (haze.x>0. && haze.y>0. && in.position.y>haze.y) discard_fragment();
        constexpr sampler tex(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(4));
        half4 paint = atlas.sample(tex,in.uv)*half4(tint);
        if(paint.a<.002h)discard_fragment();
        half3 n = normalize(in.normal);
        half3 albedo = paint.rgb;
        half pulse = saturate(half(light.x));
        bool guardian = light.y > 0;

        // A warm softbox, cool sky fill and a narrow grazing highlight.
        half key = saturate(dot(n,half3(-.43h,.65h,.63h))*.82h+.18h);
        half fill = saturate(dot(n,half3(.79h,.16h,.59h)));
        half edge = 1.h-saturate(abs(n.z));
        half rim = edge*edge*saturate(dot(n,half3(.58h,.73h,-.36h))+.22h);
        half3 diffuse = mix(half3(.39h,.34h,.32h),half3(.66h,.73h,.86h),n.y*.5h+.5h)
                      + key*half3(.89h,.81h,.69h) + fill*half3(.23h,.25h,.30h);
        half3 color = albedo*diffuse + rim*half3(.13h,.18h,.25h);
        if (guardian) {
            half red = (albedo.r-max(albedo.g,albedo.b))/(dot(albedo,half3(.24h,.65h,.11h))+.01h);
            half mark = smoothstep(.12h,.24h,red)*smoothstep(.04h,.22h,albedo.r);
            color *= mix(1.h,.48h+.52h*pulse,mark);
            color += half3(2.6h,.008h,.19h)*mark*(.65h*pulse);
            half load=half(fx.x);
            color+=mark*half(fx.y)*half3(1.22h,.05h,.17h);
            color=mix(color,color*.027h+half3(.001h,.005h,.012h),load);
            color+=smoothstep(.4h,.9h,mark)*load*load*load*half3(.05h,.63h,1.7h);
            color*=1.h-half(fx.z)*.64h;
            half glint = saturate(dot(n,half3(-.24h,.36h,.90h)));
            color += half3(.12h,.13h,.16h)*powr(glint,26.h);
        }
        if (light.w>0.) {
            half dry = half(smoothstep(-.015,.15,in.height));
            color *= mix(half3(.41h,.57h,.63h),half3(.88h,.92h,1.h),dry);
        }
        // Compress the highlights, then resolve antialiasing in premultiplied
        // display space so the perimeter stays clean against light wallpaper.
        color = saturate(color*(1.14h/(1.h+.38h*color)));
        half3 srgb = select(12.92h*color,1.055h*powr(color,half3(1.h/2.4h))-.055h,color>.0031308h);
        if(haze.x>0.){
            float gap=haze.y-in.position.y;
            float contact=haze.y>0. ? 1.-smoothstep(0.,6.,gap) : 0.;
            srgb=mix(srgb,half3(.42h,.57h,.75h),half(saturate(haze.x)));
            srgb*=1.h-half(.28*contact);
        }
        return half4(srgb*paint.a,paint.a);
    }
    """
}
