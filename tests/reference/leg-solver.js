import * as THREE from 'three';

// All intermediate values are consumed synchronously. Only the actual foot
// position escapes a solve and needs independent storage for the caller.
const dir=new THREE.Vector3(),bend=new THREE.Vector3(),knee=new THREE.Vector3();
const rest=new THREE.Vector3(),axis=new THREE.Vector3();
export function solve(leg,target){
  dir.subVectors(target,leg.hip);const requested=dir.length();
  const dist=THREE.MathUtils.clamp(requested,Math.abs(leg.l1-leg.l2)+.0001,leg.l1+leg.l2-.0001);dir.normalize();
  bend.copy(leg.kneeBias).addScaledVector(dir,-leg.kneeBias.dot(dir));
  if(bend.lengthSq()<1e-8)bend.set(0,1,0).addScaledVector(dir,-dir.y);bend.normalize();
  const along=(leg.l1*leg.l1-leg.l2*leg.l2+dist*dist)/(2*dist);
  const rise=Math.sqrt(Math.max(0,leg.l1*leg.l1-along*along));
  knee.copy(leg.hip).addScaledVector(dir,along).addScaledVector(bend,rise);
  const actual=leg.hip.clone().addScaledVector(dir,dist);
  leg.a.quaternion.setFromUnitVectors(rest.copy(leg.upperRest).normalize(),axis.subVectors(knee,leg.hip).normalize());
  leg.b.position.copy(knee);leg.b.quaternion.setFromUnitVectors(rest.copy(leg.lowerRest).normalize(),axis.subVectors(actual,knee).normalize());
  return {reachError:Math.abs(requested-dist),footY:actual.y,actual};
}
