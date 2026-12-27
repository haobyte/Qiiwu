import assert from 'node:assert/strict';
import {Group,OrthographicCamera,PerspectiveCamera,Vector3} from 'three';
import {desktopPatrol,lakePatrol,notchPatrol,edgeFoot,placeCrawler,FIRST_STEP,LAKE_PERIOD} from './reference/guardian-route.mjs';
import {SHOW} from './reference/cinematic-timeline.mjs';
import {BIRTH,HIT,EXTRA} from './reference/palm-parry.mjs';
import {ridgePose} from './reference/ridge-path.mjs';

for(const [w,h] of [[1728,1117],[1920,1080],[3440,1440],[900,1440]]){
 const cutout={top:0,left:w/2-84,width:168,height:36};
 const cam=new PerspectiveCamera(360/Math.PI*Math.atan(Math.min(Math.tan(.38),.735*h/w)),w/h,.04,185);
 cam.position.set(.5,1.72,6.8);cam.lookAt(.03,1.25,-3.68);cam.updateMatrixWorld();
 const flat=new OrthographicCamera(-w/(2*h),w/(2*h),.5,-.5,.01,30);
 flat.position.z=3;flat.updateMatrixWorld();
 for(const c of [null,cutout]){
  const body=new Group();
  const leg={phase:.545,target:new Vector3(.26,-.282,-.32)};
  for(const lens of [flat,cam]){
   const center=c?c.left+c.width/2:w/2;
   let left=false,right=false,previous;
   for(let frame=0;frame<30*55;frame++){
    const pose=notchPatrol(FIRST_STEP+frame/30,w,h,c,lens===cam);
    assert.equal(pose.zone,'notch');
    assert(!pose.water && !pose.ridge);
    placeCrawler(body,pose,lens,w,h);
    const point=body.position.clone().project(lens);
    const x=(1+point.x)*w/2,y=(1-point.y)*h/2;
    assert(Math.abs(x-center)<=Math.min(w*.20,(c?.width??0)/2+pose.size*1.25));
    if(c&&lens===flat)assert(pose.inBar && y>=0 && y<c.height);
    else if(c)assert(Math.abs(x-center)<c.width/2 && y>c.height && pose.roll===Math.PI);
    else assert(y-pose.size*.35>=24 && y+pose.size*.35<h*.2);
    if(previous)assert(point.distanceTo(previous)<.038,'No teleports while turning near the notch');
    left ||= x<center-40;
    right ||= x>center+40;
    previous=point;
   }
   assert(left && right,'The short patrol visits both sides');
  }
  for(const lake of [false,true]){
   const camera=lake?cam:flat;
   const at=t=>lake?lakePatrol(t,w,h,c,cam):desktopPatrol(t,w,h,c);
   const seen=new Set();
   let prev=null,water=false;
   const period=lake?LAKE_PERIOD:50;
   for(let step=0;step<=period*30;step++){
    const p=at(step/30);
    seen.add(p.zone);
    if(p.zone==='water')water=water||Number.isFinite(p.water.distance);
    const crawl=edgeFoot(leg,p,w,h,cam);
    assert([p.x,p.y,p.size,p.walk,p.roll,p.yaw,p.steps,...crawl.target.toArray()].every(Number.isFinite));
    assert(p.size>0&&p.x>=0&&p.x<=w&&p.y>0&&p.y<=h);
    if(p.zone==='top'){
      const overNotch=c && p.x>=c.left && p.x<=c.left+c.width;
      if(overNotch)assert(p.y-p.size*.282>=c.height);
      if(!c || Math.abs(w/2-p.x)>c.width/2+p.size*2)assert(p.y-p.size*.282<=4);
    }
    if(p.zone==='ridge'){
      assert(Math.abs(p.y-ridgePose(p.x,w,h,cam,at(2).size).y)<1e-5);
      assert(p.size<at(2).size && p.haze>0);
    }
    body.position.set(0,0,0);body.rotation.set(0,0,0);body.scale.setScalar(1);
    if(p.water){
      body.position.copy(p.water.position);body.position.y=.48;
      body.rotation.y=p.water.yaw;body.scale.setScalar(2.2);
    }
    placeCrawler(body,p,camera,w,h);
    const projected=body.position.clone().project(camera);
    assert(projected.toArray().every(Number.isFinite));
    if(['left','right','top','bottom'].includes(p.zone) && !(lake && step/30>33.85 && step/30<53.25)){
      const foot=body.localToWorld(new Vector3(0,-.282,0)).project(camera);
      const dx=(foot.x-projected.x)*w/2,dy=(projected.y-foot.y)*h/2;
      const reach={right:dx,left:-dx,top:-dy,bottom:dy}[p.zone];
      assert(reach>.25*p.size,'Claws must point toward the supporting edge at '+step/30);
    }
    if(prev)assert(projected.distanceTo(prev)<.055,'Unexpected step at '+step/30);
    prev=projected;
   }
   for(const side of ['top','bottom','left','right'])assert(seen.has(side));
   for(const t of (lake?[5,31,35,52,56,57,70,71,78,79,91,92,96.8,98]:[8,9,23,24,33,34,48,49,50])){
     const before=edgeFoot(leg,at(t-.0001),w,h,camera);
     const after=edgeFoot(leg,at(t+.0001),w,h,camera);
     assert(before.target.distanceTo(after.target)<.002,'Foot continuity at '+t);
   }
   assert.equal(seen.has('ridge'),lake);assert.equal(water,lake);
   const duration=SHOW.end+EXTRA-SHOW.fireAt-HIT-BIRTH;
   const peek=at(FIRST_STEP+1.4),last=at(FIRST_STEP+duration);
   assert(peek.x>w*.88 && last.x>w*.88 && last.y>peek.y+h*.16);
   assert(Math.abs(peek.roll-last.roll)<1e-6,'No flip or drop on re-entry');
  }
 }
}
console.log('Notch-only patrol, side descent, edge continuity, mountain contacts, shore and post-parry re-entry passed');
