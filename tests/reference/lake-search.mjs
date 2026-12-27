import {CatmullRomCurve3, Vector3} from 'three';
import {smooth} from './attack-timeline.mjs';

// Follow the channel to the left of the boulder. Separate the dash from the
// two strafes so a change of direction has an actual braking phase.
const channel = new CatmullRomCurve3([
  [.48,-6.85],[-.72,-6.12],[-1.32,-5.12],[-1.32,-4.0],
  [-.56,-2.53],[-.68,-1.39],[-1.19,-.45]
].map(([x,z])=>new Vector3(x,0,z)));
const ramp = (t,a,b) => smooth((t-a)/(b-a));
// Nearly constant speed through the middle of a run, with eased acceleration.
function dash(t,a,b){
  const u = Math.max(0,Math.min(1,(t-a)/(b-a))), k=.18;
  return (u<k ? u*u/(2*k) : u>1-k ? 1-k-(1-u)**2/(2*k) : u-k/2)/(1-k);
}
function route(t){
  const run=dash(t,0,2.87);
  const position=channel.getPointAt(run);
  const right=dash(t,2.97,4.19), left=dash(t,4.36,5.55), center=dash(t,5.65,6.73);
  position.x+=2.32*right-2.02*left+.99*center;
  position.z+=1.08*right+.62*left+.71*center;
  const yaw=-Math.PI/2-.65*(1-ramp(t,.35,1.1)) +.41*(ramp(t,1.18,1.72)-ramp(t,2.03,2.6))
    +.32*(ramp(t,2.72,3.35)-ramp(t,3.9,4.4))-.32*(ramp(t,4.12,4.72)-ramp(t,5.29,5.92));
  return {position,yaw};
}

// Short motor sweeps with a pause on each bearing. The last sweep leads the
// body's return to centre. The aiming controller takes over at 6.5 seconds.
const bearings=[
  [0,.2],[.42,.2],[.69,1.32],[1.04,1.32],[1.4,-.89],[1.72,-.89],
  [1.98,.43],[2.44,.43],[2.73,1.14],[3.08,1.14],[3.44,-.28],[3.9,-.28],
  [4.18,-1.18],[4.54,-1.18],[4.86,.32],[5.18,.32],[5.48,.91],
  [5.75,.91],[6.04,-.26],[6.29,.11],[6.52,0]
];
export function searchYaw(t) {
  for(let i=1;i<bearings.length;i++){
    const [end,b]=bearings[i];
    if(t<=end){
      const [start,a]=bearings[i-1];
      return a+(b-a)*ramp(t,start,end);
    }
  }
  return 0;
}
export function patrolLook(t) {
  const u=t%5.4;
  return .13*Math.sin(u*Math.PI*2/5.4)+1.04*ramp(u,.38,.68)-1.86*ramp(u,1.18,1.55)
    +.82*ramp(u,1.94,2.24)-.65*ramp(u,3.37,3.7)+.65*ramp(u,4.18,4.55);
}
export function searchPose(t, supportAt){
  const {position,yaw}=route(t);
  const velocity=route(t+.025).position.sub(route(t-.025).position).multiplyScalar(20);
  const walk=smooth(velocity.length()/1.65);
  return {position,yaw,ground:supportAt(position.x,position.z), walk,
    lean:-.037*velocity.x, pitch:-.029*velocity.z, search:searchYaw(t),
    track:ramp(t,5.82,6.52)};
}

// The feet follow ground-space anchors, including during sideways motion.
// Both tripods decelerate with the body and settle before the charge.
export function searchFoot(t,leg,scale,supportAt){
  const period=.32, stance=.51;
  const cycle=t/period+leg.phase, phase=cycle-Math.floor(cycle);
  const plantTime=(Math.floor(cycle)-leg.phase+stance/2)*period;
  function anchor(at){
    const {position,yaw}=route(at);
    const c=Math.cos(yaw),s=Math.sin(yaw);
    // Keep reach in reserve for the outside claws rounding the rock.
    const reach=scale*(1-.085*(1-ramp(at,2.35,2.96)));
    position.x+=reach*(c*leg.foot.x+s*leg.foot.z);
    position.z+=reach*(-s*leg.foot.x+c*leg.foot.z);
    return position;
  }
  const point=anchor(plantTime), planted=phase<stance;
  let lift=0;
  if(!planted){
    const next=anchor(plantTime+period), u=(phase-stance)/(1-stance);
    lift=Math.sin(Math.PI*u)*smooth(point.distanceTo(next)/.45);
    point.lerp(next,smooth(u));
  }
  point.y=supportAt(point.x,point.z)+.29*lift;
  return {point,planted,phase,curl:-.63*lift};
}
