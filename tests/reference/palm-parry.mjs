import {smooth} from './attack-timeline.mjs';
import {SHOW} from './cinematic-timeline.mjs';

export const CONTACT=.30, RETURN=CONTACT+.09, HIT=RETURN+.34;
export const MISS_AT=SHOW.fireAt+.19, GLASS_DURATION=5;
export const PERFECT_START=.02, PERFECT_END=.74, PERFECT_RATE=1/12;
export const isRedirect=d=>d==='left'||d==='right'||d==='down';

// Freeze the result at firing. After that the native camera may already be off.
export function battleClock(t,direction){
  const hold=direction==='perfect'?Math.min(PERFECT_END-PERFECT_START,Math.max(0,t-SHOW.fireAt-CONTACT-PERFECT_START)):0;
  return t-hold*(1-PERFECT_RATE);
}

export function battleExtension(show){
  if(!show.palmID)return 0;
  if(show.blocked===null)return MISS_AT+GLASS_DURATION-SHOW.end;
  return show.blocked&&!isRedirect(show.blocked.direction)?EXTRA:0;
}

export function inspectGlass(age){
  const near=smooth((age-.47)/1.09)*(1-smooth((age-3.33)/1.27));
  const glance=smooth((age-1.56)/.41)-2*smooth((age-2.13)/.58)+smooth((age-2.95)/.44);
  return {near,glance,tilt:.13*glance,blink:Math.sin(Math.PI*smooth((age-2.72)/.16))};
}
// All cues below are relative to the reflected wave hitting the lens.
export const BREAK=2.16, FADE=BREAK+3.02, CLEAR=FADE+1,
  BIRTH=CLEAR+2.5, EXTRA=11;

// Both renderers use CSS pixels. Keep extra room for the turned model,
// and finish squaring it to the camera before the wave reaches the shield.
export function shieldLayout({age,hand,shield,direction},w,h,model=false){
  const base=110*Math.min(w,h)/720;
  const cover=smooth((age+.08)/(CONTACT+.04));
  const radius=base*(1+1.36*cover);
  const pad=base*(model?1.32:1);
  const x=Math.max(pad,Math.min(w-pad,hand.x*w))*(1-cover)+w*.5*cover;
  const y=Math.max(pad,Math.min(h-pad,hand.y*h))*(1-cover)+h*.5*cover;
  const impact=age-CONTACT;
  const flash=impact<0?0:Math.exp(-impact*6);
  const tilt=(hand.x-.5)*.16*(1-cover);
  if(!model)return {x,y,radius,cover,impact,flash,tilt};
  const turn=1-smooth((age+.15)/(CONTACT+.08));
  // A short damped impulse along the camera axis: recoil, overshoot, settle.
  const kick=impact<=0?0:Math.sin(impact*31)*Math.exp(-impact*8.5);
  const deflect=smooth((age+.23)/.45);
  const yaw=Math.max(-.72,Math.min(.72,(.5-hand.x)*2.25))*turn+
    (direction==='left'?-.46:direction==='right'?.46:0)*deflect;
  const pitch=(.18+(hand.y-.5)*.6)*turn+.20*kick+(direction==='down'?.48*deflect:0);
  // Keep the face solid through the first rebound, then vanish at the
  // original cutoff so the reflected hit is still visible.
  const opacity=impact<0?shield:smooth(shield*2);
  const diameter=radius*2.05*(.35+.65*opacity);
  return {x,y,radius,impact,flash,opacity,tilt:tilt-.07*kick,yaw,pitch,diameter,push:.62*kick};
}

export function blastFrame(hit){
  const burst=hit-BREAK;
  const first=smooth(hit/.055)*(1-smooth((hit-.11)/.49));
  const overload=smooth((hit-.43)/1.42)*(1-smooth(burst/.09));
  const flash=burst<0?0:1-smooth(burst/.19);
  const flame=burst<0?0:1-smooth((burst-.32)/.95);
  const smoke=burst<0?0:smooth((burst-.38)/.53)*(1-smooth((burst-1.26)/.86));
  return {burst,first,overload,flash,flame,smoke};
}

// Keep the cannon axis fixed. Project a travelling wave front at decreasing
// depth, then reverse it. A palm off to one side must never redirect the shot.
export function waveDepth(age){
  if(age<0 || age>HIT)return 0;
  const progress=age<=CONTACT ? age/CONTACT : age<RETURN ? 1 : (HIT-age)/(HIT-RETURN);
  return progress/(1+1.8*(1-progress));
}

export function parryFrame(show, frame) {
  if (!show.palmID || !frame.active || frame.time < SHOW.attackAt) return null;
  const age = frame.time - SHOW.fireAt;
  if (show.blocked === undefined) {
    if (!show.hand) show.raisedAt = undefined;
    else show.raisedAt ??= frame.time;
    if (age >= 0) show.blocked = show.hand || null;
  }
  const hand = age < 0 ? show.hand : show.blocked;
  if (!hand) return null;
  const open = smooth((frame.time - show.raisedAt + .04) / .21);
  const shield = Math.max(open,smooth(age/CONTACT))*(1-smooth((age-RETURN)/.31));
  const direction=isRedirect(hand.direction)||hand.direction==='perfect'?hand.direction:'center';
  const diverted=isRedirect(direction);
  const hit = diverted?0:Math.max(0,age-HIT);
  if (age >= 0) {
    frame.white=0; frame.viewerShot=false; frame.restore=false;
    frame.bodyVisible=hit<BREAK || hit>=BIRTH;
    frame.sfxGain*=1-smooth((age-.07)/.12);
    frame.musicGain*=1-smooth((age-.10)/.57);
  }
  return {hand,age,shield,hit,direction,diverted,power:1-smooth((hit-.18)/.9),blast:blastFrame(hit),wave:waveDepth(age),
    broken:hit>=BREAK,born:hit>=BIRTH,fade:1-smooth((hit-FADE)/(CLEAR-FADE))};
}
