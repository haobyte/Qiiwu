import assert from 'node:assert/strict';
import {GAIT, legStep} from './reference/gait.mjs';
import {SHOW, cinematicFrame} from './reference/cinematic-timeline.mjs';
import {legs} from './reference/cat.mjs';
const phases=legs.map(leg=>leg.phase);
let minSupport=4, maxLift=0;
for(let i=0;i<1000;i++){
  const t=i/1000*GAIT.period;
  const feet=phases.map(p=>legStep(t,p,1));
  minSupport=Math.min(minSupport,feet.filter(f=>f.planted).length);
  for(const f of feet){
    for(const k of ['x','y','side','curl']) assert(Number.isFinite(f[k]));
    if(f.planted) assert.equal(f.y,0);
    maxLift=Math.max(maxLift,f.y);
  }
}
assert(minSupport>=2);
assert(maxLift>.05);
for(const t of [0,GAIT.period*GAIT.stance]){
  const a=legStep(t-1e-7,0,1), b=legStep(t+1e-7,0,1);
  assert(Math.hypot(a.x-b.x,a.y-b.y)<1e-5);
}
assert(!cinematicFrame(1).bodyVisible && cinematicFrame(1).sfxGain>0);
assert(cinematicFrame(0).musicGain===.025);
assert(cinematicFrame(1).musicGain<cinematicFrame(6).musicGain);
assert(cinematicFrame(6).musicGain<cinematicFrame(10).musicGain);
assert(cinematicFrame(13).musicGain===0 && cinematicFrame(SHOW.end).musicGain===0);
assert(cinematicFrame(SHOW.whitePeak).white>.99);
assert(!cinematicFrame(SHOW.end).active);
console.log(JSON.stringify({gaitSupport:minSupport,maxLift,continuousGait:true,cinematicTimeline:true}));
