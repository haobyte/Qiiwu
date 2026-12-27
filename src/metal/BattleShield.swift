import MetalKit
import simd

/// All shields use the same off-axis view. A flat replacement is a textured
/// plane; the fallback has a convex, bevelled silhouette in the fragment stage.
@MainActor
final class BattleShield {
    enum Failure:Error { case invalidImage, invalidMesh, allocation }
    struct Vertex {
        var position,normal:SIMD3<Float>
        var uv:SIMD2<Float>
    }
    struct Surface {
        var first,count:Int
        var tint:SIMD4<Float>
        var texture:MTLTexture?
        var twoSided:Bool
    }
    let vertices,indices:MTLBuffer
    let surfaces:[Surface]
    let kind:Float
    let triangleCount:Int

    init(device:MTLDevice,bytes:Data?) throws {
        let loader=MTKTextureLoader(device:device)
        var cache=[Data:MTLTexture]()
        func image(_ bytes:Data) throws -> MTLTexture {
            if let old=cache[bytes] { return old }
            guard bytes.count<=16*1024*1024,
                  let source=CGImageSourceCreateWithData(bytes as CFData,nil),
                  let info=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
                  let w=info[kCGImagePropertyPixelWidth] as? Int,let h=info[kCGImagePropertyPixelHeight] as? Int,
                  (1...8192).contains(w),(1...8192).contains(h),w*h<=4096*4096 else { throw Failure.invalidImage }
            let options:[MTKTextureLoader.Option:Any]=[.origin:MTKTextureLoader.Origin.topLeft,.SRGB:true,
                .textureUsage:MTLTextureUsage.shaderRead.rawValue,.textureStorageMode:MTLStorageMode.private.rawValue,
                .generateMipmaps:true]
            let tex:MTLTexture
            if let decoded=try? loader.newTexture(data:bytes,options:options) { tex=decoded }
            else if let cg=CGImageSourceCreateImageAtIndex(source,0,nil) {
                tex=try loader.newTexture(cgImage:cg,options:options)
            } else { throw Failure.invalidImage }
            cache[bytes]=tex
            return tex
        }
        var v=[Vertex](), ids=[UInt32](), parts=[Surface]()
        if let bytes,bytes.starts(with:[0x67,0x6c,0x54,0x46]) {
            kind=2
            let mesh=try MetalAsset.shield(bytes)
            guard !mesh.positions.isEmpty,mesh.positions.count==mesh.normals.count,
                  mesh.positions.count==mesh.uv.count,mesh.indices.allSatisfy({Int($0)<mesh.positions.count})
            else { throw Failure.invalidMesh }
            v.reserveCapacity(mesh.positions.count)
            for i in mesh.positions.indices {
                v.append(Vertex(position:mesh.positions[i],normal:mesh.normals[i],uv:mesh.uv[i]))
            }
            ids=mesh.indices
            for part in mesh.parts {
                guard part.firstIndex>=0,part.firstIndex<=ids.count,part.indexCount>0,
                      part.indexCount<=ids.count-part.firstIndex else { throw Failure.invalidMesh }
                parts.append(Surface(first:part.firstIndex,count:part.indexCount,tint:part.color,
                                     texture:try part.image.map(image),twoSided:part.doubleSided))
            }
        } else {
            kind=bytes==nil ? 0:1
            let tex=try bytes.map(image)
            let aspect=Float(tex?.width ?? 1)/Float(tex?.height ?? 1)
            for uv:SIMD2<Float> in [[0,0],[0,1],[1,0],[1,1]] {
                let position=SIMD3((uv.x-0.5)*min(aspect,1),(0.5-uv.y)*min(1/aspect,1),0)
                v.append(Vertex(position:position,normal:SIMD3(0,0,1),uv:uv))
            }
            ids=[0,1,2,2,1,3]
            parts.append(Surface(first:0,count:6,tint:.one,texture:tex,twoSided:true))
        }
        guard !parts.isEmpty,!ids.isEmpty,
              let vb=v.withUnsafeBytes({device.makeBuffer(bytes:$0.baseAddress!,length:$0.count)}),
              let ib=ids.withUnsafeBytes({device.makeBuffer(bytes:$0.baseAddress!,length:$0.count)})
        else { throw Failure.allocation }
        vertices=vb;indices=ib;surfaces=parts
        triangleCount=ids.count/3
    }

    struct Pose {
        var center:SIMD2<Float>
        var radius,impact,flash,opacity,yaw,pitch,tilt,kick:Float
        init(_ f:BattleFrame) {
            func ease(_ x:Float) -> Float { let u=min(1,max(0,x));return u*u*(3-2*u) }
            let size=SIMD2<Float>(Float(f.screen.width),Float(f.screen.height))
            let middle=size*0.5
            let hand=f.hand.map{SIMD2<Float>(Float($0.x),Float($0.y))} ?? middle
            let relative=hand/size-0.5
            let base=size.min()*(110/720)
            let cover=ease((f.age+0.08)/0.34)
            let pinned=simd_clamp(hand,SIMD2(repeating:base*1.32),size-base*1.32)
            center=pinned+(middle-pinned)*cover
            radius=base*(1+1.36*cover)
            impact=f.age-0.30
            flash=impact<0 ? 0:exp(-impact*6)
            kick=impact<=0 ? 0:sin(impact*31)*exp(-impact*8.5)
            opacity=impact<0 ? f.shield:ease(f.shield*2)
            let face=1-ease((f.age+0.15)/0.38)
            let redirect=ease((f.age+0.23)/0.45)
            let side:Float=f.direction == .left ? -0.46:f.direction == .right ? 0.46:0
            yaw=max(-0.72,min(0.72,-relative.x*2.25))*face+side*redirect
            pitch=(0.18+relative.y*0.6)*face+0.20*kick+(f.direction == .down ? 0.48:0)*redirect
            tilt=relative.x*0.16*(1-cover)-0.07*kick
        }
    }

