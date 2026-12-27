import Foundation
import CoreGraphics
import ImageIO
import simd

/// The public build creates its own articulated models. Each part shares
/// one small colour strip, one vertex stream and the same animated palette
/// used for local textured skins. All coordinates are in the bind pose.
private struct PetBuilder {
    typealias V=SIMD3<Float>
    private var positions=[V](), normals=[V](), uv=[SIMD2<Float>]()
    private var joints=[SIMD4<UInt16>](), indices=[UInt32]()
    private var names=[String](), parents=[Int](), origins=[V]()
    private let colors:[Int]

    init(_ colors:[Int]) { self.colors=colors }

    @discardableResult mutating func joint(_ name:String, _ parent:Int, _ point:V) -> Int {
        names.append(name); parents.append(parent); origins.append(point)
        return names.count-1
    }

    mutating func shape(_ node:Int, _ swatch:Int, _ center:V, _ radii:V,
                        angle:Float=0, tip:Bool=false, axis:V=V(0,1,0)) {
        let turn=simd_quatf(angle:angle,axis:V(0,0,1))*simd_quatf(from:V(0,1,0),to:simd_normalize(axis))
        let start=UInt32(positions.count), sides=16, rings=tip ? 3:10
        let coord=SIMD2((Float(swatch)+0.5)/Float(colors.count),Float(0.5))
        for j in 0...rings {
            let u=Float(j)/Float(rings),lat=(u-0.5)*Float.pi
            let r=tip ? (j == 0 ? 0 : Float(rings-j)/Float(rings-1)) : cos(lat)
            let y=tip ? max(-1,Float(j-1)-1):sin(lat)
            for i in 0..<sides {
                let a=Float(i)*2 * .pi/Float(sides)
                let point=V(r*cos(a),y,r*sin(a))
                let normal=tip ? (j == 0 ? V(0,-1,0):V(cos(a),0.5,sin(a))) : point
                positions.append(center+turn.act(point*radii))
                normals.append(turn.act(simd_normalize(normal/radii)))
                joints.append(SIMD4(repeating:UInt16(node)));uv.append(coord)
                if j<rings {
                    let b=start+UInt32(j*sides+i), c=start+UInt32(j*sides+(i+1)%sides)
                    let k=UInt32(sides)
                    indices += [b,b+k,c,c,b+k,c+k]
                }
            }
        }
    }

    mutating func link(_ joint:Int, _ color:Int, _ a:V, _ b:V, _ radius:Float) {
        shape(joint,color,(a+b)*0.5,V(radius,simd_length(b-a)*0.5+radius*0.44,radius),axis:b-a)
    }

    private func palette() throws -> Data {
        var bytes=[UInt8]()
        for color in colors {
            let rgba=[UInt8((color>>16)&255),UInt8((color>>8)&255),UInt8(color&255),255]
            for _ in 0..<8 {bytes+=rgba}
        }
        let output=NSMutableData()
        guard let space=CGColorSpace(name:CGColorSpace.sRGB), let provider=CGDataProvider(data:Data(bytes) as CFData),
              let image=CGImage(width:colors.count*8,height:1,bitsPerComponent:8,bitsPerPixel:32,
                                bytesPerRow:bytes.count,space:space,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue),
                                provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent),
              let writer=CGImageDestinationCreateWithData(output,"public.png" as CFString,1,nil)
        else {throw MetalAssetError.texture}
        CGImageDestinationAddImage(writer,image,nil)
        guard CGImageDestinationFinalize(writer) else {throw MetalAssetError.texture}
        return output as Data
    }

    func finish(_ name:String,driver:String) throws -> MetalAsset {
        let image=try palette()
        let part=MetalPart(firstIndex:0,indexCount:indices.count,image:image,color:.one,doubleSided:false)
        let mesh=MetalMesh(positions:positions,normals:normals,uv:uv,joints:joints,
                           weights:Array(repeating:SIMD4(1,0,0,0),count:positions.count),
                           indices:indices,image:image,parts:[part])
        let offsets=names.indices.map { i in parents[i]<0 ? origins[i]:origins[i]-origins[parents[i]] }
        let inverse=origins.map { point -> simd_float4x4 in
            var m=matrix_identity_float4x4
            m.columns.3=SIMD4(-point,1)
            return m
        }
        let skeleton=MetalSkeleton(names:names,parents:parents,translations:offsets,
            rotations:Array(repeating:simd_quatf(real:1,imag:.zero),count:names.count),
            scales:Array(repeating:.one,count:names.count),jointNodes:Array(names.indices),inverseBind:inverse)
        return MetalAsset(mesh:mesh,skeleton:skeleton,rig:nil,name:name,driver:driver)
    }
}

