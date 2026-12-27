import {Vector3,MathUtils} from 'three';
import {smooth} from './attack-timeline.mjs';
import {inspectGlass} from './palm-parry.mjs';
import {splashPoint,REDIRECT_HIT} from './ricochet.mjs';

// Translate the eye to the opening in the broken glass. The actual rig
// approaches along the view ray; the lake camera and the glass stay put.
export function lookThroughGlass(age,body,eye,camera,view,w,h){
  const {near,glance}=inspectGlass(age);
  if(near<=0)return;
  const point=eye.getWorldPosition(new Vector3());
  const pixel=(x,y)=>new Vector3((x-view.left)*2/view.width-1,1-(y-view.top)*2/view.height,
    point.clone().project(camera).z).unproject(camera);
  const center=pixel(w*.5+glance*Math.min(w,h)*.018,h*(.51+.009*Math.sin(4*age)));
  const span=center.distanceTo(pixel(w*.5,h*.51+Math.min(w,h)));
  const factor=Math.max(1,span*2.85/body.scale.x);
  // Keep enough distance to avoid clipping the projecting tips of the legs.
  const zoom=MathUtils.lerp(1,factor,near);
  const approach=camera.isPerspectiveCamera?Math.min(zoom,2.15):1;
  const destination=point.clone().lerp(center,near).sub(camera.position)
    .multiplyScalar(1/approach).add(camera.position);
  body.position.sub(point).multiplyScalar(zoom/approach).add(destination);
  body.scale.multiplyScalar(zoom/approach);
  body.updateMatrixWorld(true);
}

export function redirectTarget(direction,lake,w,h){
  if(!lake)return direction==='left'?{x:12,y:.42*h}:direction==='right'?{x:w-12,y:.42*h}:{x:w*.5,y:h-12};
  if(direction==='left'){
    // Crown of the fractured rock on the left bank.
    const tip=new Vector3(-3.28,.46,-1.8).project(lake.camera);
    return {x:w*MathUtils.clamp((1+tip.x)*.5,.05,.4),y:h*(1-tip.y)*.5};
  }
  const x=direction==='right'?.63:.5,y=direction==='right'?.66:.84;
  for(const dy of [0,-.04,.04,-.08,.08]){
    if(lake.waterPoint(x,y+dy))return {x:x*w,y:(y+dy)*h};
  }
  return {x:x*w,y:y*h};
}

// Water impulses are emitted once even when several frames are dropped.
export function redirectWater(show,p,lake,w,h){
  p.lake=!!lake;
  p.target=show.target??=redirectTarget(p.direction,lake,w,h);
  if(!lake||p.direction==='left')return;
  show.impulses??=0;
  const sweep=p.direction==='right';
  while(show.impulses<(sweep?6:1)){
    const q=splashPoint(p.target,w,h,show.impulses);
    if(p.age<REDIRECT_HIT+q.delay)break;
    const index=show.impulses++;
    const at=lake.waterPoint(q.x/w,q.y/h);
    if(!at)continue;
    lake.impact(at.x,at.z,sweep?.17:.34,sweep?.29:.52);
    for(let i=0;i<(sweep?3:12);i++){
      const a=i*2.399+index,dx=Math.cos(a),dz=Math.sin(a);
      lake.footfall(at.x+.18*dx,at.z+.18*dz,.76,sweep?3.5:6,dx*3,dz*3,i%6);
    }
  }
}

export function drawTimeStop(ctx,w,h,age){
  if(age<0||age>1.2)return;
  const unit=Math.min(w,h), fade=smooth(age/.18)*(1-smooth((age-.73)/.4));
  const t=age<.74?age/12:.74/12+age-.74;
  ctx.save();
  ctx.translate(w/2,h/2);
  // Suspended refractive beads with a distant blue rim and a warm specular pin.
  for(let i=0;i<52;i++){
    const a=i*2.39996,d=(.19+(i%17)*.023+t*(.19+i%4*.09))*unit;
    const x=d*Math.cos(a),y=d*Math.sin(a)+unit*(t*t*.74-.18*t);
    const r=unit*(.002+.008*((i*7)%13)/13);
    ctx.globalAlpha=fade;
    const g=ctx.createRadialGradient(x-.35*r,y-.36*r,0,x,y,r);
    g.addColorStop(0,'#fffce1');g.addColorStop(.22,'#d9feff9a');g.addColorStop(.63,'#07274545');g.addColorStop(1,'#90e6ffcf');
    ctx.fillStyle=g;ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.fill();
  }
  ctx.restore();
}
