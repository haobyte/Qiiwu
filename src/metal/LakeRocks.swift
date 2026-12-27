import MetalKit
import ImageIO
import simd

/// Two scanned meshes and two draw calls per pass. Positions and rotations
/// match lake-rocks.js; completely submerged placements need no surface pass.
@MainActor
final class LakeRocks {
    private enum ResourceError: Error { case missing, malformed, allocation, upload }

    private struct Rock {
        let center: SIMD4<Float>  // xyz, sin(yaw)
        let scale: SIMD4<Float>   // xyz, cos(yaw)
        let yaw: Float

        init(_ x: Float, _ z: Float, _ rx: Float, _ rz: Float, _ top: Float, _ angle: Float) {
            let base = -0.22 - 0.2 * top
            center = SIMD4(x, base, z, sin(angle))
            scale = SIMD4(rx, top-base, rz, cos(angle))
            yaw = angle
        }
    }

    private static let fractured = [
        Rock(-2.64, 2.92, 0.44, 0.54, 0.14, 2.04),
        Rock(5.10, -8.75, 1.26, 0.89, 0.41, 2.44),
        Rock(-6.30, -12.0, 0.88, 0.74, 0.28, 2.10),
        Rock(-3.93, -1.45, 0.48, 0.43, 0.15, 0.50),
        Rock(6.25, -14.3, 1.31, 0.97, 0.40, -1.0),
    ]
    private static let round = [
        Rock(0.52, -5.1, 1.30, 1.10, 1.07, -0.53),
        Rock(1.60, -5.59, 0.77, 0.78, 0.51, 0.60),
        Rock(-0.51, -4.99, 0.59, 0.67, 0.23, 1.42),
        Rock(-3.28, -1.80, 1.06, 0.88, 0.58, -1.30),
        Rock(3.00, 3.04, 1.63, 1.25, 0.80, 0.90),
        Rock(-5.2, -12.4, 1.62, 1.2, 0.44, 1.30),
        Rock(3.65, 2.34, 0.78, 0.67, 0.28, -0.52),
        Rock(5.25, -14.0, 1.60, 1.33, 0.68, 0.69),
        Rock(-6.8, -19.4, 0.86, 0.60, 0.25, 0.95),
    ]

    static let shadowFootprints: [(x: Float, z: Float, rx: Float, rz: Float, yaw: Float)] =
        (fractured + round).map { ($0.center.x, $0.center.z, $0.scale.x, $0.scale.z, $0.yaw) }

    private struct Scan {
        let mesh: MTLBuffer
        let instances: MTLBuffer
        let atlas: MTLTexture
        let vertexCount, indexCount, side: Int
        let height: [UInt8]
        let rocks: [Rock]

        // Resolve the height grid with the inverse of the vertex transform.
        func contains(_ x: Float, _ z: Float) -> Bool {
            let edge = Float(side-1)
            for rock in rocks {
                let p = rock.center, s = rock.scale, dx = x-p.x, dz = z-p.z
                let u = (s.w*dx-p.w*dz)/s.x, v = (p.w*dx+s.w*dz)/s.z
                guard abs(u)<1, abs(v)<1 else { continue }
                let a = (0.5*u+0.5)*edge, b = (0.5*v+0.5)*edge
                let i = min(Int(a),side-2), j = min(Int(b),side-2)
                let k = i+j*side
                let upper = simd_mix(Float(height[k]), Float(height[k+1]), a-Float(i))
                let lower = simd_mix(Float(height[k+side]), Float(height[k+side+1]), a-Float(i))
                let level = simd_mix(upper, lower, b-Float(j))
                if p.y + s.y*(level-1)/254 > 0 { return true }
            }
            return false
        }

        // Only on a desktop click. Reject the unit box before testing any
        // triangles, then reuse the packed shared buffer for an exact ray hit.
        func intersects(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool {
            for rock in rocks {
                let p = rock.center, s = rock.scale
                func object(_ point: SIMD3<Float>) -> SIMD3<Float> {
                    let dx = point.x-p.x, dz = point.z-p.z
                    return SIMD3((s.w*dx-p.w*dz)/s.x,(point.y-p.y)/s.y,(p.w*dx+s.w*dz)/s.z)
                }
                let origin = object(start), direction = object(end)-origin
                var enter: Float = 0, leave: Float = 1
                for axis in 0..<3 {
                    let low: Float = axis == 1 ? 0 : -1
                    let o = origin[axis], d = direction[axis]
                    if abs(d) < 1e-7 {
                        if o<low || o>1 { leave = -1; break }
                    } else {
                        let a = (low-o)/d, b = (1-o)/d
                        enter = max(enter,min(a,b))
                        leave = min(leave,max(a,b))
                    }
                }
                if enter>leave { continue }
                let raw = mesh.contents()
                let positions = raw.assumingMemoryBound(to:Int16.self)
                let indices = raw.advanced(by:vertexCount*16).assumingMemoryBound(to:UInt16.self)
                func vertex(_ i: Int) -> SIMD3<Float> {
                    let n = 3*Int(indices[i])
                    return SIMD3(Float(positions[n]),Float(positions[n+1]),Float(positions[n+2])) / 32767
                }
                for i in stride(from:0,to:indexCount,by:3) {
                    let a = vertex(i), ab = vertex(i+1)-a, ac = vertex(i+2)-a
                    let h = simd_cross(direction,ac), det = simd_dot(ab,h)
                    if abs(det) < 1e-8 { continue }
                    let delta = origin-a, u = simd_dot(delta,h)/det
                    if u<0 || u>1 { continue }
                    let q = simd_cross(delta,ab), v = simd_dot(direction,q)/det
                    if v<0 || u+v>1 { continue }
                    let t = simd_dot(ac,q)/det
                    if t>=0 && t<=1 { return true }
                }
            }
            return false
        }
    }

