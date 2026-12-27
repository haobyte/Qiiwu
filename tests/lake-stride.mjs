import assert from 'node:assert/strict';
import {Group,Vector3,PerspectiveCamera,OrthographicCamera} from 'three';
import {desktopPatrol,lakePatrol,edgeFoot,placeCrawler,fitToe,LAKE_PERIOD} from './reference/guardian-route.mjs';
import {wadeFoot,wadePose,transferFoot,softenReach,SHORE_START,SHORE_END} from './reference/lake-stride.mjs';
import {solve} from './reference/leg-solver.js';

const legs=Array.from({length:6},(_,index)=>{
  const angle=(index+.5)*Math.PI/3;
  const radial=(r,y)=>new Vector3(r*Math.cos(angle),y,r*Math.sin(angle));
  const hip=radial(.18,-.125),knee=radial(.36,-.05),foot=radial(.43,-.282);
  const upperRest=knee.clone().sub(hip),lowerRest=foot.clone().sub(knee);
  return {hip,foot,target:foot.clone(),upperRest,lowerRest,l1:upperRest.length(),l2:lowerRest.length(),
    kneeBias:knee.clone().sub(hip.clone().lerp(foot,.5)),a:new Group(),b:new Group(),
    phase:(index%2)*.5+(index%3)*.02};
});
const floor=(x,z)=>-.14+.02*Math.cos(x*.86-z*.92);
const scale=2.2;
for(const t of [7,SHORE_START,SHORE_END,29]){
  for(const leg of legs){
    const point=s=>wadeFoot(wadePose(s),leg,scale,floor).point;
    assert(point(t-1e-6).distanceTo(point(t+1e-6))<.0001,'Jump at a shoreline gait change');
  }
}
for(const [w,h] of [[1728,1117],[1920,1080],[3440,1440],[900,1440]]){
  const aspect=w/h,notch={left:w/2-80,top:0,width:160,height:34};
  const camera=new PerspectiveCamera(360/Math.PI*Math.atan(Math.min(Math.tan(.38),.735/aspect)),aspect,.04,185);
  const flat=new OrthographicCamera(-aspect/2,aspect/2,.5,-.5,.01,30);
  flat.position.z=3;flat.updateMatrixWorld();
  for(const lake of [true,false]){
    const lens=lake?camera:flat,body=new Group(),prior=new Map();
    let firstContact,ceiling=false;
    for(let j=0;j<(lake?LAKE_PERIOD:50)*30;j++){
      const t=j/30;
      if(lake){
        camera.position.set(.67*Math.sin(t*.056),1.72+.028*Math.sin(t*.073),
          6.68+.18*Math.sin(t*.047)+Math.max(0,1.28-aspect)*6.8+Math.max(0,aspect-1.9)*2.8);
        camera.lookAt(.03,1.25,-3.68);camera.updateMatrixWorld();
      }
      const p=lake?lakePatrol(t,w,h,notch,lens):desktopPatrol(t,w,h,notch);
      const shore=p.water;
      if(shore){
        const {x,z}=shore.position;
        shore.ground=floor(x,z);
        body.position.set(x,shore.ground+(.282-.013)*scale,z);
        body.rotation.set(0,shore.yaw,0,'YXZ');body.scale.setScalar(scale);
      }
      placeCrawler(body,p,lens,w,h);
      body.updateMatrixWorld(true);
      for(const leg of legs){
        const crawl=edgeFoot(leg,p,w,h,lens);
        const step=shore?wadeFoot(shore,leg,scale,floor):null;
        let target=crawl.target;
        if(shore){
          const water=body.worldToLocal(step.point.clone());
          target=p.join===1?softenReach(leg,water):transferFoot(leg,target,water,p.join);
        }
        if(p.join<1)fitToe(target,body,lens,w,h,notch,p,crawl.height);
        const actual=solve(leg,target).actual;
        const foot=body.localToWorld(actual.clone());
        const previous=prior.get(leg);
        if(shore){
          assert(actual.distanceTo(leg.hip)<.975*(leg.l1+leg.l2),'Knee fully extended at '+t);
          if(previous?.y>0 && foot.y<=0)firstContact??=t;
          if(step.planted && previous?.step?.planted && step.phase>=previous.step.phase)
            assert(step.point.distanceTo(previous.step.point)<1e-6,'Unstable lake anchor');
        }
        prior.set(leg,{step,y:foot.y});
        const v=foot.project(lens),x=(1+v.x)*w/2,y=(1-v.y)*h/2;
        assert(x>=0 && x<=w && y>=0 && y<=h,'Clipped toe at '+[w,h,t,x,y]);
        if(x>=notch.left && x<=notch.left+notch.width)assert(y>=notch.height);
        if(p.zone==='top' && crawl.planted && Math.abs(x-w/2)>p.size*2.9){
          assert(y<8,'No floating above upper support');
          ceiling=true;
        }
      }
    }
    assert(ceiling);
    if(lake)assert(firstContact>5 && firstContact<6.55,'Contact must occur during bank transfer');
  }
}
console.log('Six solved toes, corners, cutout, water contacts and both bank transfers passed');
