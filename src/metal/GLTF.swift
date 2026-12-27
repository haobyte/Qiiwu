import Foundation
import simd
import ImageIO

// Embedded, uncompressed glTF 2.0 only. There is deliberately no resource
// resolver: the complete binary and every texture come from this same file.
private struct GLTF: Decodable {
    struct Asset: Decodable { let version:String }
    struct Buffer: Decodable { let byteLength:Int; let uri:String? }
    struct View: Decodable {
        let buffer,byteLength:Int
        let byteOffset,byteStride:Int?
        let extensions:Extensions?
    }
    struct Extensions: Decodable {
        struct Flag: Decodable {}
        struct ImageSource: Decodable { let source:Int }
        let KHR_draco_mesh_compression,EXT_meshopt_compression,EXT_mesh_gpu_instancing:Flag?
        let EXT_texture_webp:ImageSource?
    }
    struct Accessor: Decodable {
        let componentType,count:Int
        let bufferView:Int?
        let type:String
        let byteOffset:Int?
        let normalized:Bool?
        struct Sparse:Decodable {
            struct Indices:Decodable {let bufferView,componentType:Int;let byteOffset:Int?}
            struct Values:Decodable {let bufferView:Int;let byteOffset:Int?}
            let count:Int
            let indices:Indices
            let values:Values
            var indexSize:Int {
                switch indices.componentType {
                case 5121:return 1
                case 5123:return 2
                case 5125:return 4
                default:return 0
                }
            }
        }
        let sparse:Sparse?
    }
    struct Primitive: Decodable {
        let attributes:[String:Int]
        let indices,material,mode:Int?
        let targets:[[String:Int]]?
        let extensions:Extensions?
    }
    struct Mesh: Decodable {
        struct Labels:Decodable {let targetNames:[String]?}
        let primitives:[Primitive]
        let weights:[Float]?
        let extras:Labels?
    }
    struct Material: Decodable {
        struct PBR: Decodable {
            struct Map: Decodable { let index:Int;let texCoord:Int? }
            let baseColorTexture:Map?
            let baseColorFactor:[Float]?
        }
        let pbrMetallicRoughness:PBR?
        let doubleSided:Bool?
    }
    struct Texture: Decodable { let source:Int?; let extensions:Extensions? }
    struct Image: Decodable { let bufferView:Int?;let mimeType:String?;let uri:String? }
    struct Extra: Decodable {
        struct Metadata: Decodable { let footContact:[Float]?;let walkCycleDistance:Float? }
        let qiiwu:Metadata?
    }
    struct Node: Decodable {
        let name:String?
        let mesh,skin:Int?
        let children:[Int]?
        let translation,rotation,scale,matrix,weights:[Float]?
        let extensions:Extensions?
        let extras:Extra?
    }
    struct Skin: Decodable {
        let joints:[Int]
        let skeleton,inverseBindMatrices:Int?
    }
    struct Scene: Decodable { let nodes:[Int];let extras:Extra? }
    struct Animation: Decodable {
        struct Channel: Decodable {
            struct Target: Decodable { let node:Int;let path:MetalClip.Channel }
            let sampler:Int
            let target:Target
        }
        struct Sampler: Decodable { let input,output:Int;let interpolation:MetalClip.Interpolation? }
        let name:String?
        let channels:[Channel]
        let samplers:[Sampler]
    }
    let asset:Asset
    let extensionsRequired,extensionsUsed:[String]?
    let scene:Int?
    let scenes:[Scene]
    let buffers:[Buffer]
    let bufferViews:[View]
    let accessors:[Accessor]
    let meshes:[Mesh]
    let materials:[Material]?
    let textures:[Texture]?
    let images:[Image]?
    let nodes:[Node]
    let skins:[Skin]?
    let animations:[Animation]?
}

struct NativeGLB {
    private let doc:GLTF
    private let data:Data
    private let start:Int

