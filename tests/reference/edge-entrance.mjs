import {smooth} from './attack-timeline.mjs';

const half=Math.PI/2, stance=.565, clearance=.282;
const turnEnd=4.48,ready=6.8;
const clamp=(x,lo,hi)=>Math.max(lo,Math.min(hi,x));

// Arc length along the right edge, around the lower corner and across the
// stage. A claw can turn the corner before the chassis reaches it.
function rail(g,s){
  const angle=clamp((s-g.side)/g.radius,0,half);
  const nx=Math.cos(angle),ny=Math.sin(angle);
  return {x:g.right-g.radius*(1-nx)-Math.max(0,s-g.bend),
    y:g.side+g.radius*ny+Math.min(0,s-g.side),nx,ny,angle};
}

// Integrating travel / size makes the stride grow with the rig on approach.
// The extra distance for turning and growing keeps the outside legs
// stepping until the last part of the turn. This clock is invertible so the
// same contact is recovered after a dropped frame or a seek.
function pose(g,cycle){
  const descent=clamp(cycle/g.down,0,1);
  const growth=clamp((cycle-g.down)/g.across,0,1);
  const size=g.small*Math.exp(g.logRatio*growth);
  const s=g.start+(g.bend-g.start)*descent+g.travel*(size-g.small)/g.delta;
  return {s,size,yaw:-Math.PI+half*growth};
}

// Only accelerate at the ends. A long stretch at steady speed leaves time
// to see each tripod grip the wall before the turn.
function descentProgress(t){
  const u=clamp(t/turnEnd,0,1),a=.14;
  if(u<a)return u*u/(2*a*(1-a));
  if(u>1-a)return 1-(1-u)**2/(2*a*(1-a));
  return (u-a/2)/(1-a);
}

export function edgeEntrance(t,w,h,cutout){
  const small=Math.min(.247*h,.30*w),large=Math.min(1.10*h,.96*w);
  // The skinned claw extends beyond its pivot when the knee straightens.
  const right=w-.032*small-1,radius=.72*small,floor=.87*h;
  const start=-.55*small,side=floor-radius,bend=side+radius*half;
  const travel=right-radius-w*.5,delta=large-small,logRatio=Math.log(large/small);
  const descent=(bend-start)/small,approach=(travel/delta+.46)*logRatio+.46*half;
  // End both moves on complete strides so neither tripod hangs in midair.
  const down=Math.ceil(descent/.41),across=Math.ceil(approach/.41);
  const guide={small,right,radius,start,side,bend,travel,delta,logRatio,down,across};
  const climb=descentProgress(t),advance=smooth((t-turnEnd)/(ready-turnEnd));
  const growth=advance===1?1:.5*(advance+Math.log1p(delta*advance/small)/logRatio);
  const steps=down*climb+across*growth;
  const {s,size,yaw}=pose(guide,steps);
  const {x,y,nx,ny,angle}=rail(guide,s);
  const walk=smooth(t/.35)*smooth(Math.abs(t-turnEnd)/.3)*smooth((ready-t)/.45);
  const height=clearance+.004*walk*Math.sin(4*Math.PI*steps);
  return {zone:'entry',x:x-height*nx*size,y:y-height*ny*size,
    size,yaw,roll:half-angle,steps,walk,look:.34*Math.sin(t*2.5)*(1-advance),
    join:0,haze:0,guide};
}

function foothold(g,leg,cycle){
  const {s,size,yaw}=pose(g,cycle+stance/2);
  const x=leg.target.x+.15*(leg.hip.x-leg.target.x);
  const z=leg.target.z+.15*(leg.hip.z-leg.target.z);
  const at=s-size*(Math.cos(yaw)*x+Math.sin(yaw)*z);
  const point=rail(g,at);
  // Once the body has come around the corner, a wide rear stance on a
  // portrait screen still belongs on the flat stage, not back up the wall.
  if(s>g.bend && at<g.bend){
    const flat=smooth((s-g.bend)/g.travel);
    point.x+=(g.right-g.radius+g.bend-at-point.x)*flat;
    point.y+=(g.side+g.radius-point.y)*flat;
  }
  return point;
}

export function entranceFoot(leg,p){
  const clock=p.steps+leg.phase,cycle=Math.floor(clock)-leg.phase;
  const phase=clock-Math.floor(clock),planted=phase<stance;
  const a=foothold(p.guide,leg,cycle);
  const u=Math.max(0,(phase-stance)/(1-stance));
  if(!planted){
    const b=foothold(p.guide,leg,cycle+1);
    a.x+=(b.x-a.x)*smooth(u);
    a.y+=(b.y-a.y)*smooth(u);
  }
  const lift=Math.sin(Math.PI*u)*p.walk;
  // Undo the screen-space rotation and zoom around the *current* body.
  // The depth axis is free in this orthographic view. Fold it gently if
  // the reach of a particular two-bone leg would otherwise drag a toe.
  const dx=(a.x-p.x)/p.size,dy=(p.y-a.y)/p.size;
  const c=Math.cos(p.roll),s=Math.sin(p.roll),cy=Math.cos(p.yaw),sy=Math.sin(p.yaw);
  const across=c*dx+s*dy,y=c*dy-s*dx+.084*lift;
  const offset=across-cy*leg.hip.x-sy*leg.hip.z;
  const depth=-sy*(leg.target.x-leg.hip.x)+cy*(leg.target.z-leg.hip.z);
  const reach=leg.l1+leg.l2-.003;
  const limit=Math.sqrt(Math.max(0,reach*reach-offset*offset-(y-leg.hip.y)**2));
  const z=clamp(depth,-limit,limit);
  const target=leg.target.clone().set(leg.hip.x+cy*offset-sy*z,y,leg.hip.z+sy*offset+cy*z);
  return {target,curl:-.48*lift,planted,phase};
}
