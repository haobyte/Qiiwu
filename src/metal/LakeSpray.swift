import MetalKit
import simd

// One 16-byte record per contact. Beads and the short-lived splash crown
// share one instanced draw. No simulation buffers or idle GPU work.
@MainActor
final class LakeSpray {
    private static let capacity = 20
    private let pipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private var bursts = [SIMD4<Float>]()
    var activeCount: Int { bursts.count }

    init(device: MTLDevice) throws {
        let source = try device.makeLibrary(source: Self.shader, options:nil)
        let config = MTLRenderPipelineDescriptor()
        config.vertexFunction = source.makeFunction(name:"sprayVertex")
        config.fragmentFunction = source.makeFunction(name:"sprayPixel")
        config.depthAttachmentPixelFormat = .depth32Float
        let target = config.colorAttachments[0]!
        target.pixelFormat = .bgra8Unorm
        target.isBlendingEnabled = true
        target.sourceRGBBlendFactor = .one
        target.sourceAlphaBlendFactor = .one
        target.destinationRGBBlendFactor = .oneMinusSourceAlpha
        target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor:config)
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .lessEqual
        d.isDepthWriteEnabled = false
        guard let state=device.makeDepthStencilState(descriptor:d) else {
            throw NSError(domain:"LakeSpray",code:1)
        }
        depth = state
        bursts.reserveCapacity(Self.capacity)
    }

    func reset() { bursts.removeAll(keepingCapacity:true) }

    func emit(x:Float, z:Float, strength:Float) {
        guard strength>0, strength.isFinite, x.isFinite, z.isFinite else { return }
        if bursts.count == Self.capacity { bursts.removeFirst() }
        bursts.append(SIMD4(x,z,min(1,strength),-1))
    }

    func draw(encoder:MTLRenderCommandEncoder, projection:simd_float4x4, dt:Float) {
        guard !bursts.isEmpty else { return }
        // Contacts are detected during this frame. Start just above the
        // surface even if the previous frame took an unusually long time.
        for i in bursts.indices {
            bursts[i].w = bursts[i].w < 0 ? 0.018 : bursts[i].w + max(0,dt)
        }
        bursts.removeAll { $0.w >= 0.57 }
        guard !bursts.isEmpty else { return }
        var matrix=projection
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setCullMode(.none)
        encoder.setVertexBytes(&matrix,length:MemoryLayout<simd_float4x4>.stride,index:0)
        bursts.withUnsafeBytes { bytes in
            encoder.setVertexBytes(bytes.baseAddress!,length:bytes.count,index:1)
        }
        encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,
                               instanceCount:bursts.count*56)
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct SprayPoint {
        float4 position [[position]];
        half2 uv;
        half opacity;
        half bead;
    };

    // Stable seed per contact location and droplet, independent of the
    // contact's position inside the compacted list.
    inline float noise1(uint n) {
        n ^= n >> 16; n *= 0x7feb352du;
        n ^= n >> 15; n *= 0x846ca68bu;
        n ^= n >> 16;
        return float(n >> 8)*(1.f/16777216.f);
    }
    vertex SprayPoint sprayVertex(uint vid [[vertex_id]], uint instance [[instance_id]],
                                  constant float4x4 &vp [[buffer(0)]],
                                  constant float4 *events [[buffer(1)]]) {
        float4 hit=events[instance/56u];
        float2 p=hit.xy;
        float force=hit.z,t=hit.w;
        uint seed=as_type<uint>(p.x)^as_type<uint>(p.y);
        uint part=instance%56u;
        float2 uv=float2(vid&1u,vid>>1);
        SprayPoint out;
        out.bead=part>=32u?1.h:0.h;
        float phase=noise1(seed)*6.2831853f;
        if(part<32u) {
            float age=saturate(t/(.14f+.15f*force));
            float a=float(part+uint(uv.x))*(6.2831853f/32.f);
            float teeth=.5f+.5f*sin(5*a+phase+.75f*sin(3*a-phase));
            float flare=teeth*teeth*teeth;
            float radius=(.025f+.125f*age+uv.y*(.032f+.072f*age))*(.73f+.72f*force);
            float height=(.035f+.16f*force)*sin(3.14159265f*age);
            float2 q=p+float2(cos(a),sin(a))*radius;
            out.position=vp*float4(q.x,uv.y*height*(.19f+flare)-.005f,q.y,1);
            out.uv=half2(teeth,uv.y);
            out.opacity=half((1.f-smoothstep(.48f,1.f,age))*(.47f+.38f*force));
        } else {
            float i=float(part-32u);
            uint k=seed+part*19u;
            float a=phase+2.399963f*i+.46f*noise1(k);
            float2 dir=float2(cos(a),sin(a));
            float vy=sqrt(19.62f*(.055f+.255f*force))*(i==0?1.f:.37f+.63f*noise1(k+1));
            float y=.014f+t*(vy-4.905f*t);
            float speed=(.28f+.61f*force)*(.46f+.94f*noise1(k+2));
            float2 q=p+dir*(.023f+t*speed);
            float r=(.006f+.012f*noise1(k+3))*(.74f+.68f*force);
            float2 local=uv*2.f-1.f;
            float3 offset=float3(local.x,local.y*(1.18f+.53f*abs(vy-9.81f*t)),0.f)*r;
            out.position=vp*float4(float3(q.x,y,q.y)+offset,1);
            out.uv=half2(local);
            out.opacity=half(smoothstep(0.f,.023f,y)*(.57f+.36f*force));
        }
        return out;
    }

    fragment half4 sprayPixel(SprayPoint p [[stage_in]]) {
        if(p.opacity<=.001h)discard_fragment();
        half shine,alpha;
        if(p.bead>.5h){
            half radius=dot(p.uv,p.uv);
            if(radius>1.h)discard_fragment();
            half2 delta=p.uv-half2(-.34h,.43h);
            shine=max(1.h-smoothstep(.015h,.31h,dot(delta,delta)),smoothstep(.15h,.97h,radius));
            alpha=(.39h+.61h*shine)*(1.h-smoothstep(.75h,1.h,radius));
        } else {
            half rim=smoothstep(.74h,.98h,p.uv.y);
            shine=.6h*rim+.36h*p.uv.x;
            alpha=smoothstep(.19h,.51h,p.uv.x)*(.11h+.66h*rim+.23h*p.uv.x);
        }
        half3 tint=mix(half3(.51h,.79h,.86h),half3(1.h,.99h,.94h),shine);
        half a=alpha*p.opacity;
        return half4(tint*a,a);
    }
    """
}
