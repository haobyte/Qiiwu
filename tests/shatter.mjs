import assert from 'node:assert/strict';

// Record vector commands, not pixels. A missing clearRect or getImageData
// stub also guards against clearing the host canvas or sampling its contents.
globalThis.Path2D=class {
  constructor(source){this.ops=source?.ops.slice()??[];}
  moveTo(...p){this.ops.push(['M',...p]);}
  lineTo(...p){this.ops.push(['L',...p]);}
  closePath(){this.ops.push(['Z']);}
  rect(...p){this.ops.push(['R',...p]);}
  arc(...p){this.ops.push(['A',...p]);}
};
const {drawShatter,shatterFrame}=await import('./reference/shatter.mjs');
const near=(x,y)=>assert(Math.abs(x-y)<1e-9);
for(const age of [-1,NaN,4.95,5,100]){
  assert.equal(shatterFrame(age),null);
  drawShatter(null,1280,720,age);
}
assert.equal(shatterFrame(0).flash,1);
assert.equal(shatterFrame(.15).flash,0);
assert.deepEqual(shatterFrame(.8),shatterFrame(3.7));
for(let k=0;k<=96;k++){
  const t=k/120, frame=shatterFrame(t);
  for(const key of ['flash','alpha','ink'])assert(frame[key]>=0 && frame[key]<=1);
  if(k===0)continue;
  const closing=shatterFrame(4.95-t*1.25/.8);
  assert.equal(closing.flash,0);
  for(const key of ['t','alpha','front','ink'])near(closing[key],frame[key]);
  assert(frame.front>=shatterFrame((k-1)/120).front);
}

function addColorStop(...s){this.stops.push(s);}
function render(age,w=1600,h=900){
  const calls=[],grad=(...p)=>({p,stops:[],addColorStop});
  let saved;
  const ctx={
    globalAlpha:.44,globalCompositeOperation:'lighter',fillStyle:'orange',
    save(){assert(!saved);saved={...this};},
    restore(){assert(saved);Object.assign(this,saved);saved=null;},
    translate(x,y){calls.push(['translate',x,y]);},
    scale(x,y){calls.push(['scale',x,y]);},
    createLinearGradient:grad,createRadialGradient:grad,
    fill(path,rule){calls.push(['fill',path.ops,rule,this.globalAlpha,this.fillStyle]);},
    stroke(path){calls.push(['stroke',path.ops,this.lineWidth,this.globalAlpha,this.strokeStyle]);},
    fillRect(...p){calls.push(['rect',p,this.globalAlpha,this.fillStyle]);}
  };
  drawShatter(ctx,w,h,age);
  assert.equal(saved,null);
  assert.equal(ctx.globalAlpha,.44);
  assert.equal(ctx.globalCompositeOperation,'lighter');
  assert.equal(ctx.fillStyle,'orange');
  assert.deepEqual(calls[0],['translate',w*.5,h*.51]);
  assert.deepEqual(calls[1],['scale',Math.min(w,h)/1000,Math.min(w,h)/1000]);
  return calls;
}

const held=render(2);
assert.deepEqual(held,render(3.6));
assert.deepEqual(render(.32),render(.32));
assert(render(.32).length>held.length); // separate flying chips
const segments=calls=>calls.filter(([op])=>op==='stroke').reduce((sum,c)=>sum+c[1].length,0);
assert(segments(render(.15))<segments(render(.3)));
assert(segments(render(.3))<segments(held));
assert(segments(render(4.8))<segments(render(4.5)));
for(const [w,h] of [[720,1280],[1440,900],[2560,1080]]){
  const calls=render(1,w,h);
  const [,pane,rule]=calls.find(([op])=>op==='fill');
  assert.equal(rule,'evenodd');
  assert.equal(pane.at(-1)[0],'R');
  // The lip must clear the eye while retaining a fairly tight opening.
  const radii=pane.filter(([op])=>op==='M'||op==='L').map(([,x,y])=>Math.hypot(x,y));
  assert(radii.length>=20 && Math.min(...radii)>105 && Math.max(...radii)<170);
  for(const [op,path] of calls){
    if(op!=='fill' && op!=='stroke')continue;
    for(const [, ...values] of path)assert(values.every(Number.isFinite));
  }
}
console.log('Glass fracture, transparent aperture, fragment return and canvas state passed');