    private let pipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let scans: [Scan]

    init(device: MTLDevice) throws {
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "stoneVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "stoneColor")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let test = MTLDepthStencilDescriptor()
        test.depthCompareFunction = .less
        test.isDepthWriteEnabled = true
        guard let depth = device.makeDepthStencilState(descriptor: test),
              let queue = device.makeCommandQueue(), let upload = queue.makeCommandBuffer(),
              let blit = upload.makeBlitCommandEncoder() else { throw ResourceError.allocation }
        self.depth = depth
        scans = try [
            Self.load("boulder_01", Self.fractured, device, blit),
            Self.load("namaqualand_boulder_04", Self.round, device, blit)
        ]
        blit.endEncoding()
        upload.commit()
        upload.waitUntilCompleted()
        guard upload.status == .completed else { throw ResourceError.upload }
    }

    private static func load(_ stem: String, _ rocks: [Rock], _ device: MTLDevice,
                             _ blit: MTLBlitCommandEncoder) throws -> Scan {
        guard let file = Bundle.main.url(forResource:stem,withExtension:"bin"),
              let texture = Bundle.main.url(forResource:stem+"_diff",withExtension:"webp")
        else { throw ResourceError.missing }
        let data = try Data(contentsOf:file,options:.mappedIfSafe)
        guard data.count >= 16 else { throw ResourceError.malformed }
        func field(_ offset: Int) -> Int {
            data.withUnsafeBytes { Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:offset,as:UInt32.self))) }
        }
        let n = field(0), indices = field(4), side = field(8)
        let length = n*16 + 2*indices
        // The two bundled scans contain 6,800 triangles each. Bound the
        // worst-case click to 14 instances of that many triangles.
        guard field(12)==2, n>0, n<=65536, side>=2, side<=1024, indices>0, indices<=20_400,
              indices.isMultiple(of:3), data.count==16+length+side*side else { throw ResourceError.malformed }
        let mesh = try data.withUnsafeBytes { raw -> MTLBuffer in
            for i in 0..<indices {
                let index = raw.loadUnaligned(fromByteOffset:16+n*16+i*2,as:UInt16.self)
                guard index<n else { throw ResourceError.malformed }
            }
            guard let b = device.makeBuffer(bytes:raw.baseAddress!+16,length:length,options:.storageModeShared)
            else { throw ResourceError.allocation }
            return b
        }
        let items = rocks.flatMap { [$0.center, $0.scale] }
        guard let instances = items.withUnsafeBytes({ raw in
            device.makeBuffer(bytes:raw.baseAddress!,length:raw.count,options:.storageModeShared)
        }) else { throw ResourceError.allocation }
        let atlas = try autoreleasepool { try granite(texture, device, blit) }
        return Scan(mesh:mesh,instances:instances,atlas:atlas,vertexCount:n,indexCount:indices,
                    side:side,height:Array(data.suffix(side*side)),rocks:rocks)
    }

    // The granite material only needs diffuse luminance. A mipmapped R8 map
    // stores one byte per texel, and ImageIO does the downsample on load.
    private static func granite(_ url: URL, _ device: MTLDevice, _ blit: MTLBlitCommandEncoder) throws -> MTLTexture {
        let options: [CFString:Any] = [kCGImageSourceThumbnailMaxPixelSize:1024,
            kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceShouldCache:false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
        else { throw ResourceError.malformed }
        let w = image.width, h = image.height, row = (w+255)/256*256
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:w,height:h,mipmapped:true)
        desc.storageMode = .private
        desc.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor:desc),
              let data = device.makeBuffer(length:row*h,options:.storageModeShared),
              let gray = CGColorSpace(name:CGColorSpace.genericGrayGamma2_2),
              let ctx = CGContext(data:data.contents(),width:w,height:h,bitsPerComponent:8,
                                  bytesPerRow:row,space:gray,bitmapInfo:CGImageAlphaInfo.none.rawValue)
        else { throw ResourceError.allocation }
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        blit.copy(from:data,sourceOffset:0,sourceBytesPerRow:row,sourceBytesPerImage:row*h,
                  sourceSize:MTLSize(width:w,height:h,depth:1),to:texture,destinationSlice:0,
                  destinationLevel:0,destinationOrigin:MTLOrigin())
        blit.generateMipmaps(for:texture)
        return texture
    }

    func contains(x: Float, z: Float) -> Bool {
        scans.contains { $0.contains(x,z) }
    }

    func intersects(from eye: SIMD3<Float>, to point: SIMD3<Float>) -> Bool {
        scans.contains { $0.intersects(from:eye,to:point) }
    }

    func draw(encoder: MTLRenderCommandEncoder, projection: simd_float4x4,
              mirrored: Bool, time: Float = 0) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setCullMode(.none)
        var camera = projection, flags = SIMD2<Float>(time,mirrored ? 1 : 0)
        encoder.setVertexBytes(&camera,length:MemoryLayout<simd_float4x4>.stride,index:2)
        encoder.setFragmentBytes(&flags,length:MemoryLayout<SIMD2<Float>>.stride,index:0)
        for scan in scans {
            var count = UInt32(scan.vertexCount)
            encoder.setVertexBuffer(scan.mesh,offset:0,index:0)
            encoder.setVertexBuffer(scan.instances,offset:0,index:1)
            encoder.setVertexBytes(&count,length:MemoryLayout<UInt32>.size,index:3)
            encoder.setFragmentTexture(scan.atlas,index:0)
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:scan.indexCount,indexType:.uint16,
                indexBuffer:scan.mesh,indexBufferOffset:scan.vertexCount*16,instanceCount:scan.rocks.count)
        }
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Stone { float4 center; float4 scale; };
    struct Fragment { float4 position [[position]]; float3 world; half3 normal; float2 uv; };
    vertex Fragment stoneVertex(uint i [[vertex_id]], uint id [[instance_id]],
        device const short *scan [[buffer(0)]], constant Stone *rocks [[buffer(1)]],
        constant float4x4 &camera [[buffer(2)]], constant uint &count [[buffer(3)]]) {
        // Read the original packed planes directly. The GPU index data is
        // in the same buffer, immediately after the two-channel UVs.
        uint p = 3*i, n = p+3*count, uv = 6*count+2*i;
        float3 point = float3(scan[p],scan[p+1],scan[p+2])/32767.f;
        float3 normal = float3(scan[n],scan[n+1],scan[n+2])/32767.f;
        Stone rock = rocks[id];
        float2x2 turn(float2(rock.scale.w,-rock.center.w),float2(rock.center.w,rock.scale.w));
        point *= rock.scale.xyz;
        point.xz = turn*point.xz;
        normal /= rock.scale.xyz;
        normal.xz = turn*normal.xz;
        Fragment out;
        out.world = rock.center.xyz+point;
        out.position = camera*float4(out.world,1);
        out.normal = half3(normalize(normal));
        float2 st = float2(as_type<ushort2>(short2(scan[uv],scan[uv+1])))/65535.f;
        out.uv = float2(st.x,1-st.y);
        return out;
    }
    fragment half4 stoneColor(Fragment f [[stage_in]], texture2d<half> map [[texture(0)]],
                              constant float2 &flags [[buffer(0)]]) {
        constexpr sampler samp(filter::linear,mip_filter::linear,address::clamp_to_edge,max_anisotropy(2));
        half grain = map.sample(samp,f.uv).r;
        if(flags.y>0 && f.world.y<0) discard_fragment();
        float2 p = f.world.xz;
        float wave = .011*sin(dot(p,float2(2.4,1.1))-flags.x*2.1)
                   + .007*sin(dot(p,float2(-1.7,3.2))-flags.x*1.85);
        half wet = 1.h-smoothstep(.024h,.18h,half(f.world.y-wave)+.06h*(grain-.5h));
        half3 n = normalize(f.normal);
        half sky = saturate(n.y*.5h+.5h);
        half sun = saturate(dot(n,half3(-.59h,.78h,.18h)));
        half sparkle = powr(saturate(dot(n,half3(-.388h,.526h,.756h))),26.h);
        half tone = powr(max(grain,.001h),.78h);
        half3 color = tone*(mix(half3(.23h,.23h,.26h),half3(.72h,.74h,.78h),sky)
                            + sun*half3(.54h,.475h,.39h));
        color *= mix(half3(1.04h,1.02h,.99h),half3(.63h,.65h,.69h),wet);
        color += sparkle*(.045h+.17h*wet);
        return half4(saturate(color),1);
    }
    """
}
