import MetalKit
import ImageIO
import simd

/// Background and water share the main depth buffer. Waves displace a
/// perspective grid in metres, so feet and rocks intersect the moving surface.
@MainActor
final class LakeWater {
    private enum Failure: Error { case texture, pipeline, geometry }
    private struct Frame {
        var camera, inverse: simd_float4x4
        var eyeTime, shadow, options: SIMD4<Float>
    }
    private struct Ripple {
        let origin: SIMD2<Float>
        let amplitude: Float
        var start: Float?
    }
    private let sky, water: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let plate, wind, shade: MTLTexture
    private let grid: MTLBuffer
    private let count: Int
    private var impulses: [Ripple] = []
    private var packets = Array(repeating: SIMD4<Float>.zero, count: 20)

    init(device: MTLDevice) throws {
        guard let url=Bundle.main.url(forResource:"sierra-cove",withExtension:"webp"),
              let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,nil),
              image.width==1672, image.height==941 else { throw Failure.texture }
        let library=try device.makeLibrary(source:Self.shader,options:nil)
        func pipeline(_ vertex:String,_ fragment:String) throws -> MTLRenderPipelineState {
            let desc=MTLRenderPipelineDescriptor()
            desc.vertexFunction=library.makeFunction(name:vertex)
            desc.fragmentFunction=library.makeFunction(name:fragment)
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            desc.depthAttachmentPixelFormat = .depth32Float
            return try device.makeRenderPipelineState(descriptor:desc)
        }
        sky=try pipeline("skyVertex","skyPixel")
        water=try pipeline("waterVertex","waterPixel")
        let state=MTLDepthStencilDescriptor()
        state.depthCompareFunction = .lessEqual
        state.isDepthWriteEnabled=true
        guard let zState=device.makeDepthStencilState(descriptor:state) else { throw Failure.pipeline }
        depth=zState

        // Decode the reference plate once. Its display-space values already
        // include photographic exposure, just like the supplied reflection.
        let loader=MTKTextureLoader(device:device)
        plate=try loader.newTexture(cgImage:image,options:[
            .origin:MTKTextureLoader.Origin.topLeft, .SRGB:false, .generateMipmaps:true,
            .textureUsage:MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode:MTLStorageMode.private.rawValue
        ])
        wind=try Self.map(device,format:.rg8Unorm,channels:2,bytes:Self.windSpectrum())
        shade=try Self.map(device,format:.r8Unorm,channels:1,bytes:Self.occlusion())

