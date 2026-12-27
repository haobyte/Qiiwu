import {Vector3} from 'three';

// Optional glTF extras. A cycle's travel is in model units, before fitting.
// Unannotated models keep the original patrol and animation speeds.
export function walkSpeed(distance,seconds,scale){
  if(!Number.isFinite(distance)||!Number.isFinite(seconds)||seconds<=0)return null;
  const speed=distance*scale/seconds;
  return speed>=.01&&speed<=4 ? speed : null;
}

export function contactPoints(scene){
  const points=[];
  scene.traverse(node=>{
    const p=node.userData.qiiwu?.footContact;
    if(points.length>=24 || !Array.isArray(p) || p.length!==3 ||
       !p.every(n=>Number.isFinite(n)&&Math.abs(n)<1e4))return;
    points.push({node,local:new Vector3(...p),world:new Vector3(),last:new Vector3(),valid:false});
  });
  return points;
}

export function waterSteps(points,lake,dt){
  let hits=0;
  for(const [index,p] of points.entries()){
    const world=p.world.copy(p.local).applyMatrix4(p.node.matrixWorld);
    const last=p.last;
    if(dt>0&&p.valid&&last.y>0&&world.y<=0){
      const u=last.y/(last.y-world.y),dx=world.x-last.x,dz=world.z-last.z;
      if(lake.footfall(last.x+dx*u,last.z+dz*u,.39,(last.y-world.y)/dt,dx/dt,dz/dt,index)) hits++;
    }
    last.copy(world);
    p.valid=dt>0;
  }
  return hits;
}
