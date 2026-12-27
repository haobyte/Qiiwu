import {MathUtils} from 'three';
import {smooth} from './attack-timeline.mjs';
import {patrolPose,lapLength} from './lake-patrol.mjs';

export const SHORE_START=11, SHORE_END=25;
const ramp=(t,a,b)=>smooth((t-a)/(b-a));
const crossing=SHORE_END-SHORE_START;
const basinRate=35/crossing,bankRate=1.52;
const beat=t=>t<SHORE_START?(t-SHORE_START)*bankRate:
  t<=SHORE_END?(t-SHORE_START)*basinRate:35+(t-SHORE_END)*bankRate;
const timeAt=n=>n<0?SHORE_START+n/bankRate:
  n<=35?SHORE_START+n/basinRate:SHORE_END+(n-35)/bankRate;

// Ease into and out of the channel. A single foot clock spans both
// banks and the deep part of the loop, including the two path joins.
function channel(t,aspect){
  if(t>=SHORE_START && t<=SHORE_END){
    const s=(t-SHORE_START)/crossing, a=.075;
    const u=s<a?s*s/(2*a):s>1-a?1-a-(1-s)**2/(2*a):s-a/2;
    const distance=1.25+u/(1-a)*lapLength;
    const pose=patrolPose(distance);
    // Keep the near outside step clear of the side on tall displays.
    pose.position.x-=.2*(1-ramp(aspect,.62,.98))*ramp(pose.position.x,1.0,2.35);
    return {...pose,distance};
  }
  const home=patrolPose(1.25),before=t<SHORE_START;
  const u=before?ramp(t,7,SHORE_START):1-ramp(t,SHORE_END,29);
  const edge=MathUtils.lerp(1.32,2.02,ramp(aspect,.62,1.12));
  home.position.x=MathUtils.lerp(before?edge:-edge,home.position.x,u);
  home.position.z=MathUtils.lerp(.84,home.position.z,u);
  home.yaw=-Math.PI+Math.atan2(-Math.sin(home.yaw),-Math.cos(home.yaw))*u;
  return home;
}

export function wadePose(t,aspect=1.6){
  const pose=channel(t,aspect);
  pose.aspect=aspect;
  pose.clock=beat(t);
  pose.walk=.66+.34*ramp(t,6.7,8)*(1-ramp(t,28,29.3));
  return pose;
}

// Evaluate both support points on the same course, even for a swing
// starting on the approach and finishing on the first bend of the lake.
function anchor(cycle,leg,scale,aspect,supportAt){
  const {position,yaw}=channel(timeAt(cycle),aspect);
  const c=Math.cos(yaw),s=Math.sin(yaw);
  const x=leg.foot.x*.925,z=leg.foot.z*.96;
  position.x+=scale*(c*x+s*z);
  position.z+=scale*(c*z-s*x);
  position.y=supportAt(position.x,position.z);
  return position;
}

export function wadeFoot(pose,leg,scale,supportAt){
  const stance=.56, clock=pose.clock+leg.phase;
  const phase=clock-Math.floor(clock);
  const center=Math.floor(clock)-leg.phase+stance*.5;
  const point=anchor(center,leg,scale,pose.aspect,supportAt);
  const u=Math.max(0,(phase-stance)/(1-stance));
  const rise=Math.sin(Math.PI*u)**1.4;
  // Sample rock heights at contact, not on every airborne frame. A
  // vertical rock face between footholds must not jerk the toe upwards.
  if(u>0)point.lerp(anchor(center+1,leg,scale,pose.aspect,supportAt),smooth(u));
  point.y+=rise*(.25+.09*pose.walk);
  return {point,phase,planted:phase<stance,curl:-.5*rise,lift:rise};
}

// In the turn toward shore the water plane is often far outside the
// legs' range. Only transfer the load when each individual claw can reach.
export function transferFoot(leg,free,planted,join){
  const reach=leg.l1+leg.l2;
  const distance=planted.distanceTo(leg.hip);
  const ready=smooth((join-.6)/.34)*smooth((reach+.12-distance)/.14);
  const target=free.clone().lerp(planted,Math.max(ready,smooth((join-.94)/.06)));
  return softenReach(leg,target);
}

export function softenReach(leg,target){
  const span=leg.l1+leg.l2;
  const d=target.distanceTo(leg.hip);
  const bend=span*.86;
  if(d>bend){
    const margin=span*.105;
    const limited=bend+margin*Math.tanh((d-bend)/margin);
    target.sub(leg.hip).multiplyScalar(limited/d).add(leg.hip);
  }
  return target;
}
