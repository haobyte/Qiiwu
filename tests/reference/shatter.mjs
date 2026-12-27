// Glass and LCD damage in screen space. The hole is transparent from the
// outset, so the underlying WebGL scene never needs to be sampled or erased.
const turn = 2 * Math.PI;
const polar = (angle, length) => [Math.cos(angle)*length, Math.sin(angle)*length];
const mix = (a, b, p) => [a[0]+(b[0]-a[0])*p, a[1]+(b[1]-a[1])*p];
const smooth = x => x<=0 ? 0 : x>=1 ? 1 : x*x*(3-2*x);

// Fixed coordinates in thousandths of the short screen edge. Build the
// branching network once. Adjacent pieces meet at the same fracture tips.
function pattern(){
  let seed=14747;
  const rand=()=>((seed=Math.imul(seed,1664525)+1013904223>>>0)/4294967296);
  const spread=()=>rand()*2-1;
  const seams=[], faces=[], rim=[], chips=[], bleeds=[];
  function split(points,a,b,depth){
    if(!depth){points.push(b);return;}
    const m=mix(a,b,.5+spread()*.17), k=spread()*.092;
    m[0]+=(a[1]-b[1])*k; m[1]+=(b[0]-a[0])*k;
    split(points,a,m,depth-1);
    split(points,m,b,depth-1);
  }
  function seam(a,b,weight,delay=0){
    const length=Math.hypot(b[0]-a[0],b[1]-a[1]);
    const start=Math.hypot(...a);
    const line=[a];
    split(line,a,b,Math.max(1,Math.ceil(Math.log2(length/9))));
    seams.push({line,weight,start:start+delay,length});
    return line;
  }
  const n=23;
  const spokes=Array.from({length:n},(_,i)=>{
    const angle=(i+spread()*.26)*turn/n;
    return [133,175,247,377,572,912,1500].map((radius,j)=>
      polar(angle+spread()*.066,radius*(1+spread()*(j===0?.115:.135))));
  });
  for(const [i,spoke] of spokes.entries()){
    const next=spokes[(i+1)%n];
    const end=i%3===0 ? 6 : 2+Math.floor(rand()*4);
    for(let j=0;j<end;j++){
      const a=spoke[j], b=spoke[j+1], c=next[j];
      const radial=seam(a,b,j<2||i%3===0?2:1);
      if(j>0 && rand()<[0,.79,.42,.23,.08,0][j]){
        seam(a,c,1,21);
        if(rand()<.46)seam(a,next[j+1],0,34);
      }
      if(rand()<.72){
        const fork=radial[radial.length>>1], angle=Math.atan2(fork[1],fork[0]);
        const [dx,dy]=polar(angle+(.24+rand()*.73)*Math.sign(spread()),(30+rand()*60)*(1+j*.35));
        const branch=seam(fork,[fork[0]+dx,fork[1]+dy],1,18);
        const p=branch[branch.length>>1];
        seam(p,[p[0]+dx*.26+dy*.23,p[1]+dy*.26-dx*.23],0,30);
      }
    }
    // The edge is chipped, with a few longer wedges still clinging to it.
    const [a,b]=spoke, c=next[0];
    const nick=mix(mix(a,c,.38+rand()*.32),[0,0],spread()*.09);
    rim.push(a,nick);
    faces.push([a,nick,mix(a,b,.28+rand()*1.19)], [nick,c,mix(c,next[1],rand()*.9)]);
    if(i%3!==0)faces.push([a,mix(a,b,.25),mix(b,spoke[2],rand()*.8)]);
    for(let k=0;k<3;k++){
      const bearing=Math.atan2(a[1],a[0])+spread()*.22;
      const size=k===0 ? 23+rand()*37 : 3+rand()*14;
      const [vx,vy]=polar(bearing,250+rand()*610);
      chips.push({x:a[0]*(k?1:.56),y:a[1]*(k?1:.56),vx,vy,size,
        angle:bearing,spin:spread()*17,delay:.068+rand()*.23,gravity:2260+rand()*970});
    }
  }
  for(const i of [3,10,15]){
    const [x,y]=spokes[i][i===10?2:1];
    const r=i===3?22:i===15?13:7;
    const drops=Array.from({length:17},()=>{
      const [dx,dy]=polar(rand()*turn,r*(.44+rand()**2*1.15));
      return [x+dx,y+dy,r*(.06+rand()**2*.47)];
    });
    bleeds.push({x,y,r,drops});
  }
  // Thin fractured bevels right at the lip, broader, gently tilted panes
  // farther out. Crossing a cut changes how much sky each pane reflects.
  const pieces=[];
  for(const [i,a] of rim.entries()){
    const b=rim[(i+1)%rim.length];
    const c=mix(a,b,rand()), tip=mix(c,[0,0],-.03-rand()*.22);
    pieces.push([a,b,tip]);
    seam(a,tip,1);seam(b,tip,0);
    if(i%2===0){
      const j=i/2, here=spokes[j], next=spokes[(j+1)%n];
      for(let k=0;k<3;k++){
        if(k>0 && rand()<.42)continue;
        const p=here[k], q=next[k], v=here[k+1], u=next[k+1];
        pieces.push([p,q,v],[v,q,u]);
        seam(q,v,k===0?1:0);
        if(rand()<.52)seam(v,u,1);
      }
    }
  }
  return {rim,faces,seams,chips,bleeds,pieces};
}
const glass=pattern();

