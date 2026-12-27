import assert from 'node:assert/strict';
import {Group,OrthographicCamera,Vector2,Vector3} from 'three';
import {edgeEntrance,entranceFoot} from './reference/edge-entrance.mjs';
import {placeCrawler} from './reference/guardian-route.mjs';
import {solve} from './reference/leg-solver.js';
import {SHOW} from './reference/cinematic-timeline.mjs';

// Two alternating tripods on a synthetic radial rig. Check solved toes,
// not just the requested targets or a point beneath the body centre.
const legs=Array.from({length:6},(_,i)=>{
  const angle=(i+.5)*Math.PI/3;
  const point=(r,y)=>new Vector3(r*Math.cos(angle),y,r*Math.sin(angle));
  const hip=point(.18,-.12),knee=point(.36,-.05),target=point(.43,-.282);
  const upperRest=knee.clone().sub(hip),lowerRest=target.clone().sub(knee);
  const kneeBias=knee.clone().sub(hip.clone().lerp(target,.5));
  return {hip,target,kneeBias,upperRest,lowerRest,l1:upperRest.length(),l2:lowerRest.length(),
    phase:(i%2)*.5+(i%3)*.02,a:new Group(),b:new Group()};
});

for(const [w,h] of [[1728,1117],[1920,1080],[3440,1440],[900,1440]]){
  const camera=new OrthographicCamera(-w/(2*h),w/(2*h),.5,-.5,.01,30);
  camera.position.z=3;
  camera.updateMatrixWorld();
  const body=new Group(),prior=new Map();
  const at=t=>edgeEntrance(t,w,h,{top:0,left:w/2-80,width:160,height:33});
  let last=at(0),turns=0;
  for(let frame=0;frame<=SHOW.fireAt*120;frame++){
    const t=frame/120,p=at(t);
    assert(p.x>=w*.5-1e-6 && p.size>=last.size-1e-6);
    assert(p.size<last.size*1.015,'Avoid sudden zooms');
    assert(p.roll<=last.roll+1e-6 && p.yaw>=last.yaw-1e-6);
    if(t<=3)assert(p.x>w*.88 && p.y>=last.y,'Descend against the right edge');
    if(p.roll>.01 && p.roll<1.56)turns++;
    placeCrawler(body,p,camera,w,h,null,.003*Math.sin(t*10));
    let contacts=0;
    for(const leg of legs){
      const {target,planted,phase}=entranceFoot(leg,p);
      const {actual,reachError}=solve(leg,target);
      assert(reachError<1e-6,'Foot outside IK reach');
      const toe=body.localToWorld(actual).project(camera);
      const point=new Vector2((1+toe.x)*w/2,(1-toe.y)*h/2);
      assert(point.x>=0 && point.x<=w && point.y<h);
      if(t>1.6)assert(point.y>=0);
      const previous=prior.get(leg);
      if(planted){
        contacts++;
        if(previous?.planted && phase>=previous.phase){
          assert(point.distanceTo(previous.point)<1e-5,'A planted toe slid during the turn');
        }
        if(t<=2.4)assert(w-point.x<.05*p.size);
        if(t>=SHOW.arrivalAt)assert(Math.abs(point.y-.87*h)<1e-5);
      }
      prior.set(leg,{planted,phase,point});
    }
    assert(contacts>=3);
    if(t>=SHOW.arrivalAt){
      assert(contacts===6 && p.walk===0);
      assert(Math.abs(p.yaw+Math.PI/2)<1e-6 && Math.abs(p.x-w/2)<1e-5);
    }
    last=p;
  }
  assert(turns>90,'The corner must take time');
}
console.log('Slow edge entrance, corner, stance pinning and final facing passed');
