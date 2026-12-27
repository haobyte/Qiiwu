import assert from 'node:assert/strict';
import {idlePerformance,showPerformance,circuitLevel} from './reference/pack-performance.mjs';
import {notchFrame,NOTCH_CYCLE} from './reference/notch-behavior.mjs';
let previous=showPerformance(0),signs=new Set(),range=[],head=[];
for(let t=0;t<=11;t+=.01){
 const p=showPerformance(t);assert.ok(Object.values(p).every(Number.isFinite));
 assert.ok(Math.abs(p.side-previous.side)<.004,'Position snaps');
 assert.ok(Math.abs(p.bodyYaw-previous.bodyYaw)<.025,'Body heading snaps');
 if(t>7&&t<9.2){signs.add(Math.sign(p.velocity));range.push(p.side);}
 previous=p;
}
assert.equal(signs.size,2,'Close-up must change strafe direction');
assert.ok(Math.max(...range)-Math.min(...range)>.12);
assert.equal(showPerformance(10.1).walk,0,'Plant legs before the shot');
assert.ok(Math.abs(showPerformance(10.1).side)<1e-6);
for(let t=0;t<15;t+=.1)head.push(idlePerformance(t).headYaw);
assert.ok(Math.max(...head)-Math.min(...head)>1.5,'Head must look both ways independently');
let glow=[];for(let t=0;t<4;t+=.03)glow.push(circuitLevel(t,.8,true));
assert.ok(Math.max(...glow)-Math.min(...glow)>.4);
const before=notchFrame(10.6),half=notchFrame(11.0),after=notchFrame(11.41);
assert.ok(Math.abs(after.roll-before.roll)>6.2,'Complete one rotation');
assert.ok(half.tuck>.99&&half.scale>=.8&&half.scale<.81,'Tuck and shrink during flip');
assert.ok(after.tuck<1e-5&&Math.abs(after.scale-1)<1e-5,'Return to normal size');
for(let cycle=0;cycle<6;cycle++)assert.equal(notchFrame(12+cycle*NOTCH_CYCLE).gesture,'somersault');
assert.equal(notchFrame(4).gesture,'turret-scan');
assert.equal(notchFrame(4+NOTCH_CYCLE).gesture,'paw-wave');
console.log(JSON.stringify({independentHeadScan:true,circuitPulses:true,approachContinuous:true,closeupReverses:true,plantsBeforeFire:true,fullSomersault:true,tuckAndRecover:true,threeNotchGestures:true}));
