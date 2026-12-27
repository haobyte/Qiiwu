import assert from 'node:assert/strict';
import {PerspectiveCamera} from 'three';
import {SHOW,cinematicFrame} from './reference/cinematic-timeline.mjs';
import {parryFrame,CONTACT,battleClock,battleExtension,EXTRA,GLASS_DURATION,MISS_AT,inspectGlass} from './reference/palm-parry.mjs';
import {redirectWater,redirectTarget} from './reference/battle-stage.mjs';
import {recordedCues} from './reference/parry-sound.js';

assert.equal(battleExtension({}),0);
const miss={palmID:1,hand:null};
assert.equal(parryFrame(miss,cinematicFrame(SHOW.fireAt)),null);
assert.equal(SHOW.end+battleExtension(miss),MISS_AT+GLASS_DURATION);
assert.equal(inspectGlass(0).near,0);
assert.equal(inspectGlass(2).near,1);
assert.equal(inspectGlass(4.99).near,0);
for(const direction of ['center','perfect','left','right','down']){
  const show={palmID:1,hand:{x:.46,y:.51,direction}};
  parryFrame(show,cinematicFrame(8));
  parryFrame(show,cinematicFrame(SHOW.fireAt));
  show.hand={x:.5,y:.5,direction:'center'};
  const side=['left','right','down'].includes(direction);
  assert.equal(battleExtension(show),side?0:EXTRA);
  const late=parryFrame(show,cinematicFrame(13.8,battleExtension(show)));
  assert.equal(late.direction,direction);
  assert.equal(late.broken,!side);
  assert.equal(late.diverted,side);
  assert.equal(cinematicFrame(14.02,battleExtension(show)).active,!side);
  const contact=SHOW.fireAt+CONTACT;
  assert.equal(battleClock(contact,direction),contact);
  assert(Math.abs(battleClock(15,direction)-(direction==='perfect'?14.34:15))<1e-8);
  assert(Math.abs(battleClock(contact+.5,direction)-contact-(direction==='perfect'?.06:.5))<1e-8);
}
const scheduled=[];
const context={currentTime:0,createBuffer(){return {duration:4.85,getChannelData:()=>new Float32Array(1)};},
  createBufferSource(){return {connect(){},start(t,x){scheduled.push(x);},
    playbackRate:{setValueAtTime(v,t){scheduled.push([v,t]);}}};}};
const sample=new DataView(new ArrayBuffer(4));
const bank=recordedCues(context,{charge:sample,parry:sample,miss:sample});
bank.parry(null,0,0,'perfect');
assert.deepEqual(scheduled,[[1/12,.02],[1,.74],0]);
bank.parry(null,0,1,'perfect');
assert(Math.abs(scheduled.at(-1)-.34)<1e-8);
for(const direction of ['right','down','left']){
  const camera=new PerspectiveCamera(45,16/9,.1,40);
  camera.position.set(0,1.7,6.6);camera.lookAt(0,.64,-3.7);camera.updateMatrixWorld();
  let hits=0,spray=0;
  const lake={camera,waterPoint:(x,z)=>({x,z}),impact(){hits++},footfall(){spray++}};
  const show={};
  for(const age of [.12,.78,.96,1.8,1.9,2.1]){
    const p={age,direction};redirectWater(show,p,lake,1280,720);
    assert(p.target.x>0&&p.target.x<1280&&p.target.y>0&&p.target.y<720);
    if(age<.82)assert.equal(hits,0);
  }
  assert.equal(hits,direction==='left'?0:direction==='right'?6:1);
  assert.equal(spray,direction==='left'?0:direction==='right'?18:12);
  const edge=redirectTarget(direction,null,1280,720);
  assert(Math.min(edge.x,1280-edge.x,720-edge.y)<=12);
}
console.log('Gesture latch, miss duration, perfect clock/audio and one-shot lake impulses passed');