extension MetalAsset {
    static func builtinCat(name:String="橘猫") throws -> MetalAsset {
        typealias V=SIMD3<Float>
        var cat=PetBuilder([0xee792e,0xbc4822,0xffedc7,0xff9e90,0x281f29,0xffffff])
        let body=cat.joint("Body",-1,.zero)
        let face=V(0.14,0.083,0)
        let head=cat.joint("Head",body,face)
        cat.joint("Muzzle",head,face+V(0.194,-0.03,0))
        cat.shape(body,0,V(-0.02,-0.012,0),V(0.238,0.161,0.155))
        cat.shape(body,2,V(0.05,-0.069,0),V(0.171,0.113,0.133))
        for i in -2...0 { cat.shape(body,1,V(Float(i)*0.067,0.066,0),V(0.022,0.086,0.14)) }
        cat.shape(head,0,face,V(0.173,0.168,0.206))
        for (letter,side) in [("L",Float(1)),("R",Float(-1))] {
            let ear=cat.joint("Ear"+letter,head,face+V(0,0.11,0.123*side))
            let axis=V(0,1,0.32*side)
            cat.shape(ear,0,face+V(0,0.153,0.13*side),V(0.082,0.111,0.092),tip:true,axis:axis)
            cat.shape(ear,3,face+V(0.038,0.162,0.13*side),V(0.045,0.075,0.059),tip:true,axis:axis)
            cat.shape(head,2,face+V(0.121,-0.062,0.056*side),V(0.065,0.069,0.094))
            let eye=face+V(0.155,0.017,0.084*side)
            let lid=cat.joint("Eye"+letter,head,eye)
            cat.shape(lid,4,eye,V(0.022,0.044,0.031))
            cat.shape(lid,5,eye+V(0.018,0.016,0.006),V(0.008,0.011,0.009))
            cat.shape(head,3,face+V(0.13,-0.026,0.13*side),V(0.013,0.012,0.028))
        }
        cat.shape(head,4,face+V(0.185,-0.032,0),V(0.015,0.014,0.021))
        for k in -1...1 {cat.shape(head,1,face+V(0.096,0.116,0.044*Float(k)),V(0.047,0.044,0.013),angle:-0.84)}
        var parent=body,base=V(-0.19,0,0)
        for i in 0..<6 {
            let next=V(-0.19-0.04*Float(i+1),0.112*(1-cos(Float(i+1)*0.49)),0)
            parent=cat.joint("Tail"+String(i),parent,base)
            cat.link(parent,i==5 ? 2:0,base,next,0.044)
            cat.shape(parent,i>=4 ? 2:0,next,V(repeating:0.044))
            base=next
        }
        for (i,key) in ["FL","FR","HL","HR"].enumerated() {
            let end:Float=i<2 ? 1:-1,side:Float=i.isMultiple(of:2) ? 1:-1
            let hip=V(0.133*end,-0.046,0.089*side),knee=V(0.059*end,-0.15,0.105*side)
            let ankle=V(0.133*end,-0.253,0.115*side)
            let upper=cat.joint("Upper"+key,body,hip)
            let lower=cat.joint("Lower"+key,upper,knee)
            let paw=cat.joint("Paw"+key,lower,ankle)
            cat.link(upper,0,hip,knee,0.065)
            cat.link(lower,0,knee,ankle,0.048)
            cat.shape(paw,2,ankle+V(0.016,0.007,0),V(0.063,0.037,0.05))
        }
        return try cat.finish(name,driver:"cat")
    }

