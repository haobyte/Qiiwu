import {Matrix4, PerspectiveCamera, Vector3} from 'three';
import {smooth} from './attack-timeline.mjs';
import {plateEye, plateUniforms} from './lake-projection.js';

// Foot placements on sierra-cove.webp (1672 × 941), measured from its top left.
// Stay a few pixels below the snowy skyline, then follow granite under the trees.
// The shader clamps UVs beyond the photograph, hence the two level extensions.
const inverse=plateUniforms({userData:{}}).plateLens.value.clone().invert();
const anchors=[
  [-300,310],[-28,310],[0,310],[30,307],[72,317],[102,311],[157,323],[190,325],
  [227,319],[262,331],[307,339],[327,338],[370,349],[399,352],[431,347],
  [455,354],[474,351],[492,354],[513,351],[549,352],[583,348],[619,353],[658,354],[701,357],
  [734,353],[764,357],[804,364],[834,363],[876,371],[944,374],[982,370],
  [1000,372],[1065,364],[1110,383],[1140,391],[1184,376],[1213,369],
  [1255,354],[1295,345],[1323,352],[1363,337],[1390,335],[1434,320],
  [1490,306],[1540,325],[1580,317],[1624,299],[1672,284],[1700,284],[1972,284]
];
const ridge=anchors.map(([x,y])=>{
  // The distant sphere is centered on the world origin. Its shader projects
  // vec4(direction, 0), so discard the reference lens translation *before*
  // putting the point on the sphere. Keep the live camera translation.
  return new Vector3(2*x/1672-1,1-2*y/941,0).applyMatrix4(inverse).sub(plateEye).setLength(158);
});

// Match makeLake().update(0,w,h) when planning before the first rendered frame.
let initial;
function defaultCamera(aspect){
  if(initial?.aspect!==aspect){
    const fov=2*Math.atan(Math.min(Math.tan(.38),.735/aspect))*180/Math.PI;
    initial=new PerspectiveCamera(fov,aspect,.04,185);
    initial.position.set(0,1.72,6.68+Math.max(0,1.28-aspect)*6.8+Math.max(0,aspect-1.9)*2.8);
    initial.lookAt(.03,1.25,-3.68);
    initial.updateMatrixWorld();
  }
  return initial;
}

const view=new Matrix4(), probe=new Vector3();
const samples=Array.from({length:4},()=>new Vector3());
const secant=(a,b)=>(b.y-a.y)/(b.x-a.x);
const tangent=(a,b)=>a*b>0 ? 2*a*b/(a+b) : 0;

// CSS pixels, positive y down. Only the four knots surrounding x are needed
// for a smooth, shape-preserving cubic and its analytic screen-space slope.
function sample(x,w,h,camera){
  if(!(w>0 && h>0) || !Number.isFinite(x+w+h))return {y:0,slope:0,plateX:0};
  const lens=camera??defaultCamera(w/h);
  view.multiplyMatrices(lens.projectionMatrix,lens.matrixWorldInverse);
  const ndc=2*x/w-1;
  let lo=0,hi=ridge.length-1;
  while(hi-lo>1){
    const mid=(lo+hi)>>1;
    if(probe.copy(ridge[mid]).applyMatrix4(view).x<=ndc)lo=mid;
    else hi=mid;
  }
  for(let i=0;i<4;i++){
    const p=samples[i].copy(ridge[Math.max(0,Math.min(ridge.length-1,lo+i-1))]).applyMatrix4(view);
    p.x=(1+p.x)*w*.5;
    p.y=(1-p.y)*h*.5;
  }
  const [prev,left,right,next]=samples;
  const dx=right.x-left.x,dy=right.y-left.y,rate=dy/dx;
  const enter=lo===0?rate:tangent(secant(prev,left),rate);
  const exit=hi===ridge.length-1?rate:tangent(rate,secant(right,next));
  const t=(x-left.x)/dx;
  const a=enter+exit-2*rate,b=3*rate-2*enter-exit;
  const plateX=anchors[lo][0]+t*(anchors[hi][0]-anchors[lo][0]);
  return {y:left.y+dx*t*(enter+t*(b+a*t)),slope:enter+t*(2*b+3*a*t),plateX};
}

