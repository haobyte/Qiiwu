import assert from 'node:assert/strict';
import * as T from 'three';
import {bindBeam,performanceAt} from './reference/beam.js';
import {attackFrame,ATTACK} from './reference/attack-timeline.mjs';

assert.equal(ATTACK.end,5.55);
for (const [t,phase] of [[0,'lock'],[.75,'charge'],[3.30,'flash'],[3.48,'fire'],[3.78,'impact'],[4.35,'recover'],[5.55,'walk']])
  assert.equal(attackFrame(t).phase,phase);
assert(attackFrame(3.29).tracking && !attackFrame(3.30).tracking);
const box={left:0,top:0,width:1400,height:900};
const notch={left:604,top:0,width:192,height:30};
for (const lake of [false,true]) {
  const show=t=>performanceAt(t+(lake?7:0),true,lake,lake?null:notch,box);
  assert.equal(show(9.6).frame.phase,'charge');
  assert(show(10.55).frame.beam>.5);
  assert.equal(show(10.8).cinema.white,1);
  assert.equal(show(11.6).motion,null);
  assert.equal(show(13).cinema.white,0);
}
const root=new T.Group(),head=new T.Group();
head.name='Pivot';
head.rotation.y=.15;
root.add(head);
const rest=head.quaternion.clone();
assert.equal(bindBeam(root,{joint:'missing',origin:[0,0,0]}),null);
assert.equal(bindBeam(root,{joint:'Pivot',origin:[0,NaN,0]}),null);
const beam=bindBeam(root,{joint:'Pivot',origin:[.12,0,0]});
const camera=new T.OrthographicCamera(-.7,.7,.45,-.45,.01,20);
camera.position.set(0,0,3);
camera.updateMatrixWorld();
const effect=performanceAt(2.5,false,false,null,box);
const right=beam.pose(effect,camera,box,{x:1200,y:450},beam.yaw);
assert(right.x>700 && Math.abs(right.y-450)<1);
beam.reset();
assert(head.quaternion.equals(rest));
const left=beam.pose(effect,camera,box,{x:100,y:450},beam.yaw);
assert(left.x<700 && Math.abs(left.y-450)<1);
beam.reset();
assert(head.quaternion.equals(rest));
console.log('Beam timing, show synchronization, joint tracking and restoration passed');
