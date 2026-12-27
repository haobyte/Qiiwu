import * as T from 'three';
import {smooth} from './attack-timeline.mjs';
import {SHORE_START,wadePose} from './lake-stride.mjs';
import {ridgePose,ridgeFootY} from './ridge-path.mjs';

const pi=Math.PI, half=pi/2, mix=T.MathUtils.lerp;
const ramp=(t,a,b)=>smooth((t-a)/(b-a));
const turn=(a,b,u)=>a+Math.atan2(Math.sin(b-a),Math.cos(b-a))*u;
export const FIRST_STEP=-1.35, LAKE_PERIOD=98;
const contact=.282;

// The same orthogonal frame describes a walk along glass and a walk on
// the skyline. X is forward and local -Y points into the supporting edge.
function frame(zone,x,y,size,yaw,roll,steps,walk=1){
  return {zone,x,y,size,yaw,roll,steps,walk,haze:0,join:0};
}
function track(w,h,cutout){
  const size=Math.min(144,Math.max(76,Math.min(w,h)*.119),w*.25,h*.25);

  const pad=size*contact+3;
  const r=size*.82,ceiling=pad,bottom=h-pad;
  return {size,r,left:pad,right:w-pad,ceiling,bottom,start:ceiling+r};
}
function down(t,w,h,cutout,lake){
  const {size,r,start,right,bottom}=track(w,h,cutout);
  const end=lake?h*.665:bottom-r;
  const span=lake?5:8;
  const y=t<0?mix(-.49*size,start,ramp(t,FIRST_STEP,0)):mix(start,end,ramp(t,0,span));
  return frame('right',right,y,size,-pi,half,y/size,Math.min(1,Math.abs(Math.sin(t<0?pi*(t-FIRST_STEP)/-FIRST_STEP:pi*t/span))*4));
}

// Straight sections use the distance covered as the leg clock. Round the
// corners with a quarter circle so the claws keep contact while turning.
function corner(cx,cy,r,a,u,size,heading,steps,walk=1){
  const theta=a+(heading===0?-1:1)*u*half;
  const p=frame('corner',cx+Math.cos(theta)*r,cy+Math.sin(theta)*r,size,heading,half-theta,
    steps+(r/size+contact)*u*half,walk);
  p.radius=r/size+contact;
  p.arc=u*half;
  return p;
}
// Follow the real cutout only where it exists. A permanent inset along the
// entire top edge leaves the upside-down feet hanging in open sky.
function topOffset(x,cutout,size){
  if(!cutout)return 0;
  const gap=Math.max(0,cutout.left-x,x-cutout.left-cutout.width);
  return (cutout.top+cutout.height)*(1-ramp(gap,.48*size,1.94*size));
}
function overhead(x,y,size,yaw,steps,cutout){
  const offset=at=>topOffset(at,cutout,size);
  const slope=(offset(x+size*.3)-offset(x-size*.3))/(size*.6);
  const p=frame('top',x,y+offset(x),size,yaw,pi-Math.atan(slope),steps);
  p.roof=offset;
  return p;
}

// On the desktop the pet can walk along the menu bar and pass behind
// the camera housing. Wallpaper sits below the menu bar, so the claws
// hang from its lower lip instead. Never invent a cutout on other screens.
export function notchPatrol(t,w,h,cutout,lake=false){
  const inBar=!!cutout&&!lake;
  const hanging=!!cutout&&lake;
  const size=inBar?Math.min(56,cutout.height*1.34):Math.min(74,Math.max(52,h*.061),w*.18,h*.16);
  const center=cutout?cutout.left+cutout.width/2:w/2;
  const top=cutout?cutout.top+cutout.height:24;
  const y=inBar?top-size*contact-3:hanging?top+size*contact+4:top+size*.43+2;
  const radius=cutout?cutout.width/2:0;
  const span=inBar?radius+size*1.12:hanging?Math.max(size*.32,radius-size*.43):size*1.22;
  const distance=Math.min(span,w*.19,Math.max(0,Math.min(center,w-center)-size*.65));
  const clock=Math.max(0,t-FIRST_STEP),pass=Math.floor(clock/12),local=clock-pass*12;
  const side=pass%2===0?1:-1;
  const u=ramp(local,.6,8.6),pivot=ramp(local,9.25,11.25);
  // Cross the fully occluded middle briefly, without accelerating the
  // visible part of the walk. Each end gets a pause and a turn to camera.
  const hidden=inBar?Math.max(0,Math.min(radius,distance)-size*.7):0;
  const travel=2*((distance-hidden)*u+hidden*ramp(u,.46,.54));
  const facing=hanging?-side:side;
  const yaw=-half-facing*half*Math.cos(pi*pivot);
  const moving=ramp(local,.6,1.45)*(1-ramp(local,7.75,8.6));
  const p=frame('notch',center+side*(distance-travel),y,size,yaw,hanging?pi:0,
    travel/size+.7*pivot,moving+.66*Math.sin(pi*pivot));
  p.look=facing*.88*(1-ramp(local,0,2.7)-ramp(local,9.5,11.95));
  p.inBar=inBar;
  return p;
}

