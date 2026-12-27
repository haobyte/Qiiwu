import assert from 'node:assert/strict';
import {RETURN} from './reference/palm-parry.mjs';
import {drawRicochet,REDIRECT_HIT,splashPoint} from './reference/ricochet.mjs';

// Track transformed CSS positions independently of a GPU, device scale or DOM.
function render(direction,age,lake=true,target={x:928,y:510},w=1280,h=720){
  const stack=[],flares=[],rings=[],rocks=[],lines=[];
  let a=1,b=0,c=0,d=1,x=0,y=0;
  function point(u,v){
    const p=[x+a*u+c*v,y+b*u+d*v];
    assert.ok(p.every(Number.isFinite));
    return p;
  }
  const gradient={addColorStop(at){assert(at>=0 && at<=1);}};
  const ctx={
    save(){stack.push([a,b,c,d,x,y]);},
    restore(){[a,b,c,d,x,y]=stack.pop();},
    translate(u,v){[x,y]=point(u,v);},
    rotate(r){
      const s=Math.sin(r),k=Math.cos(r);
      [a,b,c,d]=[a*k+c*s,b*k+d*s,c*k-a*s,d*k-b*s];
    },
    scale(u,v){a*=u;b*=u;c*=v;d*=v;},
    createLinearGradient(){return gradient;},createRadialGradient(){return gradient;},
    set globalAlpha(v){assert(v>=0 && v<=1);},
    set lineWidth(v){assert(v>0 && Number.isFinite(v));},
    beginPath(){},stroke(){},fill(){},moveTo(u,v){point(u,v);},
    lineTo(u,v){lines.push(point(u,v));},
    closePath(){rocks.push(point(0,0));},
    ellipse(u,v,r,s,angle,start,end){
      assert(r>0&&s>0);
      if(lake && age>=REDIRECT_HIT+.15)assert(end-start<Math.PI);
      rings.push(point(u,v));
    },
    arc(u,v,r){assert(r>0);flares.push(point(u,v));}
  };
  drawRicochet(ctx,{age,direction,lake,target},w,h);
  assert.equal(stack.length,0);
  return {flares,rings,rocks,lines};
}

assert.equal(REDIRECT_HIT,.82);
const hit=REDIRECT_HIT,empty={flares:[],rings:[],rocks:[],lines:[]};
for(const direction of ['center','perfect',undefined])assert.deepEqual(render(direction,.64),empty);
assert.deepEqual(render('down',.63,true,null),empty);
assert.deepEqual(render('down',.63,true,{x:NaN,y:1}),empty);
for(const [direction,target] of [['left',{x:90,y:340}],['right',{x:966,y:469}],['down',{x:621,y:660}]]){
  for(const lake of [true,false]){
    const frame=t=>render(direction,t,lake,target);
    assert.deepEqual(frame(RETURN-.001),empty);
    assert.deepEqual(frame(3.29),empty);
    const tip=t=>frame(t).flares[0];
    const remaining=t=>Math.hypot(tip(t)[0]-target.x,tip(t)[1]-target.y);
    assert(remaining(RETURN)>remaining(.53) && remaining(.53)>remaining(.70));
    assert(remaining(hit)<1e-6);
    assert.deepEqual(frame(hit+.31),frame(hit+.31));
    assert(frame(hit+.32).lines.length>10);
    for(let i=0;i<=200;i++)frame(i/60);
    if(!lake){
      const edge=frame(hit+.18).flares[0];
      assert(Math.abs(direction==='down'?edge[1]-720:edge[0]-(direction==='left'?0:1280))<1e-6);
    }
  }
}

const firstRock=t=>render('left',hit+t).rocks[0][1];
assert(firstRock(.15)<firstRock(0) && firstRock(.44)>firstRock(.15));
const peak=render('down',hit+.68);
assert(Math.min(...peak.lines.map(p=>p[1]))<510-200);
const crown=peak.flares.filter(([,y])=>y<510-110).map(([x])=>x);
assert(crown.length>50 && Math.max(...crown)-Math.min(...crown)>110);
assert(render('down',hit+2.1).rings.length>0);
const target={x:914,y:556};
for(let i=0;i<6;i++){
  const q=splashPoint(target,1280,720,i);
  assert.equal(q.delay,i*.09);
  assert(q.x>=target.x && q.x<1280 && q.y<=target.y);
  const rings=render('right',hit+q.delay,true,target).rings;
  assert(rings.some(([x,y])=>x===q.x && y===q.y));
  assert(rings.every(([x])=>x<=q.x+1e-6));
}
assert(splashPoint({x:1260,y:550},1280,720,5).x<1280);
const sweep=render('right',hit+.5,true,target);
assert(sweep.flares.filter(([x,y])=>x>target.x+120 && y<target.y-48).length>60);
for(const [w,h] of [[412,915],[1920,1080],[3440,1440]]){
  const target={x:w*.53,y:h*.88};
  const start=render('down',RETURN,true,target,w,h).flares[0];
  const end=render('down',hit,true,target,w,h).flares[0];
  assert(Math.hypot(start[0]-w/2,start[1]-h/2)<1e-6);
  assert(Math.hypot(end[0]-target.x,end[1]-target.y)<1e-6);
}
console.log('Reflected beam timing, rock arcs, water spray, ripple progression and edge sparks passed');