    init(_ source: Data) throws {
        let bytes = source.startIndex == 0 ? source : Data(source)
        guard (28...(30 << 20)).contains(bytes.count), bytes.metalUInt32(0) == 0x46546c67,
              bytes.metalUInt32(4)==2,bytes.metalUInt32(8)==bytes.count,
              bytes.metalUInt32(16)==0x4e4f534a else { throw MetalAssetError.model }
        start = 28 + bytes.metalUInt32(12)
        guard start<=bytes.count,start<=(4<<20)+28,start.isMultiple(of:4),bytes.count.isMultiple(of:4),
              bytes.metalUInt32(start-4)==0x004e4942,bytes.metalUInt32(start-8)==bytes.count-start
        else { throw MetalAssetError.model }
        data=bytes
        doc=try JSONDecoder().decode(GLTF.self,from:bytes.subdata(in:20..<(start-8)))
        if doc.buffers.contains(where:{$0.uri != nil}) || doc.images?.contains(where:{$0.uri != nil}) == true {
            throw MetalAssetError.external
        }
        let ext=(doc.extensionsUsed ?? [])+(doc.extensionsRequired ?? [])
        let unsupported=["draco","meshopt","basisu","instancing"]
        guard doc.asset.version=="2.0",
              !ext.contains(where:{ key in unsupported.contains(where:key.lowercased().contains) }),
              doc.buffers.count==1,doc.buffers[0].uri==nil,doc.buffers[0].byteLength>0,
              (0...3).contains(bytes.count-start-doc.buffers[0].byteLength),
              (1...512).contains(doc.meshes.count), (1...2000).contains(doc.nodes.count),
              doc.scenes.indices.contains(doc.scene ?? 0),
              doc.bufferViews.count<=16384,doc.accessors.count<=16384,
              (doc.images?.count ?? 0)<=24 else { throw MetalAssetError.model }
        for v in doc.bufferViews {
            let off=v.byteOffset ?? 0
            guard v.buffer==0,off>=0,v.byteLength>0,off<=doc.buffers[0].byteLength-v.byteLength,
                  v.extensions?.EXT_meshopt_compression==nil else { throw MetalAssetError.model }
        }
        var total=0
        for a in doc.accessors {
            guard (1...2_400_000).contains(a.count) else { throw MetalAssetError.model }
            total += a.count
            let size=try Self.elementSize(a)
            guard total<=8_000_000 else {throw MetalAssetError.limit}
            if let ref=a.bufferView {
                guard doc.bufferViews.indices.contains(ref) else { throw MetalAssetError.model }
                let view=doc.bufferViews[ref]
                let stride=view.byteStride ?? size,offset=a.byteOffset ?? 0
                guard stride>=size,stride<=252,offset>=0,
                      offset<=view.byteLength-size-(a.count-1)*stride else { throw MetalAssetError.model }
            } else if a.byteOffset != nil || a.sparse == nil {throw MetalAssetError.model}
            if let sparse=a.sparse {
                guard sparse.count>0,sparse.count<=a.count,sparse.indexSize>0 else {throw MetalAssetError.model}
                for (ref,offset,element) in [(sparse.indices.bufferView,sparse.indices.byteOffset,sparse.indexSize),
                                             (sparse.values.bufferView,sparse.values.byteOffset,size)] {
                    guard doc.bufferViews.indices.contains(ref),doc.bufferViews[ref].byteStride==nil,
                          (offset ?? 0)>=0,(offset ?? 0)<=doc.bufferViews[ref].byteLength-sparse.count*element
                    else {throw MetalAssetError.model}
                }
            }
        }
        for image in doc.images ?? [] {
            guard let id=image.bufferView,let mime=image.mimeType,doc.bufferViews.indices.contains(id),
                  ["image/png","image/jpeg","image/webp"].contains(mime)
            else { throw MetalAssetError.texture }
        }
        for mesh in doc.meshes {
            guard !mesh.primitives.isEmpty else { throw MetalAssetError.model }
            for p in mesh.primitives {
                guard p.extensions?.KHR_draco_mesh_compression==nil,
                      (p.mode ?? 4)==4,p.attributes.values.allSatisfy(doc.accessors.indices.contains),
                      let idx=p.indices ?? p.attributes["POSITION"],doc.accessors.indices.contains(idx),
                      doc.accessors[idx].count.isMultiple(of:3) else { throw MetalAssetError.model }
            }
        }
    }

    private static func elementSize(_ a:GLTF.Accessor) throws -> Int {
        let count:Int
        switch a.type {
        case "SCALAR":count=1
        case "VEC2":count=2
        case "VEC3":count=3
        case "VEC4":count=4
        case "MAT4":count=16
        default:throw MetalAssetError.model
        }
        switch a.componentType {
        case 5120,5121:return count
        case 5122,5123:return count*2
        case 5125,5126:return count*4
        default:throw MetalAssetError.model
        }
    }