export function desktopPatrol(t,w,h,cutout){
  const {size,r,start,left,right,bottom,ceiling}=track(w,h,cutout);
  const arc=(r/size+contact)*half,across=(right-left-2*r)/size,up=(bottom-r-start)/size;
  const br=(bottom-r)/size,bl=br+arc+across,tl=bl+arc+up,tr=tl+arc+across;
  if(t>=0)t%=50;
  if(t<8)return down(t,w,h,cutout,false);
  if(t<9)return corner(right-r,bottom-r,r,0,t-8,size,-pi,br,ramp(t,8,8.2));
  if(t<23){
    const u=(t-9)/14;
    return frame('bottom',mix(right-r,left+r,u),bottom,size,-pi,0,br+arc+across*u);
  }
  if(t<24)return corner(left+r,bottom-r,r,half,t-23,size,-pi,bl);
  if(t<33){
    const u=(t-24)/9;
    return frame('left',left,mix(bottom-r,start,u),size,-pi,-half,bl+arc+up*u);
  }
  if(t<34)return corner(left+r,start,r,pi,t-33,size,-pi,tl);
  if(t<48){
    const u=(t-34)/14;
    return overhead(mix(left+r,right-r,u),ceiling,size,-pi,tl+arc+across*u,cutout);
  }
  if(t<49)return corner(right-r,start,r,pi+half,t-48,size,-pi,tr,1-ramp(t,48.8,49));
  return frame('right',right,start,size,-pi,half,start/size,0);
}

function blend(a,b,u,zone){
  const p=frame(zone,mix(a.x,b.x,u),mix(a.y,b.y,u),mix(a.size,b.size,u),
    turn(a.yaw,b.yaw,u),turn(a.roll,b.roll,u),mix(a.steps,b.steps,u),mix(a.walk,b.walk,u));
  p.haze=mix(a.haze,b.haze,u);
  p.ridge=mix(a.ridge??0,b.ridge??0,u);
  return p;
}

