import {smooth} from './attack-timeline.mjs';
import {RETURN} from './palm-parry.mjs';

export const REDIRECT_HIT=.82,REDIRECT_END=3.25;
const tau=Math.PI*2;

// Keep the 2D crests and the lake simulation on the same path and clock.
export function splashPoint(target,w,h,i){
  const dx=Math.max(0,Math.min(Math.min(w,h)*.34,(w-target.x)*.85))*i/5;
  return {x:target.x+dx,y:target.y-dx*.16,delay:i*.09};
}

// Sample once. A dropped frame or replay advances the same trajectories.
const particles=Array.from({length:128},(_,i)=>{
  const angle=i*2.399963;
  return {dx:Math.cos(angle),dz:Math.sin(angle),
    a:((i*71+17)%127)/127,b:((i*43+53)%131)/131,c:((i*97+37)%137)/137};
});

function stroke(ctx,color,width,alpha){
  ctx.globalAlpha=alpha;
  ctx.strokeStyle=color;
  ctx.lineWidth=width;
  ctx.stroke();
}

function line(ctx,x,y,x1,y1,color,width,alpha){
  ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(x1,y1);
  stroke(ctx,color,width,alpha);
}

function flare(ctx,x,y,r,alpha){
  const g=ctx.createRadialGradient(x,y,0,x,y,r);
  g.addColorStop(0,'#ffffff');
  g.addColorStop(.12,'#adffff');
  g.addColorStop(.36,'rgba(30,195,255,.5)');
  g.addColorStop(1,'rgba(12,87,255,0)');
  ctx.globalAlpha=alpha;ctx.fillStyle=g;
  ctx.beginPath();ctx.arc(x,y,r,0,tau);ctx.fill();
}

// Local +X follows the reflected ray. Projecting its leading and trailing
// edges separately makes the pulse shorten as it recedes from the shield.
function beam(ctx,d,t){
  const duration=REDIRECT_HIT-RETURN;
  const progress=dt=>{
    const u=Math.min(1,Math.max(0,1+dt/duration));
    return 2*u/(1+u);
  };
  const head=progress(t),x=d*head,tail=d*progress(t-.26);
  const alpha=1-smooth(t/.15),r=1-.64*head;
  const g=ctx.createLinearGradient(tail,0,x+1,0);
  g.addColorStop(0,'rgba(32,164,255,0)');
  g.addColorStop(.65,'#1beaff');g.addColorStop(1,'#f4ffff');
  line(ctx,tail,0,x,0,g,30*r,.18*alpha);
  line(ctx,tail,0,x,0,g,14*r,.72*alpha);
  line(ctx,(x+tail)*.5,0,x,0,'#edffff',5*r,alpha);
  for(let i=0;i<3;i++){
    const u=progress(t-.055*i),size=(1-.64*u)*(39+12*i);
    ctx.beginPath();ctx.ellipse(d*u,0,size*.32,size,0,0,tau);
    stroke(ctx,'#8cfff8',2.4*r,alpha*(.84-.29*i));
  }
  flare(ctx,x,0,83*r,alpha);
}

function sparks(ctx,t,count){
  for(let i=0;i<count;i++){
    const {a,b,c}=particles[i];
    const life=.28+.79*b;
    if(t>=life)continue;
    const angle=(a-.5)*Math.PI,speed=130+466*c;
    const vx=Math.cos(angle)*speed,vy=Math.sin(angle)*speed;
    const dist=(1-Math.exp(-2.4*t))/2.4;
    const x=vx*dist,y=vy*dist+77*t*t;
    const trail=Math.min(dist,.048*Math.exp(-2.4*t));
    line(ctx,x-vx*trail,y-vy*trail-7*t,x,y,i%5?'#95eaff':'#fff0bf',.9+2*b,1-smooth(t/life));
  }
}

function rockBurst(ctx,t){
  if(t>=1.9)return;
  sparks(ctx,t,27);
  ctx.globalCompositeOperation='source-over';
  for(let i=0;i<44;i++){
    const {a,b,c,dx,dz}=particles[i];
    const vy=115+305*a, landing=vy/380, after=t-landing;
    // One small bounce, then the fragment settles into the rock shelf.
    if(after>.42)continue;
    const height=after<0?t*(vy-380*t):Math.max(0,after*(vy*.23-380*after));
    const travel=6+(Math.min(t,landing)+Math.max(0,after)*.35)*(66+180*b);
    const z=dz*travel,k=760/(760-z);
    const x=(dx*travel+48*t)*k,y=(.19*z-height)*k;
    const size=k*(1.5+8*c*c);
    ctx.save();ctx.translate(x,y);ctx.rotate((a-.5)*24*t+i);
    ctx.scale(size,size*(.58+.31*Math.sin(i+t*11)));
    ctx.globalAlpha=1-smooth(after/.42);
    ctx.beginPath();ctx.moveTo(-1,-.4);ctx.lineTo(-.22,-1);ctx.lineTo(.92,-.38);
    ctx.lineTo(.6,1);ctx.lineTo(-.45,.82);ctx.closePath();
    ctx.fillStyle=i%2?'#334359':'#4b5360';ctx.fill();
    ctx.beginPath();ctx.moveTo(-1,-.4);ctx.lineTo(-.22,-1);ctx.lineTo(.92,-.38);
    ctx.lineTo(.08,.19);ctx.closePath();ctx.fillStyle=t<.17?'#b7f6ff':'#9aaab4';ctx.fill();
    ctx.restore();
  }
}

