import Foundation
import simd

typealias PetPoint = SIMD3<Float>
typealias PetMatrix = simd_float4x4
private let xAxis = PetPoint(1, 0, 0), yAxis = PetPoint(0, 1, 0), zAxis = PetPoint(0, 0, 1)
private func rotateX(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: xAxis) }
private func rotateY(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: yAxis) }
private func rotateZ(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: zAxis) }
private func smoothUnit(_ x: Float) -> Float {
    let u = max(0, min(1, x))
    return u * u * (3 - 2 * u)
}

func petTransform(_ position: PetPoint, _ rotation: simd_quatf, _ scale: PetPoint) -> PetMatrix {
    var m = PetMatrix(rotation)
    m.columns.0 *= scale.x
    m.columns.1 *= scale.y
    m.columns.2 *= scale.z
    m.columns.3 = SIMD4(position, 1)
    return m
}

enum PetSpecies { case guardian, cat, bird, generic }

private struct LegFile: Decodable {
    let ground: Float
    let eye, headPivot:[Float]
    let legs: [Leg]
    struct Leg: Decodable {
        let hip, knee, foot: [Float]
        let hipBone, kneeBone: String
        let phase: Float
    }
}

enum PoseError: Error { case invalidRig }

// Rest and pose data only. The texture and mesh stay on the Metal device.
final class PetMotion {
    private struct Chain {
        let a,b: Int
        let paw: Int?
        let hip, foot, pole, upper, lower: PetPoint
        let l1, l2, phase: Float

        init(a: Int, b: Int, paw: Int? = nil, hip: PetPoint, knee: PetPoint, foot: PetPoint,
             pole: PetPoint, phase: Float) throws {
            self.a = a; self.b = b; self.paw = paw
            self.hip = hip; self.foot = foot; self.pole = pole; self.phase = phase
            upper = knee - hip; lower = foot - knee
            l1 = simd_length(upper); l2 = simd_length(lower)
            guard l1 > 0.001, l2 > 0.001, l1 < 5, l2 < 5, phase.isFinite else { throw PoseError.invalidRig }
        }

        func bend(to target: PetPoint) -> (PetPoint, simd_quatf, simd_quatf) {
            let delta = target - hip
            let length = simd_length(delta)
            let axis = length > 0.0001 ? delta / length : -yAxis
            let d = max(abs(l1 - l2) + 0.0001, min(length, l1 + l2 - 0.0001))
            var normal = pole - axis * simd_dot(pole, axis)
            if simd_length_squared(normal) < 1e-7 {
                let ref = abs(axis.x) < 0.9 ? xAxis : zAxis
                normal = simd_cross(ref, axis)
            }
            let along = (l1*l1 - l2*l2 + d*d) / (2*d)
            let knee = axis * along + simd_normalize(normal) * sqrt(max(0, l1*l1 - along*along))
            let shin = axis * d - knee
            return (knee, simd_quatf(from: upper/l1, to: simd_normalize(knee)),
                    simd_quatf(from: lower/l2, to: simd_normalize(shin)))
        }
    }

