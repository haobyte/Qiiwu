import * as T from 'three';
import {modelLoader} from './pack-model.js';
import {atlasPlugin,monitorAtlas} from './atlas.js';
import {smooth} from './attack-timeline.mjs';

const V=(x,y,z)=>new T.Vector3(x,y,z);
const Z=V(0,0,1);
const clamp=T.MathUtils.clamp;
const rotation=(a,b)=>new T.Quaternion().setFromUnitVectors(a.clone().normalize(),b.clone().normalize());

// The rest pose is Y-up with +X forward. Bind transforms are translations,
// so all joint offsets are measured directly from the exported skeleton.
export async function loadPetSkin(renderer,data,driver){
  const gltf=await modelLoader(data).register(atlasPlugin).parseAsync(data.buffer,'');
  const root=gltf.scene,mesh=root.getObjectByProperty('isSkinnedMesh',true);
  if(!mesh?.material.map?.isDataTexture)throw Error('Missing atlas');
  return bindSkin(root,driver,monitorAtlas(renderer,mesh.material.map));
}

export function bindSkin(root,driver,atlas){
  const mesh=root.getObjectByProperty('isSkinnedMesh',true);
  if(!mesh?.geometry.attributes.skinWeight||
     mesh.morphTargetDictionary?.Blink===undefined)throw Error('Missing rig, texture or eyelids');
  mesh.frustumCulled=false;
  mesh.castShadow=mesh.receiveShadow=true;
  const joints=new Map(mesh.skeleton.bones.map(b=>[b.name,b]));
  function joint(name,parent){
    const b=joints.get(name);
    if(!b||parent&&b.parent!==joints.get(parent)||b.quaternion.angleTo(new T.Quaternion())>.001)
      throw Error('Invalid joint '+name);
    return b;
  }
  const body=joint('Body'),head=joint('Head','Body');
  root.updateMatrixWorld(true);
  // GLTFLoader expands bounding boxes by the eyelid deltas. The contact
  // plane must follow the sole, not that conservative culling box.
  const ground=new T.Box3().setFromBufferAttribute(mesh.geometry.attributes.position).min.y;
  function blink(t,amount){
    mesh.morphTargetInfluences[mesh.morphTargetDictionary.Blink]=amount*Math.pow(Math.max(0,Math.cos(t*1.78+2.2)),150);
  }
  const base={root,head,ground,wake:atlas.invalidate,dispose:atlas.dispose};
  if(driver==='cat'){
    const ears=['L','R'].map(s=>joint('Ear'+s,'Head'));
    const tail=Array.from({length:6},(_,i)=>joint('Tail'+i,i?'Tail'+(i-1):'Body'));
    const paws=['FL','FR','HL','HR'].map((key,index)=>{
      const a=joint('Upper'+key,'Body'),b=joint('Lower'+key,a.name),paw=joint('Paw'+key,b.name);
      const hip=a.position.clone(),upper=b.position.clone(),lower=paw.position.clone();
      const ankle=hip.clone().add(upper).add(lower);
      const foot=V(ankle.x,ground,ankle.z);
      const restPad=foot.clone().sub(ankle);
      const l1=upper.length(),l2=lower.length();
      const pole=V(index<2?-1:1,0,index%2?-.06:.06);
      function place(target){
        // Resolve the ankle first so plantar pitch never moves a planted paw.
        const sole=new T.Quaternion().setFromAxisAngle(Z,paw.rotation.z*.65);
        const end=target.clone().sub(restPad.clone().applyQuaternion(sole));
        const axis=end.clone().sub(hip);
        const d=Math.max(.008,axis.length());axis.normalize();
        const bend=pole.clone().addScaledVector(axis,-pole.dot(axis)).normalize();
        // Permit soft extension on a step down; the paw stays anchored.
        const stretch=Math.max(1,(d+.0005)/(l1+l2));
        const along=clamp((d*d+stretch*stretch*(l1*l1-l2*l2))/(2*d),0,d);
        const height=Math.sqrt(Math.max(0,(stretch*l1)**2-along**2));
        const knee=axis.multiplyScalar(along).addScaledVector(bend,height);
        const shin=end.clone().sub(hip).sub(knee);
        const q1=rotation(upper,knee),q2=rotation(lower,shin);
        a.quaternion.copy(q1);
        b.position.copy(knee).applyQuaternion(q1.clone().invert());
        b.quaternion.copy(q1).invert().multiply(q2);
        paw.position.copy(shin).applyQuaternion(q2.clone().invert());
        paw.quaternion.copy(q2).invert().multiply(sole);
        return {actual:target.clone()};
      }
      return {index,a,b,paw,foot,target:foot.clone(),phase:[0,.5,.5,0][index],place};
    });
    function update(t){
      blink(t,1);
      for(const [i,b] of tail.entries()){
        b.rotation.set(.088*Math.sin(2.27*t-i*.48),.054*Math.sin(2*t-i*.38),
          .035*Math.sin(3.1*t-.55*i),'ZXY');
      }
      for(const [i,b] of ears.entries()){
        const twitch=Math.max(0,Math.cos(t*1.7+i*2))**26;
        b.rotation.x=(i?1:-1)*.15*twitch;
        b.rotation.z=.045*Math.sin(3*t-i)-.16*twitch;
      }
      atlas.check(performance.now());
    }
    function turn(yaw,pitch,scan){
      // The old swivel gesture describes a full turn. Follow it with a
      // bounded glance so the fur cannot wrap around the neck.
      const look=scan ? .63*Math.sin(yaw):.87*Math.tanh(yaw);
      head.rotation.set(-.055*Math.sin(look*2),look-.12,pitch,'YXZ');
    }
    return {...base,anchor:joint('Muzzle','Head'),paws,turn,update};
  }

  const tail=joint('Tail','Body'),anchor=joint('BeakTip','Head');
  const wings=['L','R'].map((suffix,i)=>{
    const side=i?-1:1,arm=joint('Wing'+suffix,'Body'),fan=joint('Fan'+suffix,arm.name);
    const tip=joint('Tip'+suffix,fan.name),leg=joint('Leg'+suffix,'Body');
    const folded=new T.Quaternion().setFromEuler(new T.Euler(0,-side*1.42,.67,'ZYX'));
    return {arm,fan,tip,side,leg,folded};
  });
  function pose(t,{fly=0,stride=0,peck=0,startle=0,look=0}={}){
    const beat=34*t,step=Math.sin(t*12),open=smooth(fly);
    body.position.y=.018*Math.abs(step)*stride-.015*peck+.005*open*Math.sin(beat);
    body.rotation.z=-.18*open+.16*startle+.12*peck;
    head.rotation.set(.11*look,.26+.34*look,.063*Math.sin(t*3)+.19*peck+.13*startle,'YXZ');
    tail.rotation.z=.10*Math.sin(t*5)-.17*open;
    blink(t,1-startle);
    for(const {arm,fan,tip,side,leg,folded} of wings){
      const flap=-side*(.10+.91*Math.sin(beat));
      const extended=new T.Quaternion().setFromEuler(new T.Euler(flap,-side*.18,.08,'YXZ'));
      arm.quaternion.copy(folded).slerp(extended,open);
      arm.scale.set(1,.66+.34*open,.74+.26*open);
      fan.rotation.set(-side*.28*open*Math.sin(beat-.95),-side*.13*(1-open),.05*(1-open));
      tip.rotation.set(-side*.22*open*Math.sin(beat-1.6),-side*.05,.05*(1-open));
      leg.rotation.order='ZYX';
      leg.rotation.y=side*.88;
      leg.rotation.z=step*.49*side*stride-1.12*open;
    }
    atlas.check(performance.now());
  }
  function turn(yaw,pitch){
    head.rotation.y=.26+.45*Math.sin(yaw);
    head.rotation.z+=pitch;
  }
  return {...base,anchor,paws:[],pose,turn};
}