// Lit edge, refracted dark centre and a small specular catchlight.
function droplet(ctx,x,y,r,alpha){
  ctx.globalAlpha=alpha;
  if(r>1.8){
    const g=ctx.createRadialGradient(x-r*.31,y-r*.37,0,x,y,r);
    g.addColorStop(0,'#fff');g.addColorStop(.26,'#d6fbff');
    g.addColorStop(.64,'rgba(19,106,133,.55)');g.addColorStop(1,'#d2faff');
    ctx.fillStyle=g;
  }else ctx.fillStyle='#e4fcff';
  ctx.beginPath();ctx.arc(x,y,r,0,tau);ctx.fill();
}

function mist(ctx,x,y,width,height,alpha){
  ctx.save();ctx.translate(x,y);ctx.scale(width,height);
  const g=ctx.createRadialGradient(0,0,0,0,0,1);
  g.addColorStop(0,'#efffff');g.addColorStop(.56,'rgba(195,239,247,.6)');
  g.addColorStop(1,'rgba(161,235,250,0)');
  ctx.fillStyle=g;ctx.globalAlpha=alpha;
  ctx.beginPath();ctx.arc(0,0,1,0,tau);ctx.fill();
  ctx.restore();
}

// Each ribbon spans a succession of launch times. Its lip travels outwards
// and breaks into foam as the lower part folds back toward the surface.
function waterSheets(ctx,t,jet,seed){
  const duration=jet?1.14:.65;
  if(t<=0||t>=duration)return;
  const pressure=smooth(t/.065)*(1-smooth((t/duration-.42)/.58));
  const size=jet?1:.54+.13*Math.sin(seed*2.3);
  for(let i=0;i<(jet?19:8);i++){
    const {a,b,c,dx,dz}=particles[(i*7+seed*19)%particles.length];
    const age=t-b*(jet?.096:.046);
    if(age<=0)continue;
    const vx=dx*(75+150*a)+(jet?0:164);
    const up=(jet?763:466)*(.67+.33*c)*(1-.51*dx*dx);
    const height=age*(up-450*age);
    if(height<=0)continue;
    const x0=dx*size*28,y0=dz*size*10;
    const travel=vx*age,tip=x0+travel;
    const width=size*(12+24*b)*pressure;
    const g=ctx.createLinearGradient(x0,y0,tip,y0-height);
    g.addColorStop(0,'rgba(35,157,178,.18)');
    g.addColorStop(.22,'rgba(11,103,136,.48)');
    g.addColorStop(.7,'rgba(116,215,235,.67)');
    g.addColorStop(.93,'#d3fbff');g.addColorStop(1,'#ffffff');
    // Split the silhouette into unequal folds, then light one wet edge.
    for(let pass=0;pass<2;pass++){
      ctx.beginPath();
      for(let j=0;j<=(pass?12:24);j++){
        const u=1-Math.abs(1-j/12),side=j<=12?1:-1;
        const fold=Math.sin(16*u+5*i-12*t)+.5*Math.sin(31*u+15*t+seed);
        const breadth=width*(.84-.58*u+.12*fold);
        const x=x0+travel*u*(.52+.48*u)+side*breadth+.13*width*fold;
        const y=y0-height*u+side*width*.09*fold;
        if(j)ctx.lineTo(x,y);else ctx.moveTo(x,y);
      }
      if(pass)stroke(ctx,'#e2ffff',size*(.72+1.65*a),.54*pressure);
      else{ctx.fillStyle=g;ctx.globalAlpha=pressure*(.55+.32*c);ctx.fill();}
    }
    mist(ctx,tip,y0-height,width*1.8+1,width+1,.48*pressure);
    for(let j=0;j<(jet?10:5);j++){
      const q=particles[(i*11+j+seed*13)%particles.length];
      droplet(ctx,tip+width*q.dx*(.35+q.c),y0-height+q.dz*width*.78,
        size*(.7+3.8*q.b*q.b),pressure*(.44+.56*q.a));
    }
  }
}

