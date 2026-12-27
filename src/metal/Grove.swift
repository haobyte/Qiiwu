import AppKit
import MetalKit
import ImageIO

struct GroveSpec {
    let perches:[CGPoint]
    let photo:Data?
}

// The static painting is generated once per screen geometry. Both the
// texture and the bird's flight path use the same normalized perch points.
@MainActor final class MetalGrove {
    private let spec:GroveSpec
    private let size:CGSize
    private let texture:MTLTexture
    private let pipeline:MTLRenderPipelineState
    private let depth:MTLDepthStencilState
    let painting:CGImage
    private var from=0,to=0
    private var elapsed:Float=0
    private(set) var fly:Float=0
    var destination:Int { to }

    init(device:MTLDevice,spec:GroveSpec,size:CGSize) throws {
        self.spec=spec
        self.size=size
        guard spec.perches.count>=2 else { throw PoseError.invalidRig }
        let k=min(1, sqrt(2_100_000/max(1,size.width*size.height)))
        let width=max(1,Int(size.width*k)),height=max(1,Int(size.height*k))
        guard let cg=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PoseError.invalidRig }
        if let data=spec.photo {
            let opt:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:max(width,height)*2,
                                     kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCache:false]
            guard let src=CGImageSourceCreateWithData(data as CFData,nil),
                  let image=CGImageSourceCreateThumbnailAtIndex(src,0,opt as CFDictionary) else { throw PoseError.invalidRig }
            let scale=max(CGFloat(width)/CGFloat(image.width),CGFloat(height)/CGFloat(image.height))
            let w=CGFloat(image.width)*scale,h=CGFloat(image.height)*scale
            cg.draw(image,in:CGRect(x:(CGFloat(width)-w)/2,y:(CGFloat(height)-h)/2,width:w,height:h))
        } else {
            Self.paint(cg,CGFloat(width),CGFloat(height),spec.perches)
        }
        guard let image=cg.makeImage() else { throw PoseError.invalidRig }
        painting=image
        texture=try MTKTextureLoader(device:device).newTexture(cgImage:image,options:[
            .origin:MTKTextureLoader.Origin.topLeft,.SRGB:false,.textureUsage:MTLTextureUsage.shaderRead.rawValue])
        let lib=try device.makeLibrary(source:"""
        #include <metal_stdlib>
        using namespace metal;
        struct Plain { float4 pos [[position]]; float2 uv; };
        vertex Plain groveVertex(uint i [[vertex_id]]) {
            float2 p=float2(i==1?3.f:-1.f,i==2?3.f:-1.f);
            return {float4(p,.9999,1),.5f+float2(.5,-.5)*p};
        }
        fragment half4 grovePixel(Plain in [[stage_in]],texture2d<half> image [[texture(0)]]) {
            constexpr sampler s(address::clamp_to_edge,filter::linear);
            return half4(image.sample(s,in.uv).rgb,1.h);
        }
        """,options:nil)
        let desc=MTLRenderPipelineDescriptor()
        desc.vertexFunction=lib.makeFunction(name:"groveVertex")
        desc.fragmentFunction=lib.makeFunction(name:"grovePixel")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.depthAttachmentPixelFormat = .depth32Float
        pipeline=try device.makeRenderPipelineState(descriptor:desc)
        let state=MTLDepthStencilDescriptor()
        state.depthCompareFunction = .always
        guard let depth=device.makeDepthStencilState(descriptor:state) else { throw PoseError.invalidRig }
        self.depth=depth
    }

    private static func paint(_ c:CGContext,_ w:CGFloat,_ h:CGFloat,_ points:[CGPoint]) {
        c.translateBy(x:0,y:h)
        c.scaleBy(x:1,y:-1)
        var seed:UInt32=751
        func rnd()->CGFloat {
            seed=seed &* 1664525 &+ 1013904223
            return CGFloat(seed)/4294967296
        }
        func color(_ v:Int,_ a:CGFloat=1)->CGColor {
            CGColor(red:CGFloat(v>>16)/255,green:CGFloat((v>>8)&255)/255,blue:CGFloat(v&255)/255,alpha:a)
        }
        func wash(_ colors:[CGColor],_ y:CGFloat,_ end:CGFloat) {
            if let g=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:colors as CFArray,locations:nil){
                c.drawLinearGradient(g,start:CGPoint(x:0,y:y),end:CGPoint(x:0,y:end),options:[])
            }
        }
        wash([color(0x83b9ba),color(0xffe4b2),color(0xf5bf90),color(0x678f84)],0,h)
        c.setFillColor(color(0xfff6cd))
        c.fillEllipse(in:CGRect(x:w*0.43-h*0.103,y:h*0.217,width:h*0.206,height:h*0.206))
        for (layer,ink) in [0xc2bca2,0x9cae9d,0x749e94,0x4d8381,0x316162,0x194447].enumerated() {
            let j=CGFloat(layer)
            c.beginPath();c.move(to:CGPoint(x:0,y:h))
            var drift:CGFloat=0
            for x in stride(from:CGFloat(0),through:w+3,by:2) {
                let u=x/w
                drift=0.962*drift+(rnd()-0.5)*0.007
                let ridge=0.44+j*0.105+sin(u*8+j*2)*0.072+sin(u*17+j)*0.039
                let y=h*(ridge+drift)
                c.addLine(to:CGPoint(x:x,y:y))
                if j>1 && rnd()<0.38 {
                    let r=h*(0.006+rnd()*0.009)*j
                    c.addLine(to:CGPoint(x:x+r*0.17,y:y-r))
                    c.addLine(to:CGPoint(x:x+r*0.31,y:y))
                }
            }
            c.addLine(to:CGPoint(x:w,y:h));c.closePath()
            c.setFillColor(color(ink));c.fillPath()
            wash([color(0xffedcb,0),color(0xffedcb,0.49)],h*(0.38+j*0.105),h*(0.56+j*0.105))
        }
        let scale=min(w,h)/750
        for p in points {
            c.saveGState()
            c.translateBy(x:p.x*w,y:p.y*h)
            c.scaleBy(x:p.x<0.5 ? -scale : scale,y:scale)
            let end=w*min(p.x,1-p.x)/scale+48
            c.setFillColor(color(0x2b3538))
            c.move(to:CGPoint(x:-50,y:6))
            c.addCurve(to:CGPoint(x:end,y:75),control1:CGPoint(x:38,y:-12),control2:CGPoint(x:end*0.64,y:54))
            c.addLine(to:CGPoint(x:end,y:122))
            c.addCurve(to:CGPoint(x:-50,y:11),control1:CGPoint(x:end*0.72,y:86),control2:CGPoint(x:72,y:0))
            c.fillPath()
            for i in 0..<9 {
                let x=126+rnd()*max(0,end-126),y=8+88*pow(x/end,1.6)
                let dy:CGFloat=(i%2==0 ? -1:1)*(30+rnd()*100)
                c.setStrokeColor(color(0x313f40));c.setLineWidth(3)
                c.move(to:CGPoint(x:x,y:y));c.addQuadCurve(to:CGPoint(x:x-70,y:y+dy),control:CGPoint(x:x-12,y:y+dy*0.68));c.strokePath()
                for _ in 0..<42 {
                    let angle=rnd()*2*CGFloat.pi,r=sqrt(rnd())*62
                    c.saveGState()
                    c.translateBy(x:x-68+cos(angle)*r,y:y+dy+sin(angle)*r*0.49)
                    c.rotate(by:angle*0.6)
                    c.setFillColor(color([0x123a3e,0x276057,0x397360,0x678c67,0xa8ad63][Int(rnd()*5)]))
                    c.fillEllipse(in:CGRect(x:-10,y:-3.8,width:20,height:7.6));c.restoreGState()
                }
            }
            c.restoreGState()
        }
    }

    func draw(_ encoder:MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setFragmentTexture(texture,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
    }

    func click(_ p:CGPoint) {
        guard elapsed>=1.65 || from==to else { return }
        func distance(_ i:Int)->CGFloat {
            let point=spec.perches[i]
            return hypot((p.x-point.x)*size.width,(1-p.y-point.y)*size.height)
        }
        if let next=spec.perches.indices.filter({ $0 != to }).min(by:{distance($0)<distance($1)}) {
            from=to; to=next; elapsed=0
        }
    }

    func advance(_ dt:Double)->PatrolPose {
        elapsed+=Float(dt)
        if elapsed>7 { from=to;to=(to+1)%spec.perches.count;elapsed=0 }
        let t=min(1,elapsed/1.65),u=t*t*(3-2*t)
        let arc:Float=from==to ? 0 : max(0,sin(.pi*u))
        let a=spec.perches[from],b=spec.perches[to]
        let w=Float(size.width),h=Float(size.height)
        fly=min(1,3*arc)
        let scale=min(w,h)*(0.193+0.09*arc)
        let x=Float(a.x)+Float(b.x-a.x)*u,y=Float(a.y)+Float(b.y-a.y)*u
        let right = a==b ? b.x<0.5 : b.x>=a.x
        return PatrolPose(x:x*w,y:y*h-arc*h*0.19-scale*0.282+h*0.006,size:scale,
                          yaw:right ? -0.34 : -.pi+0.34,roll:0,steps:elapsed,
                          walk:0,look:sin(elapsed*2.4)*0.68,zone:"grove")
    }
}