    let species: PetSpecies
    let scale: Float
    private let rig: MetalSkeleton
    private let head: Int
    private let nodes:[String:Int]
    private let clip,idleClip,flightClip:MetalClip?
    private var lastMode=0
    private let defaults:[Float]
    private let contacts:[(node:Int,local:SIMD3<Float>)]
    private var eyeOffset=PetPoint.zero
    private var eyeNode:Int?
    private var lids=[Int]()
    private let blinkSlots:[Int]
    private let morphKeys:[(node:Int,slot:Int)]
    private(set) var morphWeights:[Float]
    private var base=matrix_identity_float4x4
    private var facing=Float.pi/2
    private var mount=matrix_identity_float4x4
    var aimJoint:String?
    private var aimVector:PetPoint?
    private let order: [Int]
    private var chains: [Chain] = []
    private var ears: [Int] = [], tail: [Int] = []
    private var wings: [(arm: Int, fan: Int, tip: Int, leg: Int)] = []
    private var position: [PetPoint], rotation: [simd_quatf], scales: [PetPoint]
    private var world: [PetMatrix]
    private(set) var bones: [PetMatrix]
    private(set) var feet = [PetPoint]()
    init(_ asset: MetalAsset) throws {
        let s = asset.skeleton
        rig = s
        clip=asset.clip
        idleClip=asset.idleClip
        flightClip=asset.flightClip
        defaults=asset.mesh.morphs.map(\.weight)
        contacts=asset.contacts
        blinkSlots=asset.mesh.morphs.indices.filter { asset.mesh.morphs[$0].name.lowercased()=="blink" }
        morphKeys=asset.mesh.morphs.map { ($0.node,$0.slot) }
        morphWeights=defaults
        nodes=Dictionary(s.names.enumerated().compactMap { $0.element.isEmpty ? nil:($0.element,$0.offset) },
                         uniquingKeysWith:{ first,_ in first })
        position = s.translations; rotation = s.rotations; scales = s.scales
        world = Array(repeating: matrix_identity_float4x4, count:s.names.count)
        bones = Array(repeating: matrix_identity_float4x4, count:s.jointNodes.count)
        var mapping = [String:Int]()
        if asset.driver != "glb" {
            for i in s.jointNodes {
                guard mapping.updateValue(i, forKey:s.names[i]) == nil else { throw PoseError.invalidRig }
            }
        }
        func joint(_ name:String) throws -> Int {
            guard let i = mapping[name] else { throw PoseError.invalidRig }
            return i
        }
        var sorted = s.parents.indices.filter { s.parents[$0] == -1 }
        var i = 0
        while i < sorted.count {
            let parent = sorted[i]
            sorted += s.parents.indices.filter { s.parents[$0] == parent }
            i += 1
        }
        guard sorted.count == s.parents.count else { throw PoseError.invalidRig }
        order = sorted
        if asset.driver=="glb" {
            species = .generic
            head=nodes["Head"] ?? nodes["head"] ?? nodes["Pivot"] ?? 0
            eyeNode=head
            scale=1
            base=asset.placement
            mount=PetMatrix(rotateY(facing))*base
        } else if let data = asset.rig {
            let file = try JSONDecoder().decode(LegFile.self, from:data)
            guard file.legs.count == 6, file.ground < -0.1, file.ground > -1 else { throw PoseError.invalidRig }
            head = try joint("head-turn")
            species = .guardian; scale = 0.282 / -file.ground
            func read(_ a:[Float]) throws -> PetPoint {
                guard a.count == 3, a.allSatisfy({ $0.isFinite && abs($0) < 4 }) else { throw PoseError.invalidRig }
                return PetPoint(a[0], a[2], -a[1])
            }
            eyeOffset=try read(file.eye)-read(file.headPivot)
            eyeNode=head
            for (i,l) in file.legs.enumerated() {
                let a = try joint(l.hipBone), b = try joint(l.kneeBone)
                guard s.parents[a] == s.parents[b], a != b else { throw PoseError.invalidRig }
                let hip = try read(l.hip), knee = try read(l.knee), foot = try read(l.foot)
                let delay: [Float] = [0,0,0.045,0.045,0.02,0.02]
                chains.append(try Chain(a:a,b:b,hip:hip,knee:knee,foot:foot,
                                        pole:knee-(hip+foot)*0.5,phase:l.phase+delay[i]))
            }
        } else {
            head = try joint("Head")
            let bottom = asset.mesh.positions.reduce(Float.zero) { min($0,$1.y) }
            guard bottom < -0.05 && bottom > -2 else { throw PoseError.invalidRig }
            scale = 0.282 / -bottom
            lids=["EyeL","EyeR"].compactMap { mapping[$0] }
            if asset.driver=="cat" {
                species = .cat
                eyeNode=try joint("Muzzle")
                ears = try ["EarL","EarR"].map(joint)
                tail = try (0..<6).map { try joint("Tail"+String($0)) }
                for (i,key) in ["FL","FR","HL","HR"].enumerated() {
                    let a = try joint("Upper"+key), b = try joint("Lower"+key), paw = try joint("Paw"+key)
                    let hip = position[a], knee = hip+position[b]
                    chains.append(try Chain(a:a,b:b,paw:paw,hip:hip,knee:knee,foot:knee+position[paw],
                        pole:PetPoint(i<2 ? -1 : 1,0,i%2==0 ? 0.06 : -0.06),phase:(i==0 || i==3) ? 0 : 0.5))
                }
            } else {
                species = .bird
                eyeNode=try joint("BeakTip")
                tail = [try joint("Tail")]
                for key in ["L","R"] {
                    wings.append(try (joint("Wing"+key),joint("Fan"+key),joint("Tip"+key),joint("Leg"+key)))
                }
            }
        }
        updatePalette()
    }