function spray(ctx,t,jet,seed){
  const lifetime=jet?2.36:1.65;
  if(t<0||t>=lifetime)return;
  const fade=1-smooth(t/lifetime);
  ctx.globalCompositeOperation='source-over';
  const reach=7+(jet?174:67)*(1-Math.exp(-t*2.8));
  mist(ctx,0,0,reach*1.15,reach*.23,.51*fade);
  // The lake owns the waves. Draw only broken glints and foam on the crests.
  for(let i=0;i<(jet?14:5);i++){
    const {a,b,c}=particles[i+seed*8];
    const r=reach*(.61+.44*b),angle=tau*a;
    ctx.beginPath();ctx.ellipse(0,0,r,r*(.15+.07*c),0,angle,angle+.09+.53*b);
    stroke(ctx,'#c2f7ff',.67+1.72*c,.36*fade);
  }
  if(t>(jet?2:1.1))return;
  waterSheets(ctx,t,jet,seed);
  for(let i=0;i<(jet?128:41);i++){
    const {dx,dz,a,b,c}=particles[(i+seed*19)%particles.length];
    const age=t-b*(jet?.32:.12);
    if(age<=0)continue;
    const up=(jet?785:438)*(.42+.58*a),life=up/435;
    if(age>=life)continue;
    const speed=(jet?309:163)*(.41+.72*c)*(1.27-.72*a);
    const vx=dx*speed+(jet?0:158),vz=dz*speed;
    const k=640/(640-age*vz),x=age*vx*k,y=age*(.22*vz-up+435*age)*k;
    const width=(jet?5.9:3.85)*(.17+.83*b*b)*k*(1-.33*age/life);
    const alpha=(1-smooth((age/life-.73)/.27))*(.46+.49*c);
    droplet(ctx,x,y,width,alpha);
    for(let j=1;j<=3;j++){
      const tail=Math.max(0,age-j*.009),prev=640/(640-tail*vz);
      droplet(ctx,tail*vx*prev+j*dx*width,tail*(.22*vz-up+435*tail)*prev,
        width*(.48-.10*j),alpha*(1-.19*j));
    }
  }
  mist(ctx,0,-reach*.09,reach*.84,reach*.27,.62*fade);
}

function edgeBurst(ctx,t,direction,x,y,w,h,s){
  const gap=(direction==='down'?h-y:direction==='left'?x:w-x)/s;
  // Rotate the inward screen normal onto +X so sparks always stay in view.
  ctx.rotate(direction==='down'?-Math.PI/2:direction==='right'?Math.PI:0);
  if(t<.28){
    const alpha=1-smooth(t/.28);
    for(let i=-2;i<=2;i++){
      ctx.beginPath();ctx.moveTo(0,0);
      for(let j=1;j<=8;j++)ctx.lineTo(-gap*j/8,i*j*4+9*Math.sin(i*7+j*5+t*36));
      stroke(ctx,'#66eaff',1.55,alpha);
    }
  }
  ctx.translate(-gap,0);
  sparks(ctx,t,62);
  if(t<.48){
    flare(ctx,0,0,114,1-smooth(t/.48));
    line(ctx,0,-140,0,140,'#79ecff',5,1-smooth(t/.48));
  }
}

export function drawRicochet(ctx,p,w,h){
  const {age,target,direction,lake}=p;
  if(!(age>=RETURN && age<REDIRECT_END && w>0 && h>0) || !Number.isFinite(target?.x) ||
     !Number.isFinite(target?.y) || !['left','right','down'].includes(direction))return;
  const {x,y}=target,t=age-REDIRECT_HIT,s=Math.min(w,h)/720;
  ctx.save();
  ctx.globalCompositeOperation='screen';ctx.lineCap='round';
  if(t<.15){
    ctx.save();ctx.translate(w/2,h/2);ctx.scale(s,s);
    ctx.rotate(Math.atan2(y-h/2,x-w/2));
    beam(ctx,Math.hypot(x-w/2,y-h/2)/s,t);
    ctx.restore();
  }
  if(t>=0){
    if(lake&&direction==='right'){
      for(let i=5;i>=0;i--){
        const q=splashPoint(target,w,h,i);
        const elapsed=age-(REDIRECT_HIT+q.delay);
        if(elapsed<0)continue;
        ctx.save();ctx.translate(q.x,q.y);ctx.scale(s,s);
        spray(ctx,elapsed,false,i);
        ctx.restore();
      }
    }
    ctx.translate(x,y);ctx.scale(s,s);
    if(!lake){
      ctx.save();edgeBurst(ctx,t,direction,x,y,w,h,s);ctx.restore();
    }
    else if(direction==='left')rockBurst(ctx,t);
    else if(direction==='down')spray(ctx,t,true,0);
    if(t<.31){
      ctx.globalCompositeOperation='screen';
      flare(ctx,0,0,91+150*t,1-smooth(t/.31));
    }
  }
  ctx.restore();
}