    private func read<T>(_ index:Int?,_ type:String,_ formats:[Int],count:Int,
                         normalize:Bool=false,
                         _ decode:(UnsafeRawPointer,Int)->T) throws -> [T] {
        guard let index,doc.accessors.indices.contains(index) else { throw MetalAssetError.model }
        let a=doc.accessors[index]
        guard a.type==type,formats.contains(a.componentType),a.count==count,
              (a.normalized ?? false)==(normalize && a.componentType != 5126) else { throw MetalAssetError.model }
        let size=try Self.elementSize(a)
        return try data.withUnsafeBytes { raw in
            func address(_ ref:Int,_ offset:Int?) -> UnsafeRawPointer {
                raw.baseAddress!.advanced(by:start+(doc.bufferViews[ref].byteOffset ?? 0)+(offset ?? 0))
            }
            var output:[T]
            if let ref=a.bufferView {
                let pointer=address(ref,a.byteOffset)
                let stride=doc.bufferViews[ref].byteStride ?? size
                output=(0..<count).map {decode(pointer.advanced(by:$0*stride),a.componentType)}
            } else {
                let zero=Data(count:size).withUnsafeBytes {decode($0.baseAddress!,a.componentType)}
                output=Array(repeating:zero,count:count)
            }
            // Sparse replacement data is tightly packed, even for interleaved base elements.
            if let s=a.sparse {
                let ix=address(s.indices.bufferView,s.indices.byteOffset)
                let values=address(s.values.bufferView,s.values.byteOffset)
                var prior = -1
                for j in 0..<s.count {
                    let i:Int
                    switch s.indexSize {
                    case 1:i=Int(ix.loadUnaligned(fromByteOffset:j,as:UInt8.self))
                    case 2:i=Int(ix.loadUnaligned(fromByteOffset:2*j,as:UInt16.self))
                    default:i=Int(ix.loadUnaligned(fromByteOffset:4*j,as:UInt32.self))
                    }
                    guard i>prior,i<count else {throw MetalAssetError.model}
                    output[i]=decode(values.advanced(by:j*size),a.componentType)
                    prior=i
                }
            }
            return output
        }
    }

    private func texture(_ index:Int) throws -> Data {
        guard let textures=doc.textures,textures.indices.contains(index),let images=doc.images,
              let source=textures[index].extensions?.EXT_texture_webp?.source ?? textures[index].source,
              images.indices.contains(source) else { throw MetalAssetError.texture }
        guard let index=images[source].bufferView,let mime=images[source].mimeType else {throw MetalAssetError.texture}
        let view=doc.bufferViews[index]
        let offset=start+(view.byteOffset ?? 0)
        guard view.byteStride==nil,view.byteLength<=16<<20 else { throw MetalAssetError.texture }
        let bytes=data.subdata(in:offset..<(offset+view.byteLength))
        let (w,h)=try dimensions(bytes,mime:mime)
        guard (1...8192).contains(w),(1...8192).contains(h),w*h<=4096*4096
        else { throw MetalAssetError.texture }
        return bytes
    }

