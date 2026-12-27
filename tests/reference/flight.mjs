const clamp=x=>Math.min(1,Math.max(0,x));
export function ease(x){x=clamp(x);return x*x*(3-2*x);}
export function flight(t,config,start,target,width,height){
  const {hits,reach}=config, end=hits[2], since=t-end;
  const outbound=ease((t-.24)/2.25),back=ease((since-.38)/2.22);
  const arc=Math.sin(Math.PI*outbound),rise=Math.sin(Math.PI*back);
  const shock=ease(since/.18)*(1-ease((since-.22)/.73));
  let peck=0,wind=0;
  hits.forEach((hit,i)=>{
    const d=t-hit;
    peck+=ease((d+.15)/.15)*(1-ease((d-.032)/.18));
    wind+=(i===2?1.65:1)*ease((d+.48)/.25)*(1-ease((d+.20)/.17));
  });
  const homeSize=start.size??44;
  const size=homeSize+(80-homeSize)*outbound*(1-back)+Math.min(145,width*.14)*(arc+.82*rise);
  const fly=ease((t-.13)/.25)*(1-ease((t-2.1)/.35))+ease(since/.18)*(1-ease((since-2.27)/.36));
  const x=start.x+(target.x+58-start.x)*outbound*(1-back)+shock*68+wind*14+((start.home??start.x)-start.x)*back;
  const y=start.y+(target.y+28-start.y)*outbound*(1-back)+Math.min(height*reach,height*.92-start.y)*(arc+.62*rise)+shock*53+wind*9;
  return {x,y,size,peck,fly,wind,startle:shock,age:since,finished:since>=2.74,
    yaw:Math.PI+.24*outbound-Math.PI*ease((since-.09)/.55)+Math.PI*.05*rise+
      ((start.yaw??Math.PI)-Math.PI)*(1-ease(t/.42)),
    tilt:-.36*Math.sin(2*Math.PI*outbound)+.46*Math.sin(2*Math.PI*back)+.36*peck-.28*wind,
    look:.45*Math.sin(t*6)*(1-fly)*(1-peck)};
}

function random(seed){
  return ()=>((seed=Math.imul(seed,1664525)+1013904223>>>0)/4294967296);
}

// Stable fracture topology. Reveal each branch only after its parent tip passes.
export function fracture(ctx,origin,age,w,h){
  if(age<0||age>2.6)return;
  const rand=random(275),radius=Math.hypot(w,h)*.85;
  const limit=radius*ease(age/.42);
  ctx.save();ctx.translate(origin.x,origin.y);
  ctx.globalAlpha=1-ease((age-1.52)/.98);
  function shard(x,y,a,length,depth,distance){
    const step=length/11;
    ctx.beginPath();ctx.moveTo(x,y);
    const forks=[];
    for(let i=0;i<11;i++){
      const jitter=(rand()-.5)*.52;
      const len=Math.min(step,Math.max(0,limit-distance));
      x+=Math.cos(a+jitter)*len;y+=Math.sin(a+jitter)*len;
      ctx.lineTo(x,y);distance+=step;
      if(depth&&i%4===1)forks.push([x,y,a+(rand()<.5?-1:1)*(.41+rand()*.6),length*(.13+rand()*.3),depth-1,distance]);
    }
    ctx.lineWidth=depth*.61+.52;ctx.strokeStyle='rgba(12,27,46,.72)';ctx.stroke();
    ctx.save();ctx.translate(.8,.9);ctx.lineWidth=.4+depth*.4;ctx.strokeStyle='rgba(239,252,255,.94)';ctx.stroke();ctx.restore();
    for(const fork of forks)shard(...fork);
  }
  for(let i=0;i<11;i++)shard(0,0,-.29+i*.21+rand()*.11,radius*(.37+.61*rand()),2,0);
  for(let r=6;r<Math.min(145,limit);r*=1.84){
    ctx.beginPath();ctx.moveTo(r,0);
    for(let a=0;a<1.85;a+=.15){
      const k=r*(.82+rand()*.26);
      if(rand()<.18)ctx.moveTo(k*Math.cos(a),k*Math.sin(a));
      else ctx.lineTo(k*Math.cos(a),k*Math.sin(a));
    }
    ctx.strokeStyle='rgba(244,253,255,.76)';ctx.stroke();
  }
  for(let i=0;i<48;i++){
    const speed=rand()*420,angle=rand()*2;
    const x=speed*Math.cos(angle)*age,y=speed*Math.sin(angle)*age+510*age*age;
    ctx.save();ctx.translate(x,y);ctx.rotate(i+age*9);
    const s=2+rand()*9;
    ctx.beginPath();ctx.moveTo(-s,0);ctx.lineTo(0,s*.46);ctx.lineTo(s*.3,-s);ctx.closePath();
    ctx.fillStyle='rgba(200,232,246,.42)';ctx.fill();ctx.stroke();ctx.restore();
  }
  ctx.restore();
}

let audio,lastChirp;
export function chirp(kind){
  try{
    audio??=new AudioContext();audio.resume().catch(()=>{});
    const count=kind==='crack'?32:kind==='tweet'?3:2;
    for(let i=0;i<count;i++){
      const o=audio.createOscillator(),g=audio.createGain();
      const at=audio.currentTime+i*(kind==='tweet'?.095:.006);
      const f=kind==='tweet'?1530+i*230:kind==='tap'?990+i*520:740+(i*927)%5200;
      o.type=kind==='crack'?'triangle':'sine';
      o.frequency.setValueAtTime(f,at);o.frequency.exponentialRampToValueAtTime(f*(kind==='tweet'?1.45:.66),at+.065);
      g.gain.setValueAtTime(.0001,at);g.gain.exponentialRampToValueAtTime(kind==='crack'?.028:.09,at+.004);
      g.gain.exponentialRampToValueAtTime(.0001,at+(kind==='tap'?.049:.14));
      if(i===count-1){
        lastChirp=o;
        o.onended=()=>{
          if(lastChirp!==o)return;
          lastChirp=null;
          audio.suspend().catch(()=>{});
        };
      }
      o.connect(g);g.connect(audio.destination);o.start(at);o.stop(at+.15);
    }
  }catch{/* Audio is optional. */}
}