export function ridgeAt(x,w,h,camera){
  const {y,slope}=sample(x,w,h,camera);
  return {y,slope};
}

// The trail crosses behind snow spurs and granite shelves. Locate each
// crossing in the original photograph, so a camera pan cannot move the
// hidden parts of the trail relative to their respective peaks.
function fold(x){
  const spur=(left,tip,right)=>smooth((x-left)/(tip-left))*smooth((right-x)/(right-tip));
  return .74*spur(100,220,364)+spur(390,570,685)+.63*spur(708,808,941)
    +.84*spur(965,1054,1138)+.91*spur(1185,1298,1390)+spur(1390,1498,1618);
}

export function ridgeFootY(x,w,h,camera){
  const {y,plateX}=sample(x,w,h,camera);
  return y+Math.min(w,h,1250)*.008*fold(plateX);
}

// The feet follow the detailed trail. The chassis rides on a wider support
// polygon, so a single notch in the snow cannot jerk the whole rig around.
export function ridgePose(x,w,h,camera,baseSize){
  if(!(baseSize>0 && w>0 && h>0))return {y:0,roll:0,size:0,haze:0};
  const {plateX}=sample(x,w,h,camera);
  const distant=smooth((plateX-35)/510)*smooth((1350-plateX)/450);
  const granite=smooth((plateX-1110)/240),behind=fold(plateX);
  const size=baseSize*(.69-.18*distant+.15*granite-.045*behind);
  const haze=.33+.23*distant-.17*granite+.075*behind;
  // Wider displays cover more ground per frame, but the support must
  // remain within the reach of the front and rear legs.
  const d=Math.min(.32*size,Math.max(.25*size,.011*w));
  const level=i=>ridgeFootY(x+i*d,w,h,camera);
  const left=level(-2),midLeft=level(-1),center=level(0),midRight=level(1),right=level(2);
  const floor=(left+4*midLeft+8*center+4*midRight+right)/18;
  const slope=(right-left+2*(midRight-midLeft))/(8*d);
  const roll=-Math.atan(.6*Math.tanh(slope/.6));
  return {y:floor-.282*size/Math.cos(roll),roll,size,haze};
}

// Project skinned vertices through the main lake lens in every pass,
// including the reflection and the underwater pass. gl_FragCoord would
// instead refer to a different viewport in each of those passes.
export function ridgeMask(){
  const clip=new Matrix4(),depth=new Vector3(),origin=new Vector3(),scale=new Vector3();
  const lip=new Float32Array(17);
  const uniforms={uRidgeClip:{value:clip},uRidgeDepth:{value:depth},uRidgeLip:{value:lip}};
  function update(path,camera,w,h,body){
    depth.x=0;
    if(!path?.ridge || !camera?.isPerspectiveCamera || !body || !(w>0 && h>0 && path.size>0))return;
    const weight=smooth((path.ridge-.76)/.24);
    if(weight===0)return;
    const {x,y,size}=path;
    // Local screen coordinates in units of body size, with y pointing down.
    clip.set(w/(2*size),0,0,(w*.5-x)/size,
             0,-h/(2*size),0,(h*.5-y)/size,
             0,0,1,0,0,0,0,1).multiply(camera.projectionMatrix).multiply(camera.matrixWorldInverse);
    body.getWorldPosition(origin).applyMatrix4(camera.matrixWorldInverse);
    body.getWorldScale(scale);
    depth.set(weight,-origin.z,1/Math.max(.0001,scale.x));
    for(let i=0;i<lip.length;i++){
      const crest=sample(x+(i-8)*size*.1,w,h,camera);
      lip[i]=(crest.y-y)/size;
    }
  }
  return {uniforms,update};
}
