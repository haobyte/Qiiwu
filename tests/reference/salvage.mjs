import * as T from 'three';
import {smooth} from './attack-timeline.mjs';
import {BREAK} from './palm-parry.mjs';

const up=new T.Vector3(0,1,0);
const frac=x=>x-Math.floor(x);
const random=i=>frac(Math.sin(i*17.13+4.77)*21378.35);

// Preserve every triangle and the original atlas. Split on the rigid parts of
// the rig, and break the central shell into six plates around its vertical axis.
export function partition(mesh,head){
  const g=mesh.geometry,{position,skinIndex,skinWeight}=g.attributes;
  const body=mesh.skeleton.bones.indexOf(head.parent);
  const owners=new Int16Array(position.count);
  for(let i=0;i<owners.length;i++){
    let best=0;
    for(let j=1;j<4;j++)if(skinWeight.getComponent(i,j)>skinWeight.getComponent(i,best))best=j;
    const joint=skinIndex.getComponent(i,best);
    owners[i]=joint===body ? -1-Math.floor((Math.PI+Math.atan2(position.getZ(i),position.getX(i)))*3/Math.PI)%6 : joint;
  }
  const batches=new Map();
  for(let i=0,n=g.index?.count??position.count;i<n;i+=3){
    const a=g.index?g.index.getX(i):i,b=g.index?g.index.getX(i+1):i+1,c=g.index?g.index.getX(i+2):i+2;
    const id=owners[b]===owners[c]?owners[b]:owners[a];
    if(!batches.has(id))batches.set(id,[]);
    batches.get(id).push(a,b,c);
  }
  return batches;
}

