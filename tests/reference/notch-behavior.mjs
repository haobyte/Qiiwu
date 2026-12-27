// Small excursions from the real cutout. Coordinates are relative to its doorway.
// Movement, heading and planted pauses share one clock, which stops while hidden.
const durations = [2.8, 4.4, 3.2, 3.8, 1.6, 4.0, 6.0];
export const NOTCH_CYCLE = durations.reduce((a, b) => a + b, 0);
export const NOTCH_LOOK_START=10.4,NOTCH_LOOK_END=14.2,MANUAL_FLIP_DURATION=1.7;
const clamp=t=>Math.max(0,Math.min(1,t));
const ease = t => t * t * (3 - 2 * t);
const derivative = t => 6 * t * (1 - t);

export function notchFrame(elapsed,tricks=true) {
  const time = Math.max(0, elapsed);
  const cycle = Math.floor(time / NOTCH_CYCLE);
  const side = cycle % 2 === 0 ? 1 : -1;
  let local = time % NOTCH_CYCLE, phaseIndex = 0;
  while (phaseIndex < durations.length - 1 && local >= durations[phaseIndex]) {
    local -= durations[phaseIndex++];
  }
  const u = local / durations[phaseIndex], e = ease(u);
  let offset = -32, speed = 0, distance = 0, turn = 0;
  const phase = ['peek', 'watch', 'stepOut', 'look', 'turn', 'retreat', 'rest'][phaseIndex];
  if (phaseIndex === 0) { offset += 35 * e; speed = 35 * derivative(u) / durations[0]; distance = 35 * e; }
  if (phaseIndex === 1) { offset = 3; distance = 35; }
  if (phaseIndex === 2) { offset = 3 + 23 * e; speed = 23 * derivative(u) / durations[2]; distance = 35 + 23 * e; }
  if (phaseIndex === 3) { offset = 26; distance = 58; }
  if (phaseIndex === 4) { offset = 26; distance = 58 + 5 * e; turn = e; }
  if (phaseIndex === 5) { offset = 26 - 58 * e; speed = 58 * derivative(u) / durations[5]; distance = 63 + 58 * e; turn = 1; }
  if (phaseIndex === 6) { distance = 121; turn = 1; }
  let roll=0,tuck=0,hop=0,scale=1,headOffset=0,paw=0,gesture=null;
  let crouch=phaseIndex <= 1 ? .008 : phaseIndex === 2 ? .008 * (1-e) : 0;
  if(!tricks){
    if(phaseIndex===1)headOffset=-side*.28*Math.sin(Math.PI*u);
  }else if(phaseIndex===3){
    gesture='somersault';
    ({roll,tuck,hop,scale,crouch}=somersault(local,side));
  }else if(phaseIndex===1){
    if(cycle%2===0){gesture='turret-scan';headOffset=side*Math.PI*2*ease(clamp(local/2.0));}
    else {gesture='paw-wave';paw=Math.sin(Math.PI*u)**2;headOffset=.35*Math.sin(u*Math.PI*4)*Math.sin(Math.PI*u);}
  }
  return {
    phase, side, offset, distance, speed,roll,tuck,hop,scale,headOffset,paw,gesture,
    yaw: (side === 1 ? 0 : Math.PI) + Math.PI * turn,
    walk: phaseIndex === 4 ? .32 * Math.sin(Math.PI * u) : ease(Math.min(1, speed / 4)),
    look: (phaseIndex === 1 || phaseIndex === 3) ? Math.sin(Math.PI * u) : 0,
    crouch,
    hidden: phaseIndex === 6
  };
}

export function notchViewport(frame, cutout, size) {
  const edge = frame.side === 1 ? cutout.left + cutout.width : cutout.left;
  return {left: edge + frame.side * frame.offset - size.width / 2,
          top: (cutout.height - size.height) / 2, width: size.width, height: size.height};
}

export function somersault(local,side){
  const flight=clamp((local-.2)/.8);
  const arc=flight>0&&flight<1?Math.sin(Math.PI*flight):0;
  const tuck=Math.pow(arc,.8);
  const crouch=local<.2?.023*Math.sin(Math.PI*clamp(local/.2))**2:
    local>1&&local<1.2?.015*Math.sin(Math.PI*(local-1)/.2)**2:0;
  return {roll:-side*Math.PI*2*ease(flight),tuck,hop:.045*arc,scale:1-.20*tuck,crouch};
}

// A manual trick moves out from the current doorway pose before rotating.
// It uses its own clock so a paused pet can demonstrate once and remain paused.
export function manualFlipFrame(elapsed,from){
  const approach=.4,u=clamp(elapsed/approach),e=ease(u);
  const outward=from.side===1?0:Math.PI;
  const heading=from.yaw+Math.atan2(Math.sin(outward-from.yaw),Math.cos(outward-from.yaw))*e;
  const pose=elapsed<approach?{
    roll:Math.atan2(Math.sin(from.roll),Math.cos(from.roll))*(1-e),
    tuck:from.tuck*(1-e),hop:from.hop*(1-e),scale:from.scale+(1-from.scale)*e,crouch:from.crouch*(1-e)
  }:somersault(elapsed-approach,from.side);
  return {...from,...pose,phase:'manual-flip',gesture:'somersault',hidden:false,
    offset:from.offset+(26-from.offset)*e,yaw:heading,
    walk:elapsed<approach?Math.sin(Math.PI*u)*.75:0,
    distance:from.distance+Math.abs(26-from.offset)*e,
    headOffset:Math.atan2(Math.sin(from.headOffset),Math.cos(from.headOffset))*(1-e),paw:from.paw*(1-e),look:from.look*(1-e)};
}