// The far walk uses the same reference lens as the lake background. Turn
// around the two ends of the ridge, then hang beneath the top of the display.
export function lakePatrol(t,w,h,cutout,camera){
  if(t>=0)t%=LAKE_PERIOD;
  const {size,r,start,left,right,ceiling,bottom}=track(w,h,cutout);
  const u=(a,b)=>ramp(t,a,b);
  if(t<5)return down(t,w,h,cutout,true);
  if(t<31){
    const join=u(5,7)*(1-u(29,31));
    const water=wadePose(t,w/h);
    const p=t<SHORE_START?down(5,w,h,cutout,true):frame('left',left,h*.665,size,-pi,-half,0);
    p.zone=join===1?'water':'bank';
    p.join=join;p.water=water;
    // The front legs turn onto the bank before the rear pair lets go.
    p.turn=u(5.06,6.46)*(1-u(29.54,30.94));
    p.walk=water.walk*u(5,5.3)*(1-u(30.7,31));
    p.steps=(t<SHORE_START?h*.665/size+(t-5)*1.5:(t-31)*1.5);
    return p;
  }
  const ridge=x=>{
    const {y,roll,size:span,haze}=ridgePose(x,w,h,camera,size);
    const p=frame('ridge',x,y,span,0,roll,x/(size*.69),u(35,35.6)*(1-u(51.4,52)));
    p.haze=haze;
    p.ridge=1;
    return p;
  };
  if(t<35){
    const wall=frame('left',left,h*.665,size,-pi,-half,0);
    const peak=ridge(left+size*.47);
    const v=u(31,35);
    wall.y=mix(wall.y,peak.y,v);
    wall.walk=u(31,31.35);
    wall.steps=(h*.665-wall.y)/size;
    peak.steps=wall.steps;
    const p=blend(wall,peak,u(33.36,35),'left');
    p.x+=size*.125*Math.sin(pi*p.ridge);
    return p;
  }
  if(t<52){
    const x=mix(left+size*.47,right-size*.48,u(35,52));
    return ridge(x);
  }
  if(t<56){
    const peak=ridge(right-size*.48);
    const wall=frame('right',right,mix(peak.y,start,u(52,56)),size,0,half,0,1-u(55.65,56));
    wall.steps=peak.steps+(peak.y-wall.y)/size;
    const p=blend(peak,wall,u(52,53.54),'right');
    p.x-=size*.12*Math.sin(pi*p.ridge);
    return p;
  }
  const arc=(r/size+contact)*half,across=(right-left-2*r)/size,downward=(bottom-r-start)/size;
  const tl=arc+across,bl=tl+arc+downward,br=bl+arc+across;
  if(t<57)return corner(right-r,start,r,0,t-56,size,0,0,u(56,56.2));
  if(t<70){
    const x=mix(right-r,left+r,(t-57)/13);
    return overhead(x,ceiling,size,0,arc+(right-r-x)/size,cutout);
  }
  if(t<71)return corner(left+r,start,r,pi+half,t-70,size,0,tl);
  if(t<78){
    const y=mix(start,bottom-r,(t-71)/7);
    return frame('left',left,y,size,0,-half,tl+arc+(y-start)/size);
  }
  if(t<79)return corner(left+r,bottom-r,r,pi,t-78,size,0,bl);
  if(t<91){
    const x=mix(left+r,right-r,(t-79)/12);
    return frame('bottom',x,bottom,size,0,0,bl+arc+(x-left-r)/size);
  }
  if(t<92)return corner(right-r,bottom-r,r,half,t-91,size,0,br);
  const y=mix(bottom-r,start,u(92,96.8));
  return frame('right',right,y,size,-pi*u(96.8,98),half,br+arc+(bottom-r-y)/size,1-u(96.4,96.8));
}

export function edgeFoot(leg,p,w,h,camera){
  const period=.35, stance=.565;
  const phase=T.MathUtils.euclideanModulo(p.steps/period+leg.phase,1);
  const u=Math.max(0,(phase-stance)/(1-stance));
  const lift=Math.sin(pi*u);
  const target=leg.target.clone();
  if(leg.hip){
    target.x=mix(target.x,leg.hip.x,.11);
    target.z=mix(target.z,leg.hip.z,.065);
  }
  target.x+=(phase<stance?(.5*stance-phase):stance*(smooth(u)-.5))*period*p.walk;
  if(p.radius){
    // Map the sole onto the rounded support instead of walking along
    // the tangent through the outside of the display.
    const angle=T.MathUtils.clamp(target.x/p.radius,-p.arc,half-p.arc);
    const extra=target.x-angle*p.radius;
    const bend=ramp(p.arc,0,.28)*(1-ramp(p.arc,half-.28,half));
    target.x=mix(target.x,p.radius*Math.sin(angle)+extra*Math.cos(angle),bend);
    target.y+=bend*(p.radius*(1-Math.cos(angle))+extra*Math.sin(angle));
  }
  if(p.roof){
    const s=Math.sin(p.roll),c=Math.cos(p.roll);
    const dx=target.x*Math.cos(p.yaw);
    const x=p.x+(c*dx-s*target.y)*p.size;
    target.y+=T.MathUtils.clamp((p.roof(p.x)-p.roof(x)-s*dx*p.size)/(c*p.size),-.052,.065);
  }
  if(p.ridge && Math.abs(p.roll)<1.2){
    const c=Math.cos(p.roll),s=Math.sin(p.roll);
    const x=p.x+(c*target.x-s*target.y)*p.size;
    const floor=ridgeFootY(x,w,h,camera);
    const desired=((p.y-floor)/p.size-s*target.x)/c;
    target.y+=T.MathUtils.clamp(desired-target.y,-.07,.065)*smooth((p.ridge-.75)*4);
  }
  const height=.116*lift*p.walk;
  target.y+=height;
  return {target,curl:-.53*lift*p.walk,phase,planted:phase<stance,height};
}

