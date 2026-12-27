import {smooth} from './attack-timeline.mjs';
import {SHOW} from './cinematic-timeline.mjs';
import {showPerformance} from './pack-performance.mjs';

export const NOTCH_ENTRANCE={revealAt:.12,exitAt:1.8};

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