    func turn(_ quarter:Int) {
        guard species == .generic else {return}
        facing=Float(quarter % 4 + 1) * .pi / 2
        mount=PetMatrix(rotateY(facing))*base
        updatePalette()
    }

    func joint(_ name:String) -> PetPoint? { point(.zero,on:name) }
    func point(_ local:PetPoint,on name:String) -> PetPoint? {
        guard let node=nodes[name] else {return nil}
        return transform(local,node)
    }
    private func transform(_ p:PetPoint,_ node:Int) -> PetPoint {
        let q=world[node]*SIMD4(p,1)
        return PetPoint(q.x,q.y,q.z)
    }
    var eye:PetPoint { transform(eyeOffset,eyeNode ?? head) }

    // A foot stays planted for the first part of each stride. Translate
    // the support surface into the leg's own coordinate frame at corners.
    typealias FootTarget=(PetPoint,PetPoint,Float,Float)->PetPoint?
    private func walk(_ p: PatrolPose, _ bob:Float, _ tuck:Float, _ screen:CGSize, _ override:FootTarget?) {
        let cat = species == .cat
        let period:Float = cat ? 0.215 : 0.35
        let stance:Float = cat ? 0.61 : 0.565
        let yaw = rotateY(p.yaw), roll = rotateZ(p.roll)
        let orientation = roll * yaw
        let size = max(1,p.size*scale)
        for leg in chains {
            let clock = p.steps / (scale*period) + leg.phase
            let phase = clock - floor(clock)
            let swing = max(0,(phase-stance)/(1-stance))
            let lift = sin(.pi*swing)*p.walk
            var target = leg.foot
            if !cat {
                target.x += (leg.hip.x-target.x)*0.11
                target.z += (leg.hip.z-target.z)*0.065
                target.y = -0.282/scale
            }
            let step = phase < stance ? 0.5*stance-phase : stance*(smoothUnit(swing)-0.5)
            target.x += period*step*p.walk
            target.y += (cat ? 0.059 : 0.115)*lift - bob
            target.x *= 1-0.39*tuck; target.z *= 1-0.39*tuck
            target.y += 0.09*tuck
            if tuck == 0 && !cat && p.zone != "notch" {
                let axis = orientation.act(target)
                let x = p.x+axis.x*size, y = p.y-axis.y*size
                let dx = min(Float(screen.width)-5,max(5,x))-x
                let dy = y-min(Float(screen.height)-5,max(5,y))
                if dx != 0 || dy != 0 { target += orientation.inverse.act(PetPoint(dx,dy,0)/size) }
            }
            if let exact=override?(leg.foot,leg.hip,leg.phase,leg.l1+leg.l2) {target=exact}
            let (knee,q1,q2) = leg.bend(to:target)
            rotation[leg.a] = q1
            if let paw = leg.paw {
                // The cat's shins are children of the thigh, unlike the
                // independently bound upper and lower six-leg segments.
                rotation[leg.b] = q1.inverse*q2
                rotation[paw] = q2.inverse*rotateZ(-0.28*lift)
            } else {
                position[leg.b] = leg.hip + knee
                rotation[leg.b] = q2
                feet.append(position[leg.b]+q2.act(leg.lower))
            }
        }
    }

