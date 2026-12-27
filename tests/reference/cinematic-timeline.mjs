import {ATTACK,smooth} from './attack-timeline.mjs';
export const SHOW=Object.freeze({revealAt:1.6,arrivalAt:6.8,attackAt:7,fireAt:7+ATTACK.fireAt,whitePeak:10.68,whiteHold:11.05,restoreAt:11.4,whiteEnd:13,end:14});
export function cinematicFrame(t,extra=0){
 const active=t>=0&&t<SHOW.end+extra,p=smooth((t-SHOW.revealAt)/(SHOW.arrivalAt-SHOW.revealAt));
 const phase=!active?'walk':t<SHOW.revealAt?'heard':t<4?'enter':t<SHOW.arrivalAt?'approach':t<SHOW.attackAt?'face':t<SHOW.fireAt?'cinematic-charge':t<SHOW.whitePeak?'cinematic-fire':t<SHOW.whiteHold?'whiteout':'return';
 const white=smooth((t-SHOW.fireAt)/(SHOW.whitePeak-SHOW.fireAt))*(1-smooth((t-SHOW.whiteHold)/(SHOW.whiteEnd-SHOW.whiteHold)));
 return {active,time:t,phase,progress:p,bodyVisible:active&&t>=SHOW.revealAt,restore:t>=SHOW.restoreAt,
  x:-5.5+6.85*p,z:-4.5*Math.pow(1-p,1.5),yaw:-Math.atan2(6.75*Math.sqrt(1-p),6.85)*(1-smooth((t-5.2)/1.6)),
  attackTime:t-SHOW.attackAt,white,viewerShot:t>=SHOW.fireAt&&t<SHOW.restoreAt,
  musicGain:active?(.025+.46*smooth(t/SHOW.attackAt)+.18*smooth((t-SHOW.attackAt)/3.3))*(1-smooth((t-SHOW.fireAt)/2.4)):0,
  sfxGain:active?(.18+.68*smooth(t/SHOW.fireAt))*(1-smooth((t-11.4)/2.1)):0};
}
