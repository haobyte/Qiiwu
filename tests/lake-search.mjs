import assert from 'node:assert/strict';
import {searchPose,searchFoot,patrolLook} from './reference/lake-search.mjs';

const level=()=>-.14;
const sample=t=>searchPose(t,level);
assert(sample(2.9).position.z>-.5 && sample(2.9).position.x<-1);
assert(sample(4.2).position.x>1 && sample(5.6).position.x<-.8);
assert(sample(6.8).track===1 && sample(6.8).walk===0);
assert(Math.abs(sample(6.8).position.z-1.96)<1e-6);
assert(sample(2.78).search>1 && sample(4.2).search<-1);
assert(patrolLook(.8)>.95 && patrolLook(1.9)<-.6);
let maxSpeed=0;
for(let i=1;i<=720;i++){
  const t=i/100, before=sample(t-.01), now=sample(t);
  maxSpeed=Math.max(maxSpeed,now.position.distanceTo(before.position)*100);
  assert(Math.abs(now.search-before.search)<.12);
  assert(Math.abs(now.yaw-before.yaw)<.04);
  for(const phase of [0,.5,.02,.52,.045,.545]){
    const leg={phase,foot:{x:.31,z:.23}};
    const a=searchFoot(t-.01,leg,2.2,level), b=searchFoot(t,leg,2.2,level);
    if(a.planted && b.planted)assert(a.point.distanceTo(b.point)<1e-8);
    assert(b.point.y>=level());
  }
}
assert(maxSpeed>2.5 && maxSpeed<3.5);
console.log('Lake approach, tracking, sweeps and planted anchors passed. Peak speed', maxSpeed);
