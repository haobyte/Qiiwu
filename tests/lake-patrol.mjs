import assert from 'node:assert/strict';
import {patrolPose,patrolSpeed,lapLength} from './reference/lake-patrol.mjs';
import {clawImpact} from './reference/lake-impact.mjs';

const dt=.025;
let t=0,d=0;
while(d<lapLength*2){
  const before=patrolPose(d),speed=patrolSpeed(d);
  assert(speed>0 && speed<1.5);
  t+=dt;d+=dt*speed;
  const after=patrolPose(d);
  assert(before.position.distanceTo(after.position)<.05);
  assert(Math.cos(before.yaw-after.yaw)>.96);
}
assert(t/2>16 && t/2<20);
assert(patrolPose(0).position.distanceTo(patrolPose(lapLength).position)<1e-8);
const gentle=clawImpact(.25,.65,.3,0),quick=clawImpact(.25,3,.3,0);
assert(quick.height>gentle.height && quick.beads>gentle.beads);
console.log('Patrol lap (seconds)',t/2);
