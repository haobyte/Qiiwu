import assert from 'node:assert/strict';
import {Group,Object3D,Scene} from 'three';
import {makeRipples} from './reference/ripples.js';
import {makeStage} from './reference/stage.js';
import {attackFrame} from './reference/attack-timeline.mjs';
import {cinematicFrame} from './reference/cinematic-timeline.mjs';
import {parryFrame,EXTRA} from './reference/palm-parry.mjs';
import {createAttackVFX} from './reference/attack-vfx.js';

// Count actual backing-store writes and draw calls, including during quiet frames.
const stats={writes:0,contexts:0,clears:0,draws:0};
let width,height,transform;
const gradient={addColorStop(){}};
const ctx={
  setTransform(...values){transform=values;},
  clearRect(x,y,w,h){
    assert.equal(x+y,0);
    assert.equal(Math.round(w*transform[0]),width);
    assert.equal(Math.round(h*transform[3]),height);
    stats.clears++;
  },
  save(){},restore(){},translate(){},scale(){},rotate(){},clip(){},
  beginPath(){},closePath(){},moveTo(){},lineTo(){},arc(){},setLineDash(){},
  quadraticCurveTo(){},bezierCurveTo(){},createLinearGradient:()=>gradient,createRadialGradient:()=>gradient,
  fill(){stats.draws++;},fillRect(){stats.draws++;},stroke(){stats.draws++;}
};
globalThis.Path2D=class {moveTo(){}lineTo(){}closePath(){}rect(){}arc(){}};
const canvas={
  style:{},set width(x){width=x;stats.writes++;},set height(y){height=y;stats.writes++;},
  getContext(kind){assert.equal(kind,'2d');stats.contexts++;return ctx;}
};
globalThis.document={createElement:()=>canvas,body:{appendChild(){}}};
const effects=makeRipples(),attack=createAttackVFX(effects);
const renderer={setViewport(){},setScissorTest(){},clear(){},render(){}};
const creature=new Group(),bird={anchor:new Object3D(),pose(){}};
creature.add(bird.anchor);
const stage=makeStage(renderer,new Scene(),creature,effects);
const eye={x:80,y:25},target={x:700,y:520},pose={...eye,yaw:0,size:40};
function resize(w,h,d){
  globalThis.innerWidth=w;globalThis.innerHeight=h;
  effects.resize(w,h,d);
}
function idle(){assert.deepEqual([width,height,canvas.style.display],[1,1,'none']);}
function painted(d=1.5){
  assert.deepEqual([width,height,canvas.style.display],
    [Math.round(innerWidth*d),Math.round(innerHeight*d),'block']);
  assert.deepEqual(transform,[d,0,0,d,0,0]);
}

resize(1728,1117,1.5);
for(let i=0;i<180;i++){
  attack.draw(attackFrame(-1),eye,target);
  effects.draw(eye,null,0,-1,44);
  stage.draw(bird,pose,false);
}
idle();
assert.deepEqual(stats,{writes:2,contexts:0,clears:0,draws:0});
effects.draw(eye,target,.4,-.3,44);
painted();
assert(stats.draws>0);
effects.draw(eye,target,0,.2,44);
assert.equal(stats.clears,1);
attack.clear();
idle();
const quiet={...stats};
for(const t of [0,2,6.5,7.5]){
  const show=cinematicFrame(t);
  attack.draw(attackFrame(show.attackTime),eye,target,1,show);
}
assert.deepEqual(stats,quiet,'No 2D overlay during a plain approach');
for(const t of [0,2,3.65,4.2]){
  const prior=stats.draws;
  attack.draw(attackFrame(t),eye,target);
  painted();
  assert(stats.draws>prior);
}
attack.draw(attackFrame(4.5),eye,target);
idle();
function entrance(t){
  const frame=cinematicFrame(t);
  attack.draw(attackFrame(frame.attackTime),eye,target,1,frame);
}
entrance(10.8);
painted();
const flash={...stats};
entrance(11);
assert.deepEqual(stats,flash,'Reuse the opaque flash');
entrance(11.6);
assert(stats.draws>flash.draws);
entrance(13.5);
idle();
const show={palmID:1,hand:{x:.5,y:.4,direction:'center'}};
for(const t of [9,10.6,11.5,12.8,13.58,14.5,21]){
  const frame=cinematicFrame(t,EXTRA),block=parryFrame(show,frame);
  attack.draw(attackFrame(frame.attackTime),eye,target,1,frame,block);
  if(t<14)painted();else idle();
}

// The glass stays still over the moving actor. Resize, repair and cancellation
// all invalidate that retained image, including a second show at the same age.
function glass(age){attack.draw(attackFrame(-1),eye,target,1,{active:true,glassAge:age});}
glass(1);
painted();
const held={...stats};
resize(1728,1117,1.5);
for(let i=0;i<100;i++)glass(1.1+i/50);
assert.deepEqual(stats,held);
resize(1440,900,1.35);
glass(2);
painted(1.35);
assert(stats.draws>held.draws);
const repaired=stats.draws;
glass(4.5);
assert(stats.draws>repaired);
glass(4.99);
idle();
glass(2);
painted(1.35);
attack.clear();
idle();

const run=stage.start({},eye);
const step=dt=>stage.perform(bird,{hits:[1,2,3],reach:.45},run,dt,true);
step(1);step(1);
idle();
step(1);step(.2);
painted(1.35);
step(2.5);
idle();
console.log('Lazy effect canvas, full density, held glass, bird impacts and cleanup passed');
