import {smooth} from './attack-timeline.mjs';
import {SHOW} from './cinematic-timeline.mjs';

const TAU=Math.PI*2;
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

const NOTCH_ENTRANCE={revealAt:.12,exitAt:1.8};

// Screen coordinates keep the first frame aligned to the real camera cutout.
// One camera and one continuous viewport carry the tiny pet into the close-up.
export function notchEntranceFrame(t,cutout,screen,size={width:60,height:44}){
 const exit=smooth((t-NOTCH_ENTRANCE.revealAt)/(NOTCH_ENTRANCE.exitAt-NOTCH_ENTRANCE.revealAt));
 const approach=smooth((t-NOTCH_ENTRANCE.exitAt)/(SHOW.arrivalAt-NOTCH_ENTRANCE.exitAt));
 const startX=cutout.left+cutout.width-32+58*exit;
 const startY=cutout.top+cutout.height/2;
 const height=size.height+(Math.min(screen.height*1.2,screen.width/1.05)-size.height)*Math.pow(approach,1.2);
 const width=height*size.width/size.height;
 const performance=showPerformance(t);
 const centerX=startX+(screen.width*.5-startX)*approach+screen.width*performance.side;
 const centerY=startY+(screen.height*.52-startY)*approach;
 return {viewport:{left:centerX-width/2,top:centerY-height/2,width,height},
   yaw:-Math.PI/2*smooth(approach),progress:approach,exit,
   bodyVisible:t>=NOTCH_ENTRANCE.revealAt&&t<SHOW.restoreAt,
   phase:t<NOTCH_ENTRANCE.exitAt?'notch-exit':t<SHOW.arrivalAt?'approach':null};
}
