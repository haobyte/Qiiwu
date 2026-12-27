export const ATTACK = Object.freeze({lockEnd:.75,chargeEnd:3.30,fireAt:3.48,beamEnd:3.78,impactEnd:4.35,end:5.55});
const clamp=v=>Math.max(0,Math.min(1,v));
export const smooth=v=>{const t=clamp(v);return t*t*(3-2*t);};
export function attackFrame(t){
  const active=t>=0&&t<ATTACK.end;
  const phase=!active?'walk':t<ATTACK.lockEnd?'lock':t<ATTACK.chargeEnd?'charge':t<ATTACK.fireAt?'flash':t<ATTACK.beamEnd?'fire':t<ATTACK.impactEnd?'impact':'recover';
  const charge=clamp((t-ATTACK.lockEnd)/(ATTACK.chargeEnd-ATTACK.lockEnd));
  const shot=t-ATTACK.fireAt;
  return {active,phase,time:t,charge,brace:active?smooth(t/.4)*(1-smooth((t-ATTACK.impactEnd)/(ATTACK.end-ATTACK.impactEnd))):0,
    tracking:active&&t<ATTACK.chargeEnd,
    aim:active&&t<ATTACK.fireAt?1:0,
    flash:phase==='flash'?smooth((t-ATTACK.chargeEnd)/.12):phase==='fire'?Math.exp(-shot*20):0,
    beam:phase==='fire'?Math.min(1,shot/.035)*Math.pow(1-clamp(shot/(ATTACK.beamEnd-ATTACK.fireAt)),.45):0,
    impact:shot>=.06&&t<ATTACK.impactEnd?Math.exp(-(shot-.06)*3.2):0,
    recoil:shot>=0?Math.sin(Math.min(1,shot/.15)*Math.PI/2)*Math.exp(-shot*7):0,
    malice:active?(.12+.88*smooth(charge))*(1-smooth((t-ATTACK.beamEnd)/(ATTACK.end-ATTACK.beamEnd))):0,
    sfxGain:active?(.14+.72*smooth(t/ATTACK.fireAt))*(1-smooth((t-4.2)/(ATTACK.end-4.2))):0};
}
