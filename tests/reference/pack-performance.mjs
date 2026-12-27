import {smooth} from './attack-timeline.mjs';

const TAU=Math.PI*2;
const keyScan=[0,.85,.85,-.72,-.72,.35,0];
export function idlePerformance(t){
 const q=((t/1.2)%6+6)%6,i=Math.floor(q);
 return {headYaw:keyScan[i]+(keyScan[i+1]-keyScan[i])*smooth(q-i),
   headPitch:.045*Math.sin(t*.7),circuit:.10+.18*(.5+.5*Math.sin(t*1.8))+.09*Math.pow(Math.max(0,Math.sin(t*.63)),6)};
}

function lateral(t){
 const p=smooth((t-1.8)/5);
 const approach=.072*Math.sin(p*TAU*1.15)*Math.sin(p*Math.PI);
 const gate=smooth((t-6.25)/.65)*(1-smooth((t-9.1)/.9));
 return approach+.073*Math.sin((t-6.25)*3.4)*gate;
}

export function showPerformance(t){
 const side=lateral(t),velocity=(lateral(t+.001)-lateral(t-.001))/.002;
 const close=smooth((t-6.25)/.65)*(1-smooth((t-9.1)/.9));
 const settle=1-smooth((t-9.1)/.9);
 const approachWalk=1-smooth((t-6.2)/.6);
 return {side,velocity,
   bodyYaw:.32*Math.sin((t-2)*2.1)*Math.sin(Math.PI*smooth((t-1.8)/5))+.30*Math.sin((t-6.25)*3.4+.7)*close,
   pitch:.012*Math.sin(t*6.4)*settle,roll:.023*Math.sin(t*4.1)*settle,
   walk:Math.max(.85*approachWalk,Math.min(1,Math.abs(velocity)*15)*close),
   strafe:close,sideDirection:Math.sign(velocity),
   headScan:.48*Math.sin(t*2.2)*(1-smooth((t-4.2)/2.1)),
   track:smooth((t-2)/2.3),circuit:.14+.20*(.5+.5*Math.sin(t*3.1))};
}

export function circuitLevel(t,charge=0,active=false){
 const idle=idlePerformance(t).circuit;
 if(!active)return idle;
 // Pulse faster as the cannon charges; only the engraved circuitry is affected.
 return .2+.28*charge+(.16+.36*charge)*(.5+.5*Math.sin(t*(4+charge*12)));
}
