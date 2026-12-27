import assert from 'node:assert/strict';
import {legs as pawLayout} from './reference/cat.mjs';
import {Vector3} from 'three';
import {patrolPose, patrolFoot, patrolCycle, patrolSpeed, lapLength} from './reference/lake-patrol.mjs';
import {clawImpact} from './reference/lake-impact.mjs';

const legs=pawLayout;
const foot=(d,leg)=>patrolFoot(d,leg,2.2,()=>-.13);
const dt=.025;
let stances=0,contacts=0,t=0,d=0;
const prior=legs.map(leg=>foot(0,leg));
const toe=prior.map(f=>f.point);
const entries=legs.map(()=>[]);
while(d<lapLength*2){
  t+=dt;d+=dt*patrolSpeed(d);
  legs.forEach((leg,i)=>{
    const next=foot(d,leg),old=prior[i];
    if(old.planted && next.planted){
      assert.ok(next.point.distanceTo(old.point)<1e-8,'stance slides');
      stances++;
    }
    if(old.point.y>0 && next.point.y<=0){
      const u=old.point.y/(old.point.y-next.point.y);
      const entry=old.point.clone().lerp(next.point,u);
      const stride=Math.hypot(entry.x-toe[i].x,entry.z-toe[i].z);
      const velocity=next.point.clone().sub(old.point).divideScalar(dt);
      entries[i].push(clawImpact(stride,-velocity.y,velocity.x,velocity.z));
      contacts++;
    }
    if(next.planted)toe[i]=next.point;
    prior[i]=next;
  });
}
assert.ok(t/2>16 && t/2<20,'running lap duration');
assert.ok(stances>1000 && contacts>50*legs.length);
assert.ok(patrolPose(0).position.distanceTo(patrolPose(lapLength).position)<1e-8);
assert.ok(Math.abs(patrolPose(0).yaw-patrolPose(lapLength).yaw)<1e-8);
assert.ok(Number.isInteger(patrolCycle(lapLength)),'gait must close at the seam');
for(const leg of legs)for(const distance of [-.16,-.001,0,.001,.19]){
  assert.ok(foot(distance,leg).point.distanceTo(foot(distance+lapLength,leg).point)<1e-7);
}
for(const steps of entries){
  const sorted=steps.slice().sort((a,b)=>a.stride-b.stride);
  const short=sorted[2],long=sorted.at(-3);
  assert.ok(short.stride+.15<long.stride,'each claw varies its reach');
  assert.ok(short.beads+3<long.beads && short.height*1.32<long.height && short.waveRadius<long.waveRadius);
}
const gentle=clawImpact(.25,.65,.3,0),quick=clawImpact(.25,3,.3,0);
assert.ok(quick.height>gentle.height && quick.beads>gentle.beads,'entry speed at equal stride');
const strides=entries.flat().map(hit=>hit.stride);
console.log(JSON.stringify({lapSeconds:+(t/2).toFixed(2),worldLockedStances:stances,waterCrossings:contacts,
  strideMeters:[Math.min(...strides),Math.max(...strides)],testedLegs:entries.length}));