// The fragment buffers are owned by this performance. The live rig and
// texture remain untouched so a cancellation or a second show starts cleanly.
export function salvage(actor){
  const source=actor.root.getObjectByProperty('isSkinnedMesh',true);
  const material=new T.MeshStandardMaterial({map:source.material.map,roughness:.84,
    side:T.DoubleSide,transparent:true});
  material.forceSinglePass=true;
  const root=new T.Group(),parts=[];
  const batches=partition(source,actor.head);
  for(const [id,indices] of batches){
    const geometry=new T.BufferGeometry(), picked=new Map(), vertices=[];
    geometry.setIndex(indices.map(index=>{
      if(!picked.has(index)){picked.set(index,vertices.length);vertices.push(index);}
      return picked.get(index);
    }));
    for(const name of ['position','normal','uv']){
      const attr=source.geometry.attributes[name];
      if(!attr)continue;
      const data=new Float32Array(vertices.length*attr.itemSize);
      vertices.forEach((v,i)=>{
        for(let j=0;j<attr.itemSize;j++)data[i*attr.itemSize+j]=attr.getComponent(v,j);
      });
      geometry.setAttribute(name,new T.BufferAttribute(data,attr.itemSize));
    }
    geometry.computeBoundingBox();
    const center=geometry.boundingBox.getCenter(new T.Vector3());
    geometry.translate(-center.x,-center.y,-center.z);
    const piece=new T.Mesh(geometry,material);
    piece.castShadow=true;
    root.add(piece);
    parts.push({piece,center,head:source.skeleton.bones[id]===actor.head});
  }
  root.visible=false;
  let launched=false;
  function launch(creature,lake,edge,supportAt,aspect){
    launched=true;
    creature.parent.add(root);
    const size=creature.scale.x;
    const screenRight=edge?new T.Vector3(0,0,-1):new T.Vector3(1,0,0);
    const forward=edge?new T.Vector3(1,0,0):new T.Vector3(0,0,1);
    parts.sort((a,b)=>a.center.clone().applyQuaternion(creature.quaternion).dot(screenRight)
      -b.center.clone().applyQuaternion(creature.quaternion).dot(screenRight));
    parts.forEach((part,i)=>{
      const {piece,center,head}=part;
      const lane=2*(i+.5)/parts.length-1;
      const spread=lake?Math.min(2.47,1.68*aspect):Math.min(.59,aspect*.375);
      // Break up the line of joints on landing. Alternate foreground and
      // background positions within each side of the blast.
      const depthOrder=frac(i*.618+.12);
      const across=head ? .25*spread : spread*(lane*.86+.14*(2*random(i+27)-1));
      const depth=lake ? (head ? .36 : -1.51+1.94*depthOrder) : -.15+.21*depthOrder;
      part.start=center.clone().multiplyScalar(size).applyQuaternion(creature.quaternion).add(creature.position);
      part.end=creature.position.clone().addScaledVector(screenRight,across).addScaledVector(forward,depth);
      const floor=edge ? -.345 : -.358;
      part.end.y=lake ? Math.max(-.018,supportAt(part.end.x,part.end.z))
        : floor+(head ? .006 : .155*(1-depthOrder)**1.25);
      part.size=size;
      part.finalSize=size*(lake ? .9 : head ? .65 : .56);
      part.startRotation=creature.quaternion.clone();
      // Lay long segments along the ground. Compute contact against actual
      // vertices instead of the centre or a sphere around the leg.
      const dim=piece.geometry.boundingBox.getSize(new T.Vector3());
      const end=new T.Quaternion().setFromAxisAngle(up,random(i+9)*Math.PI*2);
      if(head){
        end.setFromEuler(new T.Euler(1.51,(edge?0:-Math.PI/2)+.32,.12,'YXZ'));
      }else if(dim.y>dim.x && dim.y>dim.z)end.multiply(new T.Quaternion().setFromAxisAngle(new T.Vector3(0,0,1),Math.PI/2));
      part.rotation=end;
      let base=Infinity;
      const pos=piece.geometry.attributes.position,v=new T.Vector3();
      for(let k=0;k<pos.count;k++)base=Math.min(base,v.fromBufferAttribute(pos,k).applyQuaternion(end).y);
      part.end.y-=base*part.finalSize;
      part.axis=new T.Vector3(random(i+18)-.5,random(i+22)-.5,random(i+40)-.5).normalize();
      const gravity=lake?9.81:3.85;
      const clearance=Math.max(0,part.end.y-part.start.y);
      const vy=Math.sqrt(2*gravity*clearance+((lake?1.42:.32)+(lake?1.68:.74)*random(i+2))**2);
      part.gravity=gravity;part.vy=vy;
      part.flight=(vy+Math.sqrt(vy*vy+2*gravity*(part.start.y-part.end.y)))/gravity;
    });
  }
  function update(p,water){
    const t=p.hit-BREAK;
    root.visible=p.fade>0;
    material.opacity=p.fade;
    for(const part of parts){
      const {piece,start,end,flight,gravity,vy}=part;
      const u=Math.min(1,t/flight),after=Math.max(0,t-flight);
      const bounceLength=flight*.29;
      const bounce=after<bounceLength ? gravity*.5*after*(bounceLength-after) : 0;
      const progress=.91*u+.09*smooth(after/.39);
      piece.position.lerpVectors(start,end,progress);
      piece.position.y=u<1 ? start.y+vy*t-.5*gravity*t*t : end.y+bounce;
      piece.scale.setScalar(T.MathUtils.lerp(part.size,part.finalSize,smooth(u)));
      piece.quaternion.slerpQuaternions(part.startRotation,part.rotation,u);
      piece.rotateOnAxis(part.axis,2*Math.PI*u+.28*Math.sin(after*24)*Math.exp(-after*9));
      if(u===1 && !part.landed){
        part.landed=true;
        water?.footfall(piece.position.x,piece.position.z,.58,gravity*flight-vy,1.7*(end.x-start.x),-1,0);
      }
    }
  }
  return {root,parts,get launched(){return launched;},launch,update,dispose(){
    root.removeFromParent();
    for(const {piece} of parts)piece.geometry.dispose();
    material.dispose();
  }};
}
