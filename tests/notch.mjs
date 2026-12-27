import assert from 'node:assert/strict';
import {notchFrame,notchViewport,NOTCH_CYCLE,manualFlipFrame,MANUAL_FLIP_DURATION} from './reference/notch-behavior.mjs';

const cutout={left:64,top:0,width:185,height:32},size={width:60,height:44};
let maxVelocity=0,watchSamples=0,restSamples=0;
for(let t=0;t<NOTCH_CYCLE*2;t+=.01){
  const a=notchFrame(t),b=notchFrame(t+.001),v=notchViewport(a,cutout,size);
  assert.ok(v.left>=0&&v.left+v.width<=313,'Pet escapes transparent drawing area');
  if(a.side===b.side){
    maxVelocity=Math.max(maxVelocity,Math.abs(b.offset-a.offset)/.001);
    assert.ok(Math.abs(b.yaw-a.yaw)<.004,'Turn snaps to the opposite direction');
    assert.ok(Math.abs(b.crouch-a.crouch)<.0005,'Body height jumps');
  }else assert.ok(a.hidden,'Changing doorway must happen out of sight');
  if(['watch','look'].includes(a.phase)){
    assert.equal(a.walk,0);if(a.phase===b.phase)assert.equal(a.offset,b.offset);watchSamples++;
  }
  if(a.hidden){
    assert.ok(v.left>=cutout.left&&v.left+v.width<=cutout.left+cutout.width);
    restSamples++;
  }
}
assert.ok(maxVelocity<23,'Excursion moves too fast');
assert.ok(watchSamples>1500&&restSamples>1000,'Missing substantial observation/rest time');
assert.equal(notchFrame(3).side,-notchFrame(3+NOTCH_CYCLE).side);
console.log(JSON.stringify({continuousTurns:true,continuousBodyHeight:true,stationaryObservation:true,
  restFullyOccluded:true,alternatesDoorwayWhileHidden:true,maxVelocity,watchSamples,restSamples}));

for(const start of [0,4,11.7,15.2,20.2,24,30,42,50]){
 const from=notchFrame(start);let previous=manualFlipFrame(0,from);
 assert.equal(previous.offset,from.offset);
 for(let t=.01;t<=MANUAL_FLIP_DURATION;t+=.01){
  const next=manualFlipFrame(t,from),v=notchViewport(next,cutout,size);
  assert.ok(v.left>=0&&v.left+v.width<=313);
  assert.equal(next.side,from.side);
  assert.ok(Math.abs(next.offset-previous.offset)<2.3,'Manual exit teleports');
  assert.ok(next.scale>=.8&&next.scale<=1);
  previous=next;
 }
 assert.ok(Math.abs(Math.sin(previous.roll))<.001&&previous.tuck===0);
}

for(let t=0;t<NOTCH_CYCLE*2;t+=.01){
 const n=notchFrame(t,false);
 assert.equal(n.gesture,null);
 assert.equal(n.roll,0);
 assert.equal(n.paw,0);
 assert(Math.abs(n.headOffset)<.3);
 const rect=notchViewport(n,cutout,size);
 assert(rect.left>=0 && rect.left+rect.width<=313);
}
console.log('Quiet notch loop has no flips or turret gestures');