        // One strip with degenerate row joins. Spend vertices around the
        // walker, not on the horizon. The coordinate pair is (x, eye.z-z).
        let nx=192, nz=168
        var locations=[SIMD2<Float>]()
        locations.reserveCapacity((nx+2)*2*nz)
        func column(_ i:Int) -> Float {
            let u=Float(i)*2/Float(nx)-1
            let square=u*u, fourth=square*square
            return u*(5.5+14*square+118*fourth*fourth*square)
        }
        func row(_ i:Int) -> Float {
            let u=Float(i)/Float(nz)
            let square=u*u, fourth=square*square
            return 2.1+u*(11+10*square+130*fourth*fourth*square)
        }
        for j in 0..<nz {
            let a=row(j),b=row(j+1)
            locations.append(SIMD2(column(0),a))
            for i in 0...nx {
                let x=column(i)
                locations.append(SIMD2(x,a))
                locations.append(SIMD2(x,b))
            }
            locations.append(SIMD2(column(nx),b))
        }
        guard let points=locations.withUnsafeBytes({ data in
            device.makeBuffer(bytes:data.baseAddress!,length:data.count,options:.storageModeShared)
        }) else { throw Failure.geometry }
        grid=points; count=locations.count
    }

    private static func map(_ device:MTLDevice, format:MTLPixelFormat,channels:Int,bytes:[UInt8]) throws -> MTLTexture {
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:256,height:256,mipmapped:false)
        d.storageMode = .shared
        d.usage = .shaderRead
        guard let t=device.makeTexture(descriptor:d) else { throw Failure.texture }
        bytes.withUnsafeBytes {
            t.replace(region:MTLRegionMake2D(0,0,256,256),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:256*channels)
        }
        return t
    }

    // A periodic sum of wind-aligned capillary slopes. Two independently
    // advected samples provide the fine structure between larger wave crests.
    private static func windSpectrum() -> [UInt8] {
        var seed:UInt32=3819
        func random() -> Float {
            seed=seed &* 1664525 &+ 1013904223
            return Float(seed)/4294967296
        }
        var slopes=Array(repeating: SIMD2<Float>.zero,count:256*256)
        for _ in 0..<44 {
            let frequency=3+24*pow(random(),1.4), angle=1.03+(random()-0.5)*2.1
            let kx=Int((frequency*cos(angle)).rounded()), kz=Int((frequency*sin(angle)).rounded())
            let phase=random()*2 * .pi
            let amplitude:Float=0.029*(0.65+0.70*random())/(1+frequency*0.027)
            let axis=SIMD2(Float(kx),Float(kz))*(amplitude/frequency)
            let lut=(0..<256).map { axis*cos(Float($0)*(.pi/128)+phase) }
            for j in 0..<256 {
                for i in 0..<256 { slopes[j*256+i] += lut[(i*kx+j*kz)&255] }
            }
        }
        var data=[UInt8](repeating:0,count:slopes.count*2)
        for (i,v) in slopes.enumerated() {
            let encoded=simd_clamp(v+0.5,.zero,.one)*255
            data[2*i]=UInt8(encoded.x.rounded()); data[2*i+1]=UInt8(encoded.y.rounded())
        }
        return data
    }

    // Bake contact shadows from the same world-space placements as the
    // granite. A single byte per cell avoids a separate shadow render pass.
    private static func occlusion() -> [UInt8] {
        var data=[UInt8](repeating:255,count:256*256)
        for rock in LakeRocks.shadowFootprints {
            let c=cos(rock.yaw),s=sin(rock.yaw)
            let wx=rock.rx*1.11, wz=rock.rz*1.12
            for j in 0..<256 {
                let z=(Float(j)+0.5)/8-24-rock.z+0.07
                if abs(z)>2*max(wx,wz) { continue }
                for i in 0..<256 {
                    let x=(Float(i)+0.5)/8-16-rock.x-0.13
                    let a=(x*c-z*s)/wx, b=(x*s+z*c)/wz
                    let strength=max(0,min(1,(1.5-a*a-b*b)*0.93))
                    let shade=1-0.53*strength*strength*(3-2*strength)
                    data[j*256+i]=min(data[j*256+i],UInt8(shade*255))
                }
            }
        }
        return data
    }

    func addRipple(x:Float,z:Float,strength:Float) {
        guard x.isFinite,z.isFinite,strength.isFinite,strength>0 else { return }
        if impulses.count == packets.count { impulses.removeFirst() }
        let h=strength>0.15 ? 0.02+min(strength,1)*0.08 : min(strength,0.105)
        impulses.append(Ripple(origin:SIMD2(x,z),amplitude:h,start:nil))
    }

    func draw(encoder:MTLRenderCommandEncoder,projection:simd_float4x4,eye:SIMD3<Float>,
              time:Float,reflection:MTLTexture?,shadow:SIMD4<Float>) {
        impulses.removeAll { ripple in
            guard let start=ripple.start else { return false }
            return time-start>2.2 || time<start
        }
        for i in impulses.indices {
            if impulses[i].start == nil { impulses[i].start=time }
            let item=impulses[i], age=time-(item.start ?? time)
            let fade=min(1,(2.2-age)*2)
            packets[i]=SIMD4(item.origin.x,item.origin.y,age*1.64,item.amplitude*fade/(1+2.3*age))
        }
        var frame=Frame(camera:projection,inverse:projection.inverse,eyeTime:SIMD4(eye,time),shadow:shadow,
                        options:SIMD4(Float(impulses.count),reflection==nil ? 0:1,0,0))
        encoder.setCullMode(.none)
        encoder.setDepthStencilState(depth)
        encoder.setVertexBytes(&frame,length:MemoryLayout<Frame>.stride,index:0)
        encoder.setFragmentBytes(&frame,length:MemoryLayout<Frame>.stride,index:0)
        encoder.setFragmentTexture(plate,index:0)
        encoder.setRenderPipelineState(sky)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)

        encoder.setRenderPipelineState(water)
        encoder.setVertexBuffer(grid,offset:0,index:1)
        packets.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!,length:MemoryLayout<SIMD4<Float>>.stride*max(1,impulses.count),index:2)
        }
        encoder.setFragmentTexture(wind,index:1)
        encoder.setFragmentTexture(reflection ?? plate,index:2)
        encoder.setFragmentTexture(shade,index:3)
        encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:count)
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Frame {
        float4x4 camera, inverse;
        float4 eyeTime, shadow, options;
    };
    struct SkyVertex {
        float4 position [[position]];
        float3 ray;
    };
    struct WaterVertex {
        float4 position [[position]];
        float3 world;
        float2 gradient;
        float crest;
    };

    // Original projection of the Sierra Cove photograph. The origin of
    // Metal UV space is the upper left; the horizon falls at v = .453.
    inline float2 plateUV(float3 d) {
        float depth=max(.001f,-.999124f*d.z-.041837f*d.y);
        float altitude=.999124f*d.y-.041837f*d.z;
        return .5f+float2(.63199f*d.x,-1.12302f*altitude)/depth;
    }

    vertex SkyVertex skyVertex(uint id [[vertex_id]], constant Frame& f [[buffer(0)]]) {
        float2 xy=float2(id==1?3.f:-1.f,id==2?3.f:-1.f);
        float4 q=f.inverse*float4(xy,.7f,1.f);
        return {float4(xy,1.f,1.f),q.xyz/q.w-f.eyeTime.xyz};
    }
    fragment half4 skyPixel(SkyVertex in [[stage_in]],texture2d<half> plate [[texture(0)]]) {
        constexpr sampler linearUV(address::mirrored_repeat,filter::linear,mip_filter::linear);
        return half4(plate.sample(linearUV,plateUV(in.ray)).rgb,1.h);
    }

    vertex WaterVertex waterVertex(uint id [[vertex_id]],constant Frame& f [[buffer(0)]],
                                  const device float2* grid [[buffer(1)]],
                                  constant float4* impact [[buffer(2)]]) {
        float2 p=float2(grid[id].x,f.eyeTime.z-grid[id].y);
        float t=f.eyeTime.w;
        float2 a=float2(2.4f,1.1f), b=float2(-1.7f,3.2f), c=float2(6.5f,-3.3f);
        float2 phase=float2(dot(p,a),dot(p,b))-float2(2.1f,1.85f)*t;
        float sway=1.4f*p.y+t*.32f;
        float train=dot(p,c)-3.7f*t+.8f*sin(sway);
        float height=dot(sin(phase),float2(.011f,.007f))+.004f*sin(train);
        float2 gradient=cos(phase.x)*.011f*a+cos(phase.y)*.007f*b
                       +cos(train)*.004f*(c+float2(0,1.12f*cos(sway)));
        float crest=0;
        for(uint i=0;i<uint(f.options.x);++i) {
            float4 hit=impact[i];
            float2 delta=p-hit.xy;
            float sq=dot(delta,delta),outer=hit.z+.64f,inner=max(0.f,hit.z-.92f);
            if(sq>outer*outer || sq<inner*inner)continue;
            float r=sqrt(sq),q=r-hit.z;
            float attenuation=q<0.f?6.f:13.f;
            float packet=hit.w*exp(-q*q*attenuation);
            float angle=17.5f*q+hit.z*.53f;
            height-=packet*cos(angle);
            gradient+=delta*(packet*(17.5f*sin(angle)+2.f*q*attenuation*cos(angle))/max(.105f,r));
            crest+=packet*max(0.f,-cos(angle));
        }
        float3 world=float3(p.x,height,p.y);
        return {f.camera*float4(world,1.f),world,gradient,crest};
    }

    fragment half4 waterPixel(WaterVertex in [[stage_in]], constant Frame& f [[buffer(0)]],
                               texture2d<half> plate [[texture(0)]],texture2d<half> wind [[texture(1)]],
                               texture2d<half> mirror [[texture(2)]],texture2d<half> shade [[texture(3)]]) {
        constexpr sampler linearUV(address::mirrored_repeat,filter::linear,mip_filter::linear);
        constexpr sampler repeatUV(address::repeat,filter::linear);
        constexpr sampler clampUV(address::clamp_to_edge,filter::linear);
        float3 eye=f.eyeTime.xyz;
        float2 p=in.world.xz;
        float t=f.eyeTime.w;
        float distanceFade=smoothstep(3.f,26.f,-p.y);
        float fine=1.f-smoothstep(7.f,42.f,-p.y);
        float gust=.72f+.21f*sin(.83f*p.y+.41f*p.x-t*.49f)+.11f*cos(1.44f*p.x-.69f*p.y+t*.58f);
        float2 drift=.014f*sin(float2(.7f*p.y+t*.42f,.64f*p.x-t*.38f));
        float2 breeze=float2(wind.sample(repeatUV,p*.32f+drift-float2(.023f,.044f)*t).rg)-.5f;
        float2x2 crosswind=float2x2(float2(.82f,-.572f),float2(.572f,.82f));
        breeze+=.51f*transpose(crosswind)*(float2(wind.sample(repeatUV,crosswind*p*.71f+float2(.037f,-.054f)*t).rg)-.5f);
        float2 slope=in.gradient+gust*breeze;
        slope=slope/(1.f+.4f*length(slope));
        float3 normal=normalize(float3(-slope.x,1.f,-slope.y));
        float3 toEye=normalize(eye-in.world);
        float3 reference=float3(0,1.67f,max(6.35f,eye.z-.42f));
        float3 local=float3(p.x,0,p.y)-reference;
        float2 uv=plateUV(local);

        // Refract to the gravel shelf at the current angle, subtracting the
        // flat-surface offset already present in the original photograph.
        float shelf=smoothstep(1.98f,5.2f,abs(p.x-.38f*sin(p.y*.7f)));
        float depth=.143f-.027f*sin(.82f*p.x+.6f*p.y)-.014f*sin(2.1f*p.x-1.2f*p.y)
                   +shelf*(.55f+.24f*cos(p.y*1.4f));
        float3 ray=refract(-toEye,normal,1.f/1.333f);
        float3 flatRay=refract(normalize(local),float3(0,1,0),1.f/1.333f);
        float2 bed=p+(ray.xz/max(.28f,-ray.y)-flatRay.xz/(-flatRay.y))*depth;
        float2 entryUV=plateUV(float3(bed.x,0,bed.y)-reference);
        float2 driftUV=.002f*sin(float2(2.43f*p.y+1.32f*p.x-.87f*t,2.51f*p.x-1.75f*p.y+.83f*t));
        float offshore=smoothstep(2.f,12.f,-p.y);
        float2 waveUV=uv+normal.xz*float2(.014f,.009f);
        float2 detailUV=mix(entryUV+driftUV,waveUV,offshore);
        // Low frequencies hold the bed still; only the detailed highlights
        // move with the wave field. Match the far plate at the outer seam.
        float2 lookup=mix(uv,detailUV,fine);
        half3 ground=plate.sample(linearUV,uv,level(3.f)).rgb;
        half3 detail=plate.sample(linearUV,lookup).rgb-plate.sample(linearUV,lookup,level(3.f)).rgb;
        half3 through=max(half3(.0h),ground+detail);
        float clear=(1.f-offshore)*depth/max(.28f,-ray.y);
        half3 transmittance=half3(exp(-float3(.86f,.37f,.21f)*clear));
        through=through*transmittance+half3(.14h,.46h,.50h)*(1.h-transmittance);

        float2 shadowUV=(p+float2(16,24))/32.f;
        float ambient=float(shade.sample(clampUV,shadowUV).r);
        float2 pet=(p-f.shadow.xy)/max(.01f,f.shadow.z);
        ambient*=1.f-.39f*saturate(f.shadow.w)*exp(-dot(pet,pet)*1.7f);
        through*=half(ambient);

        float4 clip=f.camera*float4(p.x,0,p.y,1.f);
        float2 reflected=.5f+.5f*float2(clip.x,-clip.y)/clip.w;
        reflected+=normal.xz*float2(.036f,.054f);
        half4 reflection=mirror.sample(clampUV,reflected);
        float fresnel=.025f+.975f*powr(1.f-saturate(dot(toEye,normal)),5.f);
        half weight=half(f.options.y*(1.f-distanceFade)*min(.68f,fresnel));
        half3 color=mix(through,reflection.rgb,weight*reflection.a);
        // Narrow broken streak on facets facing the afternoon sun.
        float3 light=normalize(float3(.075f,.39f,-.92f));
        float3 h=normalize(toEye+light);
        float spec=powr(saturate(dot(normal,h)),205.f);
        color+=half3(1.h,.69h,.34h)*half((.48f*spec+.39f*spec*spec*spec)*fine*ambient);
        color+=half3(.89h,.97h,1.h)*half(min(.31f,in.crest*(3.8f+6.f*abs(breeze.y))));
        return half4(saturate(color),1.h);
    }
    """
}