    func wade(_ pose:WadePose, time:Float, aim:SIMD2<Float>?=nil) {
        feet.removeAll(keepingCapacity:true)
        if species == .generic {
            play(at:time,aim:aim)
            updatePalette()
            return
        }
        for leg in chains {
            let target=pose.target(foot:leg.foot,hip:leg.hip,phase:leg.phase)
            let (knee,upper,lower)=leg.bend(to:target)
            rotation[leg.a]=upper
            position[leg.b]=leg.hip+knee
            rotation[leg.b]=lower
            // Use the solved toe, not the requested endpoint, for water contact.
            feet.append(position[leg.b]+lower.act(leg.lower))
        }
        rotation[head]=rotateY(aim?.x ?? pose.look)*rotateZ(aim?.y ?? 0.045*sin(time*1.16))
        updatePalette()
    }

    func animate(_ p:PatrolPose, time t:Float, bob:Float, tuck:Float, screen:CGSize,
                 aim:SIMD2<Float>?=nil,fly:Float=0,peck:Float=0,startle:Float=0,
                 blink:Float=0,target:FootTarget?=nil) {
        feet.removeAll(keepingCapacity:true)
        if species == .cat || species == .guardian {walk(p,bob,tuck,screen,target)}
        if species == .cat || species == .bird {
            let closure=max(blink,pow(max(0,cos(t*1.78+2.2)),150)*(1-startle))
            for i in lids { scales[i].y=max(0.04,1-closure*0.96+0.17*startle) }
            for slot in blinkSlots { morphWeights[slot]=closure }
        }
        switch species {
        case .generic:
            play(at:t,aim:aim,moving:p.walk>0.05,flying:fly>0.05)
        case .guardian:
            // A moving turret occasionally scans toward the viewer.
            let scan = -cos(p.yaw)*p.walk*(0.45+0.47*sin(t*1.24)+0.21*sin(t*2.04))
            rotation[head] = rotateY(aim?.x ?? (p.look+scan))*rotateZ(aim?.y ?? 0.045*sin(t*1.16))
        case .cat:
            let look = 0.87*tanh(p.look)
            rotation[head] = rotateY(look-0.12)*rotateX(-0.055*sin(look*2))*rotateZ(0.046*sin(t))
            for (i,n) in tail.enumerated() {
                let j=Float(i)
                rotation[n] = rotateZ(0.035*sin(3.1*t-0.55*j))*rotateX(0.088*sin(2.27*t-j*0.48))*rotateY(0.054*sin(2*t-j*0.38))
            }
            for (i,n) in ears.enumerated() {
                let twitch = pow(max(0,cos(t*1.7+Float(i)*2)),26)
                rotation[n] = rotateX((i==0 ? -1 : 1)*0.15*twitch)*rotateZ(0.045*sin(3*t-Float(i))-0.16*twitch)
            }
        case .bird:
            let step=sin(2 * Float.pi * p.steps / 0.23)
            let open=max(tuck,fly)
            if let body=nodes["Body"] {
                position[body].y=rig.translations[body].y+0.018*abs(step)*p.walk-0.015*peck+0.005*open*sin(t*34)
                rotation[body]=rotateZ(-0.18*open+0.16*startle+0.12*peck)
            }
            let pitch=0.063*sin(t*3)+0.19*peck+0.13*startle
            rotation[head] = rotateY(aim?.x ?? (0.26 + 0.45*sin(p.look)))*rotateX(0.07*sin(t*1.8))*rotateZ(aim?.y ?? pitch)
            rotation[tail[0]] = rotateZ(0.1*sin(t*5)-0.17*open)
            for (i,chain) in wings.enumerated() {
                let side:Float = i==0 ? 1 : -1
                let closed = rotateZ(0.67)*rotateY(-side*1.42)
                let flap = -side*(0.1+0.91*sin(t*34))
                let spread = rotateY(-side*0.18)*rotateX(flap)*rotateZ(0.08)
                rotation[chain.arm] = simd_slerp(closed,spread,open)
                scales[chain.arm] = PetPoint(1,0.66+0.34*open,0.74+0.26*open)
                rotation[chain.fan] = rotateX(-side*0.28*open*sin(t*34-0.95))*rotateY(-side*0.13*(1-open))*rotateZ(0.05*(1-open))
                rotation[chain.tip] = rotateX(-side*0.22*open*sin(t*34-1.6))*rotateY(-side*0.05)*rotateZ(0.05*(1-open))
                rotation[chain.leg] = rotateZ(step*0.49*side*p.walk-1.12*open)*rotateY(side*0.88)
            }
        }
        updatePalette()
    }