    private struct Frame {
        var rotation:simd_float4x4
        var layout,view,tint:SIMD4<Float>
    }
    func draw(_ encoder:MTLRenderCommandEncoder,pose:Pose,screen:SIMD2<Float>,white:MTLTexture) {
        let turn=simd_quatf(angle:pose.yaw,axis:SIMD3(0,1,0))
        let lean=simd_quatf(angle:pose.pitch,axis:SIMD3(1,0,0))
        let roll=simd_quatf(angle:-pose.tilt,axis:SIMD3(0,0,1))
        let span=pose.radius*2.05*(0.35+0.65*pose.opacity)
        var frame=Frame(rotation:simd_float4x4(turn*lean*roll),
                        layout:SIMD4(pose.center.x,pose.center.y,span,pose.kick),
                        view:SIMD4(screen.x,screen.y,pose.flash,kind),tint:.one)
        encoder.setVertexBuffer(vertices,offset:0,index:0)
        encoder.setVertexBytes(&frame,length:MemoryLayout<Frame>.stride,index:1)
        encoder.setFrontFacing(.counterClockwise)
        for part in surfaces {
            frame.tint=part.tint;frame.tint.w*=pose.opacity
            encoder.setFragmentBytes(&frame,length:MemoryLayout<Frame>.stride,index:0)
            encoder.setFragmentTexture(part.texture ?? white,index:0)
            encoder.setCullMode(part.twoSided ? .none:.back)
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:part.count,indexType:.uint32,
                                          indexBuffer:indices,indexBufferOffset:part.first*4)
        }
        encoder.setCullMode(.none)
    }

    static let shader="""
    struct ShieldVertex { float3 position,normal;float2 uv; };
    struct ShieldFrame { float4x4 rotation;float4 layout,view,tint; };
    struct ShieldPixel { float4 pos [[position]];float3 n; float2 uv; };
    vertex ShieldPixel shieldVertex(uint i [[vertex_id]],device const ShieldVertex* v [[buffer(0)]],
                                   constant ShieldFrame &f [[buffer(1)]]) {
        float3 p=(f.rotation*float4(v[i].position,1)).xyz;
        float3 n=(f.rotation*float4(v[i].normal,0)).xyz;
        float z=p.z*f.layout.z*1.8344/f.view.y-.62*f.layout.w;
        float d=max(.15,1.-z/3.);
        float2 ndc=(f.layout.xy/f.view.xy-.5)*float2(2,-2);
        // A reserved depth range keeps near guard geometry over the lake
        // and the actor without clearing the existing depth attachment.
        float4 clip=float4(ndc*d+p.xy*2.*f.layout.z/f.view.xy,.012*d*d,d);
        return {clip,n,v[i].uv};
    }
    fragment half4 shieldPixel(ShieldPixel in [[stage_in]],constant ShieldFrame &f [[buffer(0)]],
                              texture2d<half> tex [[texture(0)]]) {
        constexpr sampler smp(address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
        half4 paint=tex.sample(smp,in.uv)*half4(f.tint);
        float3 n=normalize(in.n);
        if(f.view.w<.5){
            float2 p=2.*in.uv-1.;
            float span=.87-.11*p.y-.58*powr(max(0.,p.y),1.55);
            float rim=min(span-abs(p.x),min(p.y+.96-.38*abs(p.x),.97-p.y-.51*abs(p.x)));
            if(rim<0.)discard_fragment();
            float r=length(p);
            float metal=1.-smoothstep(.10,.12,rim);
            metal=max(metal,1.-smoothstep(.015,.022,abs(r-.39)));
            float star=abs(cos(atan2(p.y,p.x)*4.));
            metal=max(metal,1.-smoothstep(.05,.08,r-star*.2));
            float groove=.75+.25*cos(rim*180.);
            float3 blue=float3(.012,.095,.177)*(.8+.20*cos(p.x*31.+p.y*1.8));
            paint.rgb=half3(mix(blue,float3(.49,.64,.74)*groove,metal));
            n=normalize(n+float3(.49*p.x,-.49*p.y,0.));
        }
        if(paint.a<.01h)discard_fragment();
        float diffuse=saturate(dot(n,normalize(float3(-.5,.66,.82))));
        float glint=powr(saturate(dot(n,normalize(float3(-.21,.31,1)))),65.);
        float3 c=float3(paint.rgb)*(.66+.63*diffuse)+.21*glint;
        c+=float3(.06,.52,.84)*(f.view.z*.65+.27*powr(1.-saturate(abs(n.z)),2.));
        c=saturate(c*(1.06/(1.+.28*c)));
        half3 srgb=half3(select(12.92*c,1.055*powr(c,float3(1./2.4))-.055,c>.0031308));
        return half4(srgb*paint.a,paint.a);
    }
    """
}
