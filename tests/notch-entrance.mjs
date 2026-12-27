import assert from 'node:assert/strict';
import {notchEntranceFrame,NOTCH_ENTRANCE} from './reference/notch-entrance.mjs';
import {SHOW} from './reference/cinematic-timeline.mjs';
for(const screen of [{width:1728,height:1117},{width:1512,height:982}]){
 const cutout={left:(screen.width-185)/2,top:0,width:185,height:32};
 const start=notchEntranceFrame(0,cutout,screen),v=start.viewport;
 assert.ok(v.left>=cutout.left&&v.left+v.width<=cutout.left+cutout.width,'Must start inside the real cutout');
 assert.equal(start.bodyVisible,false);
 assert.equal(notchEntranceFrame(.3,cutout,screen).bodyVisible,true,'Reveal must begin promptly');
 let previous=start;
 for(let t=.01;t<=SHOW.arrivalAt;t+=.01){
   const next=notchEntranceFrame(t,cutout,screen);
   assert.ok(next.viewport.height>=previous.viewport.height,'Size cannot shrink during the approach');
   assert.ok(Math.abs(next.viewport.left-previous.viewport.left)<6&&Math.abs(next.viewport.top-previous.viewport.top)<6,'Position cannot jump');
   assert.ok(Math.abs(next.yaw-previous.yaw)<.02,'Heading must turn continuously');
   previous=next;
 }
 for(const t of [NOTCH_ENTRANCE.exitAt,SHOW.arrivalAt]){
   const a=notchEntranceFrame(t-1e-7,cutout,screen),b=notchEntranceFrame(t+1e-7,cutout,screen);
   assert.ok(Math.abs(a.viewport.height-b.viewport.height)<.001);
 }
 const end=notchEntranceFrame(SHOW.arrivalAt,cutout,screen);
 assert.ok(end.viewport.height>start.viewport.height*20);
 const settled=notchEntranceFrame(10.1,cutout,screen);
 assert.ok(Math.abs(settled.viewport.left+settled.viewport.width/2-screen.width/2)<.001);
 assert.equal(end.yaw,-Math.PI/2);
 assert.equal(notchEntranceFrame(SHOW.restoreAt,cutout,screen).bodyVisible,false);
}
console.log(JSON.stringify({startsInsideRealNotch:true,promptReveal:true,continuousGrowth:true,continuousPosition:true,
  continuousHeading:true,centeredFacingViewer:true,hidesBeforeNativeRestore:true}));