    private func play(at t:Float,aim:SIMD2<Float>?,moving:Bool=true,flying:Bool=false) {
        let mode=flying && flightClip != nil ? 2:(!moving && idleClip != nil ? 1:0)
        if mode != lastMode {
            position=rig.translations
            rotation=rig.rotations
            scales=rig.scales
            morphWeights=defaults
            lastMode=mode
        }
        if let clip=mode==2 ? flightClip:(mode==1 ? idleClip:self.clip) {
            let clock=clip.duration>0 ? max(t,0).truncatingRemainder(dividingBy:clip.duration):0
            for track in clip.tracks {
                let value=track.sample(at:clock)
                let v=PetPoint(value.x,value.y,value.z)
                switch track.channel {
                case .translation: position[track.node]=v
                case .scale: scales[track.node]=v
                case .rotation: rotation[track.node]=simd_quatf(vector:value)
                case .weights:
                    // A node drives the same slot across its mesh primitives.
                    for (i,key) in morphKeys.enumerated() where key.node==track.node && key.slot==track.slot {
                        morphWeights[i]=value.x
                    }
                }
            }
        }
        aimVector=aim.map { (rotateY($0.x)*rotateZ($0.y)).act(xAxis) }
        mount=PetMatrix(rotateY(facing))*base
    }

    private func updatePalette() {
        let pivot=aimJoint.flatMap { nodes[$0] }
        for i in order {
            let parent = rig.parents[i]
            let root = parent < 0 ? mount:world[parent]
            var pose=rotation[i]
            if i == pivot,let aimVector {
                // Convert the actor-space direction into the configured joint's
                // parent basis, preserving translations, scale and authored roll.
                // Never feed an aiming override back into the animation mixer.
                let q=root.inverse * SIMD4(aimVector,0)
                let axis=PetPoint(q.x,q.y,q.z),magnitude=simd_length_squared(axis)
                if magnitude.isFinite && magnitude>1e-12 {
                    pose=simd_quatf(from:pose.act(xAxis),to:simd_normalize(axis))*pose
                }
            }
            world[i]=root*petTransform(position[i],pose,scales[i])
        }
        if species == .generic {
            feet.removeAll(keepingCapacity:true)
            for item in contacts.prefix(24) {feet.append(transform(item.local,item.node))}
        }
        for (j,node) in rig.jointNodes.enumerated() {
            bones[j] = world[node]*rig.inverseBind[j]
        }
    }
}

private extension MetalClip.Track {
    // Binary search supports scrubbing and dropped frames without state.
    func sample(at t:Float) -> SIMD4<Float> {
        var i=0,j=times.count-1
        while i+1<j {
            let m=(i+j)/2
            if t<times[m] {j=m} else {i=m}
        }
        let stride=mode == .cubic ? 3 : 1
        let aIndex=i*stride+stride/2,bIndex=j*stride+stride/2
        let a=values[aIndex],b=values[bIndex]
        if t<=times[i] {return a}
        if t>=times[j] {return b}
        if mode == .step {return a}
        let duration=times[j]-times[i],u=(t-times[i])/duration
        if mode == .cubic {
            let h=u*u*(3-2*u)
            let tangent=values[aIndex+1]*(1-u)-values[bIndex-1]*u
            let v=a+(b-a)*h+tangent*(duration*u*(1-u))
            if channel != .rotation {return v}
            return simd_length_squared(v)>1e-8 ? simd_normalize(v):a
        }
        if channel == .rotation {
            return simd_slerp(simd_quatf(vector:a),simd_quatf(vector:b),u).vector
        }
        return a+(b-a)*u
    }
}
