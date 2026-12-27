import {smooth} from './attack-timeline.mjs';
export const GAIT={period:1.55,stance:.64,stride:.043,lift:.055};
export function legStep(time,phase,side,brace=0){
 const p=((time/GAIT.period+phase)%1+1)%1;
 if(p<GAIT.stance)return {phase:p,planted:true,x:(GAIT.stride-2*GAIT.stride*p/GAIT.stance)*(1-brace),y:0,side:0,curl:0};
 const u=(p-GAIT.stance)/(1-GAIT.stance),a=GAIT.stride;
 // Endpoint speeds match the backward stance stroke: lift, swing, then settle.
 const m=-2*a*(1-GAIT.stance)/GAIT.stance;
 const x=(2*u*u*u-3*u*u+1)*(-a)+(u*u*u-2*u*u+u)*m+(-2*u*u*u+3*u*u)*a+(u*u*u-u*u)*m;
 const arc=Math.pow(Math.sin(Math.PI*u),1.5),release=1-smooth((u-.56)/.44);
 return {phase:p,planted:false,x:x*(1-brace),y:GAIT.lift*arc*(1-brace),side:side*.008*Math.sin(Math.PI*u)**2*(1-brace),curl:-.56*smooth(u/.22)*release*(1-brace)};
}

export function terrainStep(t,phase){
 const period=.82,stance=.61,p=((t/period+phase)%1+1)%1;
 if(p<stance)return {phase:p,planted:true,x:.065*(1-2*p/stance),y:0,side:0,curl:0};
 const u=(p-stance)/(1-stance),arc=Math.sin(Math.PI*u);
 return {phase:p,planted:false,x:.065*(2*smooth(u)-1),y:.075*arc**1.5,side:0,curl:-.6*arc};
}
