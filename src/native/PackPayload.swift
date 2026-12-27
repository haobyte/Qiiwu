import Foundation
import ImageIO

// Parse the archive once on a worker. The menu, animation and sound player
// use the same validated capability list; nothing is extracted to disk.
struct PackPayload {
    let asset:MetalAsset
    let info:CharacterPack
    let grove:GroveSpec?
    let hits:[Float],reach:Float
    let shield:Data?, music:Data?
    let cues:[String:Data]

    private struct Manifest:Decodable {
        struct Features:Decodable { let actions:[String]?; let eyeSummon:Bool? }
        struct Wall:Decodable { let type:String; let name:String; let image:String?; let perches:[[Double]]? }
        struct Show:Decodable { let type:String; let hits:[Float]; let reach:Float }
        let features:Features?, wallpaper:Wall?, show:Show?, shield:String?, music:String?, cues:[String:String]?
    }

    init(key:String,url:URL?) throws {
        guard let url else {
            guard key=="@cat" else { throw ImportIssue.format }
            asset=try MetalAsset.builtinCat()
            info=CharacterPack(actions:[],key:key,name:asset.name,scene:"none",backdrop:"",driver:"cat",hasTrack:false,eyeSummon:false)
            grove=nil;hits=[];reach=0;shield=nil;music=nil;cues=[:]
            return
        }
        let zip=try MetalArchive(url)
        let m=try JSONDecoder().decode(Manifest.self,from:zip.read("manifest.json",limit:65536))
        let model=try MetalAsset.load(url)
        asset=model
        let six=model.driver=="six-leg", bird=model.driver=="avian", cat=model.driver=="cat"
        let wall=cat ? nil : m.wallpaper
        let scene=wall?.type ?? "none"
        guard ["none","grove","lake","photo"].contains(scene), (wall?.name.utf16.count ?? 0)<=24,
              !six || scene=="lake", !bird || scene != "lake" else { throw ImportIssue.format }
        if scene=="grove" || scene=="photo" {
            guard let points=wall?.perches,(2...16).contains(points.count),
                  points.allSatisfy({$0.count==2 && $0.allSatisfy{(0.05...0.95).contains($0)}})
            else { throw ImportIssue.format }
            var photo:Data?
            if scene=="photo" {
                guard let file=wall?.image,[".png",".jpg",".webp"].contains(where:file.hasSuffix) else { throw ImportIssue.format }
                let bytes=try zip.read(file,limit:24<<20)
                try Self.validateImage(bytes)
                photo=bytes
            }
            grove=GroveSpec(perches:points.map{CGPoint(x:$0[0],y:$0[1])},photo:photo)
        } else { grove=nil }
        var legacy=false
        if let rig=model.rig,let dict=try JSONSerialization.jsonObject(with:rig) as? [String:Any],
           let name=dict["model"] as? String { legacy=six && name.lowercased().hasPrefix("guardian-") }
        var allowed:Set<PetAction>=[.pause,.hide,.flip]
        if six { allowed.formUnion([.aim,.entrance]) }
        let configured=m.features?.actions.map{Set($0.compactMap(PetAction.init(rawValue:)))}
        var actions=allowed.intersection(configured ?? (legacy ? allowed : []))
        if cat { actions=[] }
        if bird {
            guard let show=m.show,show.type=="peck",show.hits.count==3,show.reach>0.15,show.reach<0.8,
                  show.hits.enumerated().allSatisfy({ i,value in value<12 && value>(i==0 ? 2.7 : show.hits[i-1]+0.54) })
            else { throw ImportIssue.format }
            actions.insert(.peck)
            hits=show.hits;reach=show.reach
        } else { hits=[];reach=0 }
        if let file=m.shield {
            guard six else { throw ImportIssue.format }
            let bytes=try zip.read(file,limit:30<<20)
            if file.hasSuffix(".glb") { _=try MetalAsset.shield(bytes) }
            else { try Self.validateImage(bytes) }
            shield=bytes
        } else { shield=nil }
        if let file=m.music,!cat { music=try zip.read(file,limit:24<<20) } else { music=nil }
        var recordings=[String:Data]()
        if let entries=m.cues {
            guard six,Set(entries.keys)==["charge","parry","miss"],Set(entries.values).count==3 else { throw ImportIssue.format }
            for (name,file) in entries {
                guard file.hasSuffix(".wav"),file != m.music else { throw ImportIssue.format }
                recordings[name]=try zip.read(file,limit:1<<20)
            }
        }
        cues=recordings
        info=CharacterPack(actions:actions,key:key,name:model.name,scene:scene,backdrop:wall?.name ?? "",
                           driver:model.driver,hasTrack:music != nil,eyeSummon:six && actions.contains(.entrance) && (m.features?.eyeSummon ?? legacy))
    }

    private static func validateImage(_ bytes:Data)throws {
        guard let source=CGImageSourceCreateWithData(bytes as CFData,nil),
              let meta=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any],
              let w=meta[kCGImagePropertyPixelWidth as String] as? Int,
              let h=meta[kCGImagePropertyPixelHeight as String] as? Int,
              (1...8192).contains(w),(1...8192).contains(h),w*h<=16777216,
              CGImageSourceCreateImageAtIndex(source,0,nil) != nil else { throw ImportIssue.format }
    }
}
