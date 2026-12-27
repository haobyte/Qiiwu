import MetalKit
import simd

// The ink, electric fronts, hot gas, sparks and fracture facets are instanced
// quads. No overlay window or screen-sized effect texture is retained.
@MainActor
final class BattleFX {
    typealias Point=SIMD2<Float>
    typealias RGB=SIMD3<Float>
    private enum Failure:Error { case unavailable }
    private struct Sprite {
        var box:SIMD4<Float>
        var color:SIMD4<Float>
        var rotation:SIMD4<Float>
        var control:SIMD4<Float>
    }
    private let single,multi,shieldSingle,shieldMulti:MTLRenderPipelineState
    private let noDepth,shieldDepth:MTLDepthStencilState
    private let fallback:BattleShield
    let white:MTLTexture
    var shield:BattleShield?
    var screen=Point.zero,unit:Float=1
    private var batch=[Sprite]()
    let ice=RGB(0.71,0.98,1),blue=RGB(0.12,0.63,1),aqua=RGB(0.22,1,0.87)
    let amber=RGB(1,0.65,0.23),gold=RGB(1,0.87,0.57),red=RGB(1,0.13,0.29)
    let ink=RGB(0.02,0.08,0.14)

    init(device:MTLDevice,desktopSamples:Int) throws {
        let library=try device.makeLibrary(source:Self.shader+BattleShield.shader,options:nil)
        func pipeline(_ shield:Bool,_ samples:Int) throws -> MTLRenderPipelineState {
            let desc=MTLRenderPipelineDescriptor()
            desc.rasterSampleCount=samples
            desc.vertexFunction=library.makeFunction(name:shield ? "shieldVertex":"fxVertex")
            desc.fragmentFunction=library.makeFunction(name:shield ? "shieldPixel":"fxPixel")
            desc.depthAttachmentPixelFormat = .depth32Float
            let color=desc.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled=true
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor:desc)
        }
        single=try pipeline(false,1)
        multi=try pipeline(false,desktopSamples)
        shieldSingle=try pipeline(true,1)
        shieldMulti=try pipeline(true,desktopSamples)
        let desc=MTLDepthStencilDescriptor()
        desc.depthCompareFunction = .always
        desc.isDepthWriteEnabled=false
        guard let none=device.makeDepthStencilState(descriptor:desc) else { throw Failure.unavailable }
        noDepth=none
        desc.depthCompareFunction = .lessEqual
        desc.isDepthWriteEnabled=true
        guard let z=device.makeDepthStencilState(descriptor:desc) else { throw Failure.unavailable }
        shieldDepth=z
        let td=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:1,height:1,mipmapped:false)
        td.storageMode = .shared
        guard let tex=device.makeTexture(descriptor:td) else { throw Failure.unavailable }
        var pixel:UInt32=0xffffffff
        tex.replace(region:MTLRegionMake2D(0,0,1,1),mipmapLevel:0,withBytes:&pixel,bytesPerRow:4)
        white=tex
        fallback=try BattleShield(device:device,bytes:nil)
    }

    func draw(_ encoder:MTLRenderCommandEncoder,_ f:BattleFrame,samples:Int) {
        screen=Point(Float(f.screen.width),Float(f.screen.height))
        guard screen.min()>0,!f.finished else { return }
        unit=screen.min()/720
        if f.kind == .bird {
            if f.glassAge>=0 { glass(point(f.target),age:f.glassAge,bird:true) }
        } else {
            let eye=point(f.eye)
            let pose=BattleShield.Pose(f)
            source(f,eye:eye)
            if f.shield>0, f.hand != nil {
                glow(pose.center,pose.radius*1.5,blue,0.5*f.shield)
                flush(encoder,samples)
                encoder.setRenderPipelineState(samples==1 ? shieldSingle:shieldMulti)
                encoder.setDepthStencilState(shieldDepth)
                (shield ?? fallback).draw(encoder,pose:pose,screen:screen,white:white)
            }
            if f.direction.direct || f.diverted { parry(f,eye:eye,pose:pose) }
            else if f.kind != .aim && f.beam && f.age>=0 && f.age<0.25 {
                let rush=ease(f.age/0.24)
                let center=eye+(screen*0.5-eye)*rush
                let r=unit*22+simd_length(screen)*rush
                glow(center,r,blue,0.94)
                ring(center,r*0.62,ice,1-rush,4,phase:f.age)
                sparks(center,time:f.age,count:16,spread:0.7*r,life:0.25,color:ice)
            }
            if f.glassAge>=0 { glass(screen*0.5,age:f.glassAge,bird:false) }
            if f.white>0 { sprite(screen*0.5,screen*0.5,.one,f.white,0) }
        }
        flush(encoder,samples)
    }

    private func flush(_ e:MTLRenderCommandEncoder,_ samples:Int) {
        guard !batch.isEmpty else { return }
        var viewport=screen
        e.setCullMode(.none)
        e.setRenderPipelineState(samples==1 ? single:multi)
        e.setDepthStencilState(noDepth)
        e.setVertexBytes(&viewport,length:MemoryLayout<Point>.stride,index:1)
        let stride=MemoryLayout<Sprite>.stride
        batch.withUnsafeBytes { raw in
            var offset=0
            while offset<raw.count {
                let size=min(raw.count-offset,4096/stride*stride)
                e.setVertexBytes(raw.baseAddress!.advanced(by:offset),length:size,index:0)
                e.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:size/stride)
                offset+=size
            }
        }
        batch.removeAll(keepingCapacity:true)
    }

    func point(_ p:CGPoint)->Point { Point(Float(p.x),Float(p.y)) }
    func axis(_ a:Float)->Point { Point(cos(a),sin(a)) }
    func ease(_ x:Float)->Float { let u=min(1,max(0,x));return u*u*(3-2*u) }
    func frac(_ x:Float)->Float { x-floor(x) }
    func seed(_ i:Int)->Float { Float((UInt32(truncatingIfNeeded:i) &* 2654435761) >> 8)/16777216 }
    func sprite(_ center:Point,_ radii:Point,_ rgb:RGB,_ alpha:Float,_ style:Float,
                angle:Float=0,control:SIMD4<Float> = .zero) {
        let r=radii.x+radii.y
        guard alpha>0.002,r>0,center.x+r>0,center.y+r>0,center.x-r<screen.x,center.y-r<screen.y else { return }
        batch.append(Sprite(box:SIMD4(center.x,center.y,radii.x,radii.y),
                            color:SIMD4(rgb,min(1,alpha)),rotation:SIMD4(cos(angle),sin(angle),style,0),control:control))
    }
    func glow(_ p:Point,_ radius:Float,_ color:RGB,_ alpha:Float) {
        sprite(p,Point(repeating:radius),color,alpha,1)
    }
    func facet(_ a:Point,_ b:Point,_ c:Point,_ color:RGB,_ alpha:Float) {
        guard alpha>0.002 else { return }
        let ab=b-a,ac=c-a
        batch.append(Sprite(box:SIMD4(a.x,a.y,ab.x,ab.y),color:SIMD4(color,alpha),
                            rotation:SIMD4(1,0,9,0),control:SIMD4(ac.x,ac.y,0,0)))
    }
    func line(_ a:Point,_ b:Point,_ color:RGB,_ width:Float,_ alpha:Float,beam:Bool=false) {
        let d=b-a,dist=simd_length(d)
        guard dist>0.25 else { return }
        let half=max(0.55,width*unit*0.5)
        sprite((a+b)*0.5,Point(dist*0.5,half),color,alpha,beam ? 3:2,angle:atan2(d.y,d.x))
    }
    func ring(_ p:Point,_ radius:Float,_ color:RGB,_ alpha:Float,_ width:Float,
              phase:Float?=nil,angle:Float=0,ratio:Float=1) {
        let r=radius*1.16
        guard r>1 else { return }
        let spec=SIMD4<Float>(width*unit/r,phase ?? 0,phase==nil ? 0:1,0)
        sprite(p,Point(r*ratio,r),color,alpha,4,angle:angle,control:spec)
    }
    func sparks(_ p:Point,time t:Float,count:Int,spread:Float,life:Float,color:RGB) {
        guard t>=0,t<life else { return }
        let u=t/life,progress=1-exp(-2.85*u)
        for i in 0..<count {
            let v=axis(Float(i)*2.39996)*(spread*(0.22+0.94*seed(i+33)))
            let origin=p+Point(0,u*u*spread*0.37)
            let start=origin+v*(progress*(0.78+u*0.19))
            let end=origin+v*progress
            line(start,end,i%5==0 ? amber:color,1+2*seed(i*3),1-ease(u))
        }
    }

    private static let shader="""
    #include <metal_stdlib>
    using namespace metal;
    struct Sprite { float4 box,color,rotation,control; };
    struct FXVarying {
        float4 pos [[position]];
        float2 local;
        half4 color;
        float4 control;
        float mode [[flat]];
    };
    vertex FXVarying fxVertex(uint i [[vertex_id]],uint index [[instance_id]],
                              constant Sprite* sprites [[buffer(0)]],constant float2& screen [[buffer(1)]]) {
        const Sprite v=sprites[index];
        float2 st=float2(i&1,(i>>1)&1)*2.-1.,q=st*v.box.zw;
        float2 pixel=v.box.xy+float2x2(v.rotation.xy,float2(-v.rotation.y,v.rotation.x))*q;
        if(v.rotation.z==9.)pixel=v.box.xy+v.box.zw*(st.x*.5+.5)+v.control.xy*(st.y*.5+.5);
        float2 clip=pixel/screen*float2(2,-2)+float2(-1,1);
        return {float4(clip,0,1),st,half4(v.color),v.control,v.rotation.z};
    }
    inline float hash21(float2 p){
        float3 q=fract(p.xyx*float3(.1031,.1030,.0973));
        q+=dot(q,q.yzx+33.33);
        return fract((q.x+q.y)*q.z);
    }
    inline float cloudNoise(float2 p){
        float2 o=floor(p),u=fract(p);
        u=u*u*(3.-2.*u);
        return mix(mix(hash21(o),hash21(o+float2(1,0)),u.x),
                   mix(hash21(o+float2(0,1)),hash21(o+1.),u.x),u.y);
    }
    fragment half4 fxPixel(FXVarying in [[stage_in]]){
        float2 q=in.local;
        float r=length(q),a=1.;
        float3 c=float3(in.color.rgb);
        const int style=int(in.mode);
        if(style==1){
            a=powr(saturate(1.-r),1.72);
            c=mix(c,float3(1),.7*exp(-r*11.));
        }else if(style==2){
            a=1.-smoothstep(.43,1.,abs(q.y));
        }else if(style==3){
            float d=abs(q.y);
            a=exp(-d*d*4.3)*smoothstep(-1.,-.93,q.x);
            c=mix(c,float3(.96,1.,1.),exp(-d*d*52.));
        }else if(style==4){
            float phi=atan2(q.y,q.x);
            float pulse=in.control.y;
            float drift=in.control.z*(.021*sin(7.*phi-6.*pulse)+.012*sin(13.*phi+7.*pulse));
            float d=abs(r-.86207-drift);
            float w=max(.55*in.control.x,.66*fwidth(r));
            a=1.-smoothstep(w*.31,w*1.42,d);
            a+=in.control.z*.5*exp(-d*24.);
            c=mix(c,float3(.95,1,1),in.control.z*exp(-d/max(w,.001)));
        }else if(style==5){
            // Hot turbulent core and an outer cooling layer, both in motion.
            float2 p=q*2.3+float2(in.control.x,in.control.y);
            float noise=.55*cloudNoise(p)+.3*cloudNoise(p*2.1)+.15*cloudNoise(p*5.7);
            float fuel=saturate(1.28-r*1.21+.82*(noise-.52));
            a=smoothstep(.1,.53,fuel)*(1.-smoothstep(.78,1.,r));
            c=mix(c,float3(1,.53,.045),smoothstep(.18,.54,fuel));
            c=mix(c,float3(1,.97,.74),smoothstep(.51,.98,fuel));
        }else if(style==6){
            float2 p=q*2.7+in.control.xy;
            float fog=.48*cloudNoise(p)+.32*cloudNoise(p*2.23)+.2*cloudNoise(p*4.3);
            a=(1.-smoothstep(.18,.96,r+(.48-fog)*.84))*(.44+.75*fog);
            c*=.57+.85*fog-.21*q.y;
        }else if(style==7){
            float edge=q.x*.5+.5-abs(q.y);
            a=smoothstep(0.,.07,edge);
            c+=.28*step(edge,.12);
        }else if(style==8){
            a=1.-smoothstep(.77,1.,r);
            c=mix(c,float3(1),exp(-length(q+float2(.2,.45))*4.5));
        }else if(style==9){
            if(q.x+q.y>0.) discard_fragment();
            float rim=min(min(q.x+1.,q.y+1.),-q.x-q.y);
            c*=.78-.24*q.y;
            a=.26+.74*(1.-smoothstep(.0,.12,rim));
        }else if(style==10){
            // A wet sheet curves and tapers toward its crest. Broken caustics
            // run up its lit side while the thin backlit side turns to mist.
            float u=.5-.5*q.y,t=in.control.x,seed=in.control.y;
            float fold=sin(16.*u+seed-12.*t)+.5*sin(31.*u+15.*t+seed*1.3);
            float width=in.control.w*(.69-.49*u+.11*fold);
            float x=q.x-in.control.z*(2.*u*(.52+.48*u)-1.)+.14*width*fold;
            float d=x/max(.001,width),ripple=cloudNoise(float2(6.*d,8.*u-t*3.+seed));
            float flow=.86+.14*fold;
            float edge=1.-smoothstep(.59,1.,abs(d)*flow);
            float light=exp(-abs(d-.58)*7.);
            a=edge*smoothstep(.0,.16,u)*(1.-smoothstep(.87,1.,u));
            c=mix(float3(.04,.36,.49),float3(.47,.87,.93),saturate(u+.28*ripple-.13));
            c+=.39*light+.36*smoothstep(.56,.9,u+.1*fold)+.08*ripple;
            c=saturate(c);
        }
        a=saturate(a*float(in.color.a));
        return half4(half3(c*a),half(a));
    }

    """
}
