import assert from 'node:assert/strict';
import {createCuriosity} from './reference/patrol-curiosity.mjs';

function seeded(){
  let state=32;
  return ()=>((state=1664525*state+1013904223>>>0)/2**32);
}
const near=(a,b)=>assert(Math.abs(a-b)<1e-8,`${a} differs from ${b}`);
const start={clock:-1.35,look:0,speed:1,attention:0};
for(const lake of [false,true]){
  const period=lake?98:50;
  const clear=lake?[[36,51],[58,69],[72,77],[80,90]]:[[10,22],[25,32],[35,47]];
  const controller=createCuriosity(seeded());
  const stops=[[],[],[],[]];
  let last=start;
  const dt=1/60;
  while(last.clock<period*stops.length){
    const p=controller.advance(last.clock,dt,lake);
    assert(p.clock>=last.clock-1e-10 && p.clock-last.clock<=dt+1e-10);
    assert(p.speed>=0 && p.speed<=1 && p.attention===1-p.speed);
    assert(Math.abs(p.speed-last.speed)<4*dt && Math.abs(p.look-last.look)<6*dt);
    if(p.attention>0){
      const t=p.clock%period;
      assert(clear.some(([a,b])=>t>=a && t<b),'Unexpected stop at '+t);
      assert.deepEqual(controller.advance(p.clock,0,lake),p,'Freezing a glance keeps the same head angle');
    }
    if(!p.speed){
      const lap=stops[Math.floor(p.clock/period)];
      if(last.speed)lap.push(p.clock%period);
      else assert.equal(p.clock,last.clock,'No drift during a stop');
    }
    last=p;
  }
  for(const [i,lap] of stops.entries()){
    assert(lap.length>=(lake?2:1) && lap.length<=(lake?3:2));
    if(i)assert.notDeepEqual(lap,stops[i-1]);
  }
  for(const back of [false,true]){
    const glance=createCuriosity(()=>back?0:.99);
    let p=start,first=0,opposite=false,overShoulder=false;
    do {
      p=glance.advance(p.clock,dt,lake);
      if(p.speed===0){
        if(!first)first=p.look;
        if(first*p.look<0)opposite=true;
        if(p.look*(lake?-1:1)>Math.PI/2)overShoulder=true;
      }
    }while(p.clock<period && (!first || p.speed===0));
    assert.equal(opposite,!back,'Look both ways on a short survey');
    assert.equal(overShoulder,back,'A full look back turns toward the viewer');
  }

  // Different display rates and dropped frames follow the same schedule.
  const slow=createCuriosity(seeded()),fast=createCuriosity(seeded());
  let a=start,b=start;
  for(let i=0;i<period*20;i++){
    a=slow.advance(a.clock,.125,lake);
    for(let j=0;j<15;j++)b=fast.advance(b.clock,1/120,lake);
    for(const key of Object.keys(start))near(a[key],b[key]);
  }
}

for(const reason of ['reset','seek','switch']){
  const controller=createCuriosity(()=>0);
  const p=controller.advance(0,12,false);
  assert.equal(p.speed,0);
  if(reason==='reset')controller.reset();
  const clock=reason==='seek'?start.clock:p.clock;
  assert.deepEqual(controller.advance(clock,.05,reason==='switch'),
    {clock:clock+.05,speed:1,look:0,attention:0},reason+' clears a previous glance');
}
console.log('Patrol pauses, glances, frame-rate independence and resets passed');