// Advance the same paths backwards during repair, including the trajectories
// of falling fragments. This also works if the display skips a frame.
let heldGlass;
export function shatterFrame(age){
  if(!(age>=0 && age<4.95))return null;
  const t=age<3.7 ? Math.min(.8,age) : Math.min(.8,.8*(4.95-age)/1.25);
  if(t===.8 && heldGlass)return heldGlass;
  const frame={t,flash:age<.15 ? 1-smooth(age/.15) : 0, alpha:smooth(t/.095),
    front:115+1490*smooth((t-.085)/.565), ink:smooth((t-.23)/.31)};
  // A stable key allows the effect layer to keep the finished cracks in place.
  if(t===.8)heldGlass=Object.freeze(frame);
  return frame;
}

function polygon(path,points){
  path.moveTo(...points[0]);
  for(let i=1;i<points.length;i++)path.lineTo(...points[i]);
  path.closePath();
}

function fracturePaths(front){
  const rim=new Path2D();
  polygon(rim,glass.rim);
  const pane=new Path2D(rim);
  pane.rect(-350,-350,700,700);
  const panes=Array.from({length:5},()=>new Path2D());
  for(const [i,points] of glass.pieces.entries()){
    if(Math.hypot(...points[0])<front)polygon(panes[i%panes.length],points);
  }
  const facets=Array.from({length:5},()=>new Path2D());
  for(const [i,face] of glass.faces.entries())polygon(facets[i%facets.length],face);
  const paths=[new Path2D(),new Path2D(),new Path2D()];
  for(const {line,weight,start,length} of glass.seams){
    if(front<=start)continue;
    const path=paths[weight], last=line.length-1;
    const progress=Math.min(last,(front-start)*last/length);
    path.moveTo(...line[0]);
    for(let i=1;i<=progress;i++)path.lineTo(...line[i]);
    const j=Math.floor(progress);
    if(j<last)path.lineTo(...mix(line[j],line[j+1],progress-j));
  }
  return {rim,pane,panes,facets,paths};
}
// Reuse the complete network through the close-up. Path2D is only available
// in the WebKit target, not during numerics-only imports in Node.
const settled=typeof Path2D==='function'?fracturePaths(1605):null;

function fracture(ctx,{front,alpha}){
  const {rim,pane,panes,facets,paths}=settled && front===1605 ? settled : fracturePaths(front);
  const shade=ctx.createRadialGradient(0,0,106,0,0,347);
  shade.addColorStop(0,'#001321d9');shade.addColorStop(.25,'#28466040');
  shade.addColorStop(.5,'#7abde81c');shade.addColorStop(1,'#85c9ff00');
  ctx.globalAlpha=alpha;ctx.fillStyle=shade;ctx.fill(pane,'evenodd');
  const tints=['#09233d1b','#c8f5ff12','#2046661b','#d6f5ff25','#8da2c412'];
  for(const [i,path] of panes.entries()){
    ctx.fillStyle=tints[i];ctx.fill(path);
  }
  // Two sides of a cut catch opposite light. Keep even the finest cracks
  // legible on a white desktop without a broad dark overlay.
  for(const [i,path] of paths.entries()){
    ctx.globalAlpha=alpha*(.39+i*.23);
    ctx.strokeStyle='#071526';ctx.lineWidth=[1.1,1.65,2.8][i];ctx.stroke(path);
    const dy=-.35-i*.32;
    ctx.translate(.44,dy);
    ctx.lineWidth=.62+i*.35;ctx.strokeStyle='#efffff';ctx.stroke(path);
    ctx.translate(-.44,-dy);
  }
  ctx.globalAlpha=alpha;
  ctx.lineWidth=6;ctx.strokeStyle='#061425cc';ctx.stroke(rim);
  for(const [i,facet] of facets.entries()){
    ctx.fillStyle=['#c2f5ff75','#081b3380','#c9f6ff29','#baeaff40','#05162455'][i];
    ctx.fill(facet);
  }
  const glint=ctx.createLinearGradient(-74,-140,72,140);
  for(const [p,color] of [[0,'#60849f'],[.11,'#ecffff'],[.32,'#95b2c4'],[.54,'#3f6580'],
                         [.68,'#dcffff'],[.84,'#e1fcff'],[1,'#81b7cc']])glint.addColorStop(p,color);
  ctx.lineWidth=2.8;ctx.strokeStyle=glint;ctx.stroke(rim);
  ctx.translate(-.9,1.5);
  ctx.lineWidth=1.2;ctx.strokeStyle='#ffffffef';ctx.stroke(rim);
  ctx.translate(.9,-1.5);
}