    private func dimensions(_ bytes: Data, mime: String) throws -> (Int, Int) {
        if mime == "image/png", bytes.count >= 33,
           bytes.starts(with: [137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82]) {
            return bytes.withUnsafeBytes {
                (Int(UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: 16, as: UInt32.self))),
                 Int(UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: 20, as: UInt32.self))))
            }
        }
        if mime=="image/webp", bytes.count>=12, bytes.starts(with:"RIFF".utf8),bytes[8..<12].elementsEqual("WEBP".utf8),
           let reader=CGImageSourceCreateWithData(bytes as CFData,nil),
           let options=CGImageSourceCopyPropertiesAtIndex(reader,0,nil) as? [CFString:Any],
           let w=options[kCGImagePropertyPixelWidth] as? Int,let h=options[kCGImagePropertyPixelHeight] as? Int {
            return (w,h)
        }
        guard mime == "image/jpeg", bytes.starts(with: [0xff,0xd8]) else { throw MetalAssetError.texture }
        func be16(_ i: Int) -> Int { Int(bytes[i])*256+Int(bytes[i+1]) }
        var i = 2
        while i+4 <= bytes.count, bytes[i] == 0xff {
            i += 1
            if bytes[i] == 0xff { continue }
            let marker = bytes[i], length = be16(i+1)
            guard length >= 2, i+1+length <= bytes.count else { throw MetalAssetError.texture }
            if (0xc0...0xc2).contains(marker), length >= 8 { return (be16(i+6), be16(i+4)) }
            if marker == 0xda || marker == 0xd9 { break }
            i += 1+length
        }
        throw MetalAssetError.texture
    }

    private static func finite<V:SIMD>(_ v:V) -> Bool where V.Scalar==Float {
        (0..<V.scalarCount).allSatisfy { v[$0].isFinite }
    }

    private struct Graph {
        var names=[String](), parents=[Int]()
        var positions=[SIMD3<Float>](),scales=[SIMD3<Float>](),rotations=[simd_quatf]()
        var world=[simd_float4x4]()
        var offsets=[Int:Int]()
        var joints=[Int](),inverse=[simd_float4x4]()
        var meshes=[Int]()

        func skeleton() -> MetalSkeleton {
            MetalSkeleton(names:names,parents:parents,translations:positions,rotations:rotations,scales:scales,
                          jointNodes:joints,inverseBind:inverse)
        }
    }

    private func graph(shield: Bool) throws -> Graph {
        var g=Graph()
        let nodes=doc.nodes, skins=doc.skins ?? []
        g.parents=Array(repeating:-1,count:nodes.count)
        g.world=Array(repeating:matrix_identity_float4x4,count:nodes.count)
        for (i,node) in nodes.enumerated() {
            guard node.extensions?.EXT_mesh_gpu_instancing==nil, node.mesh.map(doc.meshes.indices.contains) != false,
                  node.skin.map(skins.indices.contains) != false, node.skin==nil || node.mesh != nil,
                  !shield || (node.weights ?? []).isEmpty else { throw MetalAssetError.model }
            for child in node.children ?? [] {
                guard nodes.indices.contains(child),g.parents[child]==(-1) else { throw MetalAssetError.skeleton }
                g.parents[child]=i
            }
            g.names.append(node.name ?? "")
            var t=SIMD3<Float>.zero, s=SIMD3<Float>.one
            var q=simd_quatf(real:1,imag:.zero)
            if let m=node.matrix {
                guard node.translation == nil,node.scale==nil,node.rotation==nil,
                      m.count==16,m.allSatisfy(\.isFinite) else { throw MetalAssetError.skeleton }
                let x=SIMD3<Float>(m[0],m[1],m[2]),y=SIMD3<Float>(m[4],m[5],m[6]),z=SIMD3<Float>(m[8],m[9],m[10])
                t=SIMD3(m[12],m[13],m[14])
                s=SIMD3(simd_length(x),simd_length(y),simd_length(z))
                guard s.min()>0 else { throw MetalAssetError.skeleton }
                if simd_dot(simd_cross(x,y),z)<0 { s.x *= -1 }
                q=simd_normalize(simd_quatf(simd_float3x3(columns:(x/s.x,y/s.y,z/s.z))))
            } else {
                let tr=node.translation ?? [0,0,0],sc=node.scale ?? [1,1,1],rot=node.rotation ?? [0,0,0,1]
                guard tr.count==3,sc.count==3,rot.count==4,(tr+sc+rot).allSatisfy(\.isFinite),
                      (0.99...1.01).contains(simd_length_squared(SIMD4<Float>(rot))) else { throw MetalAssetError.skeleton }
                t=SIMD3(tr);s=SIMD3(sc);q=simd_quatf(vector:simd_normalize(SIMD4<Float>(rot)))
            }
            g.positions.append(t);g.scales.append(s);g.rotations.append(q)
        }
        let roots=doc.scenes[doc.scene ?? 0].nodes
        guard !roots.isEmpty,Set(roots).count==roots.count,
              roots.allSatisfy({nodes.indices.contains($0) && g.parents[$0] == -1}) else { throw MetalAssetError.model }
        var pending=roots, active=Set<Int>(), references=[Int:Int]()
        while let node=pending.popLast() {
            guard active.insert(node).inserted else { throw MetalAssetError.skeleton }
            var m=simd_float4x4(g.rotations[node])
            m.columns.0 *= g.scales[node].x; m.columns.1 *= g.scales[node].y; m.columns.2 *= g.scales[node].z
            m.columns.3=SIMD4(g.positions[node],1)
            if g.parents[node]>=0 { m=g.world[g.parents[node]]*m }
            guard (0..<4).allSatisfy({Self.finite(m[$0])}) else { throw MetalAssetError.skeleton }
            g.world[node]=m
            pending += nodes[node].children ?? []
            guard nodes[node].mesh != nil else {continue}
            g.meshes.append(node)
            if let skin=nodes[node].skin {
                if let ref=references[skin] { g.offsets[node]=ref;continue }
                let info=skins[skin],slots=info.joints.count
                guard slots>0,slots+g.joints.count<=256,Set(info.joints).count==slots,
                      info.joints.allSatisfy(nodes.indices.contains),info.skeleton.map(nodes.indices.contains) != false
                else { throw MetalAssetError.skeleton }
                g.offsets[node]=g.joints.count
                references[skin]=g.joints.count
                g.joints+=info.joints
                if let accessor=info.inverseBindMatrices {
                    let bind=try read(accessor,"MAT4",[5126],count:slots) { p,_ in p.loadUnaligned(as:simd_float4x4.self) }
                    for matrix in bind {
                        guard (0..<4).allSatisfy({ Self.finite(matrix[$0]) }) else { throw MetalAssetError.skeleton }
                    }
                    g.inverse+=bind
                } else {g.inverse+=Array(repeating:matrix_identity_float4x4,count:slots)}
            } else {
                guard g.joints.count<256 else { throw MetalAssetError.limit }
                g.offsets[node]=g.joints.count
                g.joints.append(node);g.inverse.append(matrix_identity_float4x4)
            }
        }
        guard g.joints.allSatisfy(active.contains),!g.meshes.isEmpty else {throw MetalAssetError.skeleton}
        return g
    }

    private static func vector(_ p:UnsafeRawPointer) -> SIMD3<Float> {
        SIMD3(p.loadUnaligned(as: Float.self),p.loadUnaligned(fromByteOffset:4,as:Float.self),
              p.loadUnaligned(fromByteOffset:8,as:Float.self))
    }

    private func animation(_ clip:GLTF.Animation) throws -> MetalClip? {
        var duration:Float=0
        var tracks=[MetalClip.Track]()
        var total=0
        for ch in clip.channels {
            guard clip.samplers.indices.contains(ch.sampler),doc.nodes.indices.contains(ch.target.node)
            else {throw MetalAssetError.model}
            let sample=clip.samplers[ch.sampler]
            guard doc.accessors.indices.contains(sample.input),doc.accessors.indices.contains(sample.output)
            else {throw MetalAssetError.model}
            let count=doc.accessors[sample.input].count,mode=sample.interpolation ?? .linear
            total+=count
            guard total<=1_000_000 else {throw MetalAssetError.limit}
            let keys=try read(sample.input,"SCALAR",[5126],count:count) { p,_ in p.loadUnaligned(as:Float.self) }
            guard keys[0]>=0,keys.last!.isFinite,zip(keys,keys.dropFirst()).allSatisfy({$0<$1}) else {throw MetalAssetError.model}
            duration=max(duration,keys.last!)
            if ch.target.path == .weights {
                guard let ref=doc.nodes[ch.target.node].mesh,
                      let slots=doc.meshes[ref].primitives.first?.targets?.count,(1...64).contains(slots)
                else {throw MetalAssetError.model}
                let samples=count*(mode == .cubic ? 3:1)
                total+=samples*slots
                guard total<=1_000_000 else {throw MetalAssetError.limit}
                let values=try read(sample.output,"SCALAR",[5126,5121,5123,5120,5122],count:samples*slots,normalize:true) { ptr,kind -> Float in
                    switch kind {
                    case 5120:return max(-1,Float(ptr.loadUnaligned(as:Int8.self))/127)
                    case 5121:return Float(ptr.loadUnaligned(as:UInt8.self))/255
                    case 5122:return max(-1,Float(ptr.loadUnaligned(as:Int16.self))/32767)
                    case 5123:return Float(ptr.loadUnaligned(as:UInt16.self))/65535
                    default:return ptr.loadUnaligned(as:Float.self)
                    }
                }
                guard values.allSatisfy(\.isFinite) else {throw MetalAssetError.model}
                for slot in 0..<slots {
                    let frames=(0..<samples).map {SIMD4<Float>(values[$0*slots+slot],0,0,0)}
                    tracks.append(MetalClip.Track(node:ch.target.node,channel:.weights,mode:mode,times:keys,values:frames,slot:slot))
                }
                continue
            }
            let rotation=ch.target.path == .rotation
            let frames=try read(sample.output,rotation ? "VEC4":"VEC3",[5126],count:mode == .cubic ? 3*count : count) { ptr,_ in
                rotation ? ptr.loadUnaligned(as:SIMD4<Float>.self) : SIMD4(Self.vector(ptr),0)
            }
            guard frames.allSatisfy(Self.finite) else {throw MetalAssetError.model}
            if rotation {
                for i in 0..<count {
                    guard simd_length_squared(frames[mode == .cubic ? 3*i+1 : i])>0.00001 else {throw MetalAssetError.model}
                }
            }
            tracks.append(MetalClip.Track(node:ch.target.node,channel:ch.target.path,mode:mode,times:keys,values:frames))
        }
        return tracks.isEmpty ? nil : MetalClip(duration:duration,tracks:tracks)
    }

    func load(name:String, driver:String="glb", bindings:[String:String]?=nil, shield:Bool=false) throws -> MetalAsset {
        if shield {
            guard (doc.animations ?? []).isEmpty,(doc.skins ?? []).isEmpty,
                  doc.meshes.allSatisfy({ m in
                      (m.weights ?? []).isEmpty && m.primitives.allSatisfy { primitive in
                          (primitive.targets ?? []).isEmpty && primitive.attributes.keys.allSatisfy {
                              !$0.hasPrefix("JOINTS_") && !$0.hasPrefix("WEIGHTS_")
                          }
                      }
                  }) else { throw MetalAssetError.model }
        }
        let graph=try graph(shield:shield)
        let bind=zip(graph.joints,graph.inverse).map{ graph.world[$0]*$1 }
        var positions=[SIMD3<Float>](),normals=[SIMD3<Float>](),uv=[SIMD2<Float>]()
        var bones=[SIMD4<UInt16>](),weights=[SIMD4<Float>](),indices=[UInt32]()
        var parts=[MetalPart](),cache=[Int:Data]()
        var morphs=[MetalMorph](),morphElements=0
        var lo=SIMD3<Float>(repeating:.infinity),hi=SIMD3<Float>(repeating:-.infinity)
        for node in graph.meshes {
            let group=doc.nodes[node],world=graph.world[node],offset=graph.offsets[node]!
            let shape=doc.meshes[group.mesh!]
            let defaults=group.weights ?? shape.weights
            let slotCount=shape.primitives.first?.targets?.count ?? 0
            guard slotCount<=64,defaults?.count ?? slotCount == slotCount else {throw MetalAssetError.model}
            for part in shape.primitives {
                let a=part.attributes
                guard let position=a["POSITION"] else {throw MetalAssetError.model}
                let count=doc.accessors[position].count,base=positions.count
                let length=part.indices.map{doc.accessors[$0].count} ?? count
                guard count+base<=1_000_000,indices.count+length<=2_400_000,parts.count<2048 else { throw MetalAssetError.limit }
                let targets=part.targets ?? []
                guard targets.count==slotCount else {throw MetalAssetError.model}
                morphElements+=targets.count*count
                guard targets.count+morphs.count<=64,morphElements<=1_600_000 else {throw MetalAssetError.limit}
                for (slot,attributes) in targets.enumerated() {
                    func deltas(_ semantic:String) throws -> [SIMD3<Float>] {
                        guard let ref=attributes[semantic] else {return []}
                        let v=try read(ref,"VEC3",[5126],count:count){ p,_ in Self.vector(p) }
                        guard v.allSatisfy(Self.finite) else {throw MetalAssetError.model}
                        return v
                    }
                    let offsets=try deltas("POSITION"),normals=try deltas("NORMAL")
                    let labels=shape.extras?.targetNames
                    let label=labels?.indices.contains(slot)==true ? labels![slot]:String(slot)
                    let weight=defaults?[slot] ?? 0
                    guard weight.isFinite else {throw MetalAssetError.model}
                    // Real eyelids move a small portion of the head. Trim
                    // untouched ranges once and retain no CPU motion arrays.
                    func changed(_ i:Int) -> Bool {
                        (!offsets.isEmpty && offsets[i] != .zero) || (!normals.isEmpty && normals[i] != .zero)
                    }
                    let first=(0..<count).first(where:changed) ?? 0
                    let end=((0..<count).last(where:changed) ?? -1)+1
                    let vectors=offsets.isEmpty ? Array(repeating:SIMD3<Float>.zero,count:end-first):Array(offsets[first..<end])
                    morphs.append(MetalMorph(startVertex:base+first,offsets:vectors,
                        normals:normals.isEmpty ? []:Array(normals[first..<end]),
                        weight:weight,name:label,node:node,slot:slot))
                }
                let material:GLTF.Material?
                if let i=part.material {
                    guard let items=doc.materials,items.indices.contains(i) else {throw MetalAssetError.model}
                    material=items[i]
                } else {material=nil}
                let pbr=material?.pbrMetallicRoughness
                let factor=pbr?.baseColorFactor ?? [1,1,1,1]
                guard factor.count==4,factor.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else { throw MetalAssetError.model }
                let map=pbr?.baseColorTexture
                var image:Data?
                if let index=map?.index {
                    if cache[index]==nil {
                        let bytes=try texture(index)
                        guard bytes.count+cache.values.reduce(0,{$0+$1.count})<=30<<20 else {throw MetalAssetError.limit}
                        cache[index]=bytes
                    }
                    image=cache[index]
                }
                parts.append(MetalPart(firstIndex:indices.count,indexCount:length,image:image,
                                    color:SIMD4(factor),doubleSided:material?.doubleSided ?? false))
                var points=try read(position,"VEC3",[5126],count:count) { p,_ in Self.vector(p) }
                let ix:[UInt32]
                if let ref=part.indices {
                    ix=try read(ref,"SCALAR",[5121,5123,5125],count:length) { ptr,kind in
                        switch kind {
                        case 5121:return UInt32(ptr.loadUnaligned(as:UInt8.self))
                        case 5123:return UInt32(ptr.loadUnaligned(as:UInt16.self))
                        default:return ptr.loadUnaligned(as:UInt32.self)
                        }
                    }
                    guard ix.allSatisfy({$0<count}) else {throw MetalAssetError.model}
                } else {ix=(0..<count).map(UInt32.init)}
                indices+=ix.map{$0+UInt32(base)}
                var directions:[SIMD3<Float>]
                if let ref=a["NORMAL"] {
                    directions=try read(ref,"VEC3",[5126],count:count) { ptr,_ in Self.vector(ptr) }
                } else {
                    directions=Array(repeating:.zero,count:count)
                    for i in stride(from:0,to:ix.count,by:3) {
                        let x=Int(ix[i]),y=Int(ix[i+1]),z=Int(ix[i+2])
                        let n=simd_cross(points[y]-points[x],points[z]-points[x])
                        directions[x]+=n;directions[y]+=n;directions[z]+=n
                    }
                }
                if let ref=a["TEXCOORD_"+String(map?.texCoord ?? 0)] {
                    let tex=try read(ref,"VEC2",[5126,5121,5123],count:count,normalize:true) { ptr,kind in
                        switch kind {
                        case 5121:return SIMD2<Float>(ptr.loadUnaligned(as:SIMD2<UInt8>.self))/255
                        case 5123:return SIMD2<Float>(ptr.loadUnaligned(as:SIMD2<UInt16>.self))/65535
                        default:return ptr.loadUnaligned(as:SIMD2<Float>.self)
                        }
                    }
                    guard tex.allSatisfy(Self.finite) else { throw MetalAssetError.model }
                    uv+=tex
                } else {
                    guard map==nil else { throw MetalAssetError.model }
                    uv+=Array(repeating:.zero,count:count)
                }
                if let skin=group.skin {
                    let limit=doc.skins![skin].joints.count
                    let joints=try read(a["JOINTS_0"],"VEC4",[5121,5123],count:count) { ptr,kind in
                        kind == 5121 ? SIMD4<UInt16>(clamping:ptr.loadUnaligned(as:SIMD4<UInt8>.self))
                                     : ptr.loadUnaligned(as:SIMD4<UInt16>.self)
                    }
                    let influences=try read(a["WEIGHTS_0"],"VEC4",[5126,5121,5123],count:count,normalize:true) { ptr,kind in
                        switch kind {
                        case 5121:return SIMD4<Float>(ptr.loadUnaligned(as:SIMD4<UInt8>.self))/255
                        case 5123:return SIMD4<Float>(ptr.loadUnaligned(as:SIMD4<UInt16>.self))/65535
                        default:return ptr.loadUnaligned(as:SIMD4<Float>.self)
                        }
                    }
                    for i in points.indices {
                        let w=influences[i], total=w.sum()
                        guard w.min()>=0,total>0,total.isFinite,joints[i].max()<limit else {throw MetalAssetError.skeleton}
                        bones.append(joints[i] &+ SIMD4(repeating:UInt16(offset)))
                        weights.append(w/total)
                    }
                } else {
                    bones+=Array(repeating:SIMD4(repeating:UInt16(shield ? 0:offset)),count:count)
                    weights+=Array(repeating:SIMD4<Float>(1,0,0,0),count:count)
                }
                let normalMatrix=shield ? world.inverse.transpose:matrix_identity_float4x4
                for i in points.indices {
                    let p=SIMD4(points[i],1)
                    let absolute:SIMD4<Float>
                    if let _=group.skin {
                        var acc=SIMD4<Float>.zero
                        for j in 0..<4 where weights[i+base][j]>0 {
                            acc+=(bind[Int(bones[i+base][j])]*p)*weights[i+base][j]
                        }
                        absolute=acc
                    } else {absolute=world*p}
                    let value=SIMD3(absolute.x,absolute.y,absolute.z)
                    guard Self.finite(value),simd_abs(value).max()<1e10,Self.finite(directions[i]) else { throw MetalAssetError.model }
                    if shield {
                        points[i]=value
                        let transformed=normalMatrix*SIMD4(directions[i],0)
                        guard Self.finite(transformed) else {throw MetalAssetError.model}
                        directions[i]=SIMD3(transformed.x,transformed.y,transformed.z)
                    }
                    let d=simd_length_squared(directions[i])
                    directions[i]=d>1e-12 && d.isFinite ? directions[i]/sqrt(d):SIMD3(0,1,0)
                    lo=simd_min(lo,value);hi=simd_max(hi,value)
                }
                positions+=points;normals+=directions
            }
        }
        let size=hi-lo,center=(hi+lo)*0.5
        guard !indices.isEmpty,size.max()>1e-6 else {throw MetalAssetError.model}
        if shield {
            let span=max(size.x,size.y)
            guard span>1e-6,size.z<=span*2 else {throw MetalAssetError.model}
            for i in positions.indices {positions[i]=(positions[i]-center)/span}
        }
        let atlas=parts.lazy.compactMap(\.image).first ?? Self.white
        let mesh=MetalMesh(positions:positions,normals:normals,uv:uv,joints:bones,weights:weights,indices:indices,image:atlas,parts:parts,morphs:morphs)
        var result=MetalAsset(mesh:mesh,skeleton:graph.skeleton(),rig:nil,name:name,driver:driver)
        if !shield && driver=="glb" {
            let scale=min(0.62/max(size.y,1e-6),0.84/max(size.x,size.z,1e-6))
            var placement=simd_float4x4(diagonal:SIMD4(scale,scale,scale,1))
            placement.columns.3=SIMD4(-center.x*scale,-0.282-lo.y*scale,-center.z*scale,1)
            result.placement=placement
            if let clips=doc.animations,!clips.isEmpty {
                if let bindings {
                    // A pack may remap all three states to one track. Keep only
                    // distinct active clips and share their immutable key data.
                    var loaded=[Int:MetalClip]()
                    func named(_ state:String) throws -> MetalClip? {
                        let key=bindings[state]
                        let slot=clips.firstIndex {key != nil && $0.name==key}
                            ?? clips.firstIndex {$0.name?.lowercased()==state} ?? 0
                        if let existing=loaded[slot] {return existing}
                        let value=try animation(clips[slot])
                        loaded[slot]=value
                        return value
                    }
                    result.clip=try named("walk")
                    result.idleClip=try named("idle")
                    result.flightClip=try named("fly")
                } else {
                    let words=["walk","run","swim","fly","走","跑"]
                    let primary=clips.first { item in
                        let name=item.name?.lowercased() ?? ""
                        return words.contains(where:name.contains)
                    }
                    result.clip=try animation(primary ?? clips[0])
                }
            }
            result.contacts=doc.nodes.enumerated().compactMap { i,node -> (Int,SIMD3<Float>)? in
                guard let a=node.extras?.qiiwu?.footContact,a.count==3,a.allSatisfy({abs($0)<1e4}) else {return nil}
                return (i,SIMD3(a))
            }
            if let length=doc.scenes[doc.scene ?? 0].extras?.qiiwu?.walkCycleDistance,let clip=result.clip {
                let speed=length*scale/clip.duration
                if (0.01...4).contains(speed) {result.speed=speed}
            }
        }
        return result
    }

    // One opaque white texel for an untextured material; base colour is
    // carried separately so a solid-colour model does not need an atlas.
    private static let white = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")!
}