// Place the rig itself in front of the lens, never an image of it. The near
// shore joins a world-space gait, so return its exact position at full weight.
export function placeCrawler(body,p,camera,w,h,flip,bob=0){
  if(p.join===1)return;
  const waterPosition=body.position.clone(),waterRotation=body.quaternion.clone(),waterScale=body.scale.x;
  const perspective=camera.isPerspectiveCamera;
  // Keep the toes against the near bank through the pivot. Move into
  // the lake's depth plane before growing to the full wading scale.
  const bank=p.water&&perspective;
  const waterDepth=bank?-waterPosition.clone().applyMatrix4(camera.matrixWorldInverse).z:0;
  const depth=bank?mix(2.2,waterDepth,smooth(p.join/.46))
    :perspective?2.2+p.haze*75:camera.position.z;
  const unit=perspective?2*depth*Math.tan(T.MathUtils.degToRad(camera.fov/2))/h:1/h;
  const offset=(flip?.hop??0)*p.size;
  if(p.zone==='entry')bob=0;
  body.position.set((p.x-w*.5)*unit,(h*.5-p.y)*unit,-depth)
    .applyMatrix4(camera.matrixWorld);
  const a=p.roll, normal=new T.Vector3(-Math.sin(a),Math.cos(a),0).applyQuaternion(camera.quaternion);
  body.position.addScaledVector(normal,(offset+bob*p.size)*unit);
  body.scale.setScalar(p.size*unit*(flip?.scale??1));
  body.rotation.set(0,p.yaw,p.roll+(flip?.roll??0),'ZYX');
  if(perspective){
    // At the sides of a wide lens align the depth axis with the viewing ray,
    // not the centre axis, so the near pair of claws never disappears offscreen.
    const basis=new T.Matrix4().lookAt(camera.position,body.position,camera.up);
    body.quaternion.premultiply(new T.Quaternion().setFromRotationMatrix(basis));
    const margin=(p.size*.058)*Math.min(1,Math.abs(p.x/w-.5)*2);
    const vertical=(p.size*.018)*Math.min(1,Math.abs(p.y/h-.5)*2);
    const adjust=new T.Vector3((1-2*p.x/w)*margin,(2*p.y/h-1)*vertical,0);
    body.position.addScaledVector(adjust.applyQuaternion(camera.quaternion),unit*(1-smooth(p.haze/.16)));
  }else body.quaternion.premultiply(camera.quaternion);
  if(p.join>0){
    body.position.lerp(waterPosition,p.join);
    if(bank){
      // A low weight transfer: reach down first, roll the hips over the
      // planted front tripod, then release the trailing legs.
      const load=smooth(p.join/.48)*(1-smooth((p.join-.48)/.52));
      const footY=mix(.08,p.water.ground??-.1,p.join);
      const touch=footY+contact*mix(body.scale.x,waterScale,p.join);
      body.position.y=mix(body.position.y,touch,load*.86);
    }
    body.quaternion.slerp(waterRotation,p.turn??p.join);
    body.scale.setScalar(mix(body.scale.x,waterScale,p.join));
  }
}

// Account for the off-axis lens and the actual six rest offsets. A body
// whose centre clears a corner can still put its leading toe off screen.
export function fitToe(target,body,camera,w,h,cutout,p,height){
  const point=target.clone().applyMatrix4(body.matrixWorld).project(camera);
  const x=(point.x+1)*w/2,y=(1-point.y)*h/2;
  const margin=Math.min(5,Math.min(w,h)*.006);
  const top=cutout && x>cutout.left-margin && x<cutout.left+cutout.width+margin
    ?cutout.top+cutout.height:0;
  let safeX=T.MathUtils.clamp(x,margin,w-margin);
  let safeY=T.MathUtils.clamp(y,top+margin,h-margin);
  if(!p.ridge && !p.water){
    const gap=margin+height*p.size;
    if(p.zone==='top')safeY=gap+Math.max(top,p.roof(x));
    if(p.zone==='bottom')safeY=h-gap;
    if(p.zone==='right')safeX=w-gap;
    if(p.zone==='left')safeX=gap;
  }
  if(safeX!==x || safeY!==y){
    point.x=2*safeX/w-1;point.y=1-2*safeY/h;
    target.copy(body.worldToLocal(point.unproject(camera)));
  }
  return target;
}