    static func builtinBird(colors:[String]=["#138998","#133451","#ff9139","#ffefd6"],name:String="翠鸟") throws -> MetalAsset {
        typealias V=SIMD3<Float>
        let palette=colors.compactMap { s in s.hasPrefix("#") && s.utf8.count==7 ? Int(s.dropFirst(),radix:16):nil }
        guard palette.count==4 else { throw MetalAssetError.manifest }
        var bird=PetBuilder(palette+[0x100f1a,0x56d9d4,0xffffff,0xcb5517])
        let body=bird.joint("Body",-1,.zero)
        let face=V(0.114,0.126,0),head=bird.joint("Head",body,face)
        bird.joint("BeakTip",head,face+V(0.337,0.001,0))
        let tail=bird.joint("Tail",body,V(-0.178,-0.03,0))
        bird.shape(body,0,V(-0.027,0.006,0),V(0.244,0.176,0.16),angle:0.29)
        bird.shape(body,2,V(0.043,-0.048,0),V(0.195,0.151,0.146),angle:0.33)
        bird.shape(body,3,V(0.114,0.008,0),V(0.139,0.114,0.147),angle:0.27)
        bird.shape(head,0,face,V(0.185,0.162,0.188))
        bird.shape(head,3,face+V(0.069,-0.06,0),V(0.129,0.091,0.163))
        for k in -2...2 {
            let i=Float(k)
            bird.shape(tail,k.isMultiple(of:2) ? 1:0,V(-0.294,-0.03,i*0.025),V(0.148,0.026,0.032),angle:0.14)
            bird.shape(head,k.isMultiple(of:2) ? 5:0,face+V(-0.113,0.113-abs(i)*0.011,i*0.033),V(0.121,0.031,0.028),angle:-0.32)
        }
        for (letter,side) in [("L",Float(1)),("R",Float(-1))] {
            bird.shape(head,1,face+V(0.012,0.008,0.165*side),V(0.143,0.058,0.03),angle:-0.09)
            bird.shape(head,2,face+V(-0.061,-0.055,0.155*side),V(0.066,0.036,0.024),angle:0.21)
            let eye=face+V(0.077,0.014,0.168*side),lid=bird.joint("Eye"+letter,head,eye)
            bird.shape(lid,3,eye,V(0.058,0.063,0.028))
            bird.shape(lid,4,eye+V(0.004,0,0.012*side),V(0.05,0.056,0.031))
            bird.shape(lid,6,eye+V(0.018,0.023,0.04*side),V(0.014,0.014,0.008))
            let wing=bird.joint("Wing"+letter,body,V(0.033,0.066,0.122*side))
            let fan=bird.joint("Fan"+letter,wing,V(0.033,0.066,0.265*side))
            let tip=bird.joint("Tip"+letter,fan,V(0.033,0.066,0.36*side))
            bird.shape(wing,1,V(0.033,0.066,0.24*side),V(0.088,0.064,0.16))
            for k in 0..<6 {
                let x=Float(k)-2.5
                bird.shape(tip,k.isMultiple(of:2) ? 0:1,V(0.038+x*0.026,0.056,(0.391-0.007*Float(k))*side),V(0.028,0.022,0.13))
                bird.shape(wing,k.isMultiple(of:2) ? 0:5,V(0.04+x*0.023,0.112,0.245*side),V(0.022,0.02,0.098))
            }
            let leg=bird.joint("Leg"+letter,body,V(0.012,-0.15,0.075*side))
            bird.shape(leg,7,V(0.012,-0.201,0.075*side),V(0.017,0.075,0.015),angle:-0.17)
            for k in -1...1 {bird.shape(leg,2,V(0.034,-0.261,0.075*side+Float(k)*0.012),V(0.055,0.014,0.012))}
        }
        bird.shape(head,1,face+V(0.242,0.001,0),V(0.043,0.19,0.048),angle:-Float.pi/2,tip:true)
        bird.shape(head,7,face+V(0.235,-0.021,0),V(0.025,0.173,0.039),angle:-Float.pi/2+0.085,tip:true)
        return try bird.finish(name,driver:"avian")
    }
}