function lcd(ctx,ink){
  if(ink<=0)return;
  for(const {x,y,r,drops} of glass.bleeds){
    ctx.translate(x,y);
    const length=Math.sign(y)*r*12*ink;
    ctx.globalAlpha=.73*ink;
    for(const [i,color] of ['#251737','#59ffef','#f5409c','#080515','#6da2ff'].entries()){
      ctx.fillStyle=color;
      ctx.fillRect(i*2.1-r*.28,0,i===3?2.3:1,length*(1-.12*(i*3%5)));
    }
    const bleed=new Path2D();
    bleed.arc(0,0,r*ink,0,turn);
    for(const [u,v,s] of drops){
      bleed.moveTo(u-x+s*ink,v-y);
      bleed.arc(u-x,v-y,s*ink,0,turn);
    }
    ctx.globalAlpha=.89*ink;
    ctx.strokeStyle='#72def4';ctx.lineWidth=1.4;ctx.stroke(bleed);
    ctx.translate(.9,.72);
    ctx.globalAlpha=ink;ctx.fillStyle='#080611';ctx.fill(bleed);
    ctx.translate(-x-.9,-y-.72);
  }
}

function fragments(ctx,t){
  for(const {x,y,vx,vy,size,angle,spin,delay,gravity} of glass.chips){
    const u=t-delay;
    if(u<0 || u>=.50)continue;
    const a=angle+spin*u, k=size*(.84+u*.74);
    const dx=Math.cos(a),dy=Math.sin(a), sx=x+vx*u,sy=y+vy*u+gravity*u*u;
    const edge=k*.52*Math.cos(spin*1.88*u);
    const shard=new Path2D();
    shard.moveTo(sx-dx*k,sy-dy*k);
    shard.lineTo(sx-dy*edge,sy+dx*edge);
    shard.lineTo(sx+dx*k*.74,sy+dy*k*.74);
    shard.lineTo(sx+dy*edge*.61+dx*k*.3,sy-dx*edge*.61+dy*k*.3);
    shard.closePath();
    ctx.globalAlpha=smooth(u/.034)*(1-smooth((u-.31)/.19));
    ctx.fillStyle=edge<0?'#19354b96':'#bcf0ff7a';ctx.fill(shard);
    ctx.strokeStyle='#e1fcff';ctx.lineWidth=1.3;ctx.stroke(shard);
  }
}

// The caller owns clearing and DPR scaling. Use paths local to this pass
// so even a partially constructed path in the calling context is preserved.
export function drawShatter(ctx,w,h,age){
  const state=shatterFrame(age);
  if(!state || !(w>0 && h>0) || !Number.isFinite(w+h))return;
  const scale=Math.min(w,h)/1000;
  ctx.save();
  try{
    ctx.translate(w*.5,h*.51);ctx.scale(scale,scale);
    ctx.globalCompositeOperation='source-over';
    ctx.lineJoin='bevel';
    if(state.alpha>0){
      const opening=.14+.86*smooth(state.t/.16);
      ctx.scale(opening,opening);
      fracture(ctx,state);
      lcd(ctx,state.ink);
      fragments(ctx,state.t);
      ctx.scale(1/opening,1/opening);
    }
    if(state.flash>0){
      const r=210+state.t*1460;
      const light=ctx.createRadialGradient(0,0,0,0,0,r);
      light.addColorStop(0,'#ffffff');light.addColorStop(.27,'#defaffea');
      light.addColorStop(.58,'#5bd3ff66');light.addColorStop(1,'#4cbeff00');
      ctx.globalAlpha=state.flash;ctx.fillStyle=light;
      ctx.fillRect(-r,-r,2*r,2*r);
    }
  }finally{ctx.restore();}
}
