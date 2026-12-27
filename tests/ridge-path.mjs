import assert from 'node:assert/strict';
import {Group, PerspectiveCamera, Raycaster, Sphere, Vector3, Vector4} from 'three';
import {ridgeAt, ridgeFootY, ridgeMask, ridgePose} from './reference/ridge-path.mjs';

// An eye at the center of the sphere, rotated to the original bearing,
// sees the plate in its own pixel coordinates.
const plate=new PerspectiveCamera(48,1672/941,.04,200);
plate.lookAt(0,1.25-1.67,-3.68-6.35);
plate.updateMatrixWorld();
const original=x=>ridgeAt(x,1672,941,plate);
for(const [x,skyline] of [[0,303],[30,300],[102,304],[187,318],[227,313],[368,343],
  [399,341],[583,338],[730,347],[876,364],[944,368],[1065,356]]){
  const {y}=original(x);
  assert(y>skyline && y<skyline+14,`Feet clear the sky and follow the ridge at ${x}`);
}
assert(original(1110).y>380 && original(1110).slope>0);
assert(original(1140).y>original(1295).y && original(1250).slope<0);
assert(Math.abs(original(1672).y-284)<1);

// Independently trace the foot ray back through the sphere and the
// reference projection. Using the live eye as the sphere center would
// miss the photographed snow line when the camera moves.
const ray=new Raycaster(),sphere=new Sphere(new Vector3(),158),point=new Vector3();
let maxDrift=0;
for(const [w,h] of [[1440,900],[1920,1080],[3440,1440],[900,1440]]){
  const aspect=w/h;
  const fov=360/Math.PI*Math.atan(Math.min(Math.tan(.38),.735/aspect));
  const camera=new PerspectiveCamera(fov,aspect,.04,185);
  for(const t of [0,25,49,85,112]){
    camera.position.set(.67*Math.sin(t*.056),1.72+.028*Math.sin(t*.073),
      6.68+.18*Math.sin(t*.047)+Math.max(0,1.28-aspect)*6.8+Math.max(0,aspect-1.9)*2.8);
    camera.lookAt(.03,t===49?.61:1.25,-3.68);
    camera.updateMatrixWorld();
    const before=camera.matrixWorldInverse.clone();
    for(let i=0;i<=300;i++){
      const x=w*i/300;
      const {y,slope}=ridgeAt(x,w,h,camera);
      assert(y>0 && y<h*.5 && Math.abs(slope)<.8);
      if(t===0){
        const fallback=ridgeAt(x,w,h);
        assert(Math.abs(y-fallback.y)<1e-8 && Math.abs(slope-fallback.slope)<1e-8);
      }
      const dx=.001;
      const dy=ridgeAt(x+dx,w,h,camera).y-ridgeAt(x-dx,w,h,camera).y;
      assert(Math.abs(dy/(2*dx)-slope)<.001);
      ray.setFromCamera({x:2*x/w-1,y:1-2*y/h},camera);
      assert(ray.ray.intersectSphere(sphere,point));
      point.project(plate);
      const u=Math.max(.0005,Math.min(.9995,(point.x+1)/2));
      maxDrift=Math.max(maxDrift,Math.abs((1-point.y)*941/2-original(u*1672).y));
    }
    assert(camera.matrixWorldInverse.equals(before));
  }
}
assert(maxDrift<.4,`Ridge drifted by ${maxDrift} source pixels`);
console.log('Ridge silhouette, camera motion, aspect ratios and continuous slopes passed');

const far=ridgePose(570,1672,941,plate,112), near=ridgePose(1580,1672,941,plate,112);
assert(near.size>far.size*1.5 && near.haze<far.haze*.5);
assert(ridgeFootY(570,1672,941,plate)>original(570).y+6);
assert.equal(ridgeFootY(690,1672,941,plate),original(690).y);
const mask=ridgeMask(),body=new Group();
const {uRidgeDepth:depth,uRidgeClip:clip,uRidgeLip:lip}=mask.uniforms;
for(const [w,h] of [[1280,720],[1728,1117],[3440,1440],[900,1440]]){
  const camera=new PerspectiveCamera(360/Math.PI*Math.atan(Math.min(Math.tan(.38),.735*h/w)),w/h,.04,185);
  camera.position.set(.47,1.72,7.2);
  camera.lookAt(.03,1.25,-3.68);
  camera.updateMatrixWorld();
  const base=Math.min(144,Math.max(76,Math.min(w,h)*.119));
  let angleChange=0,terrainChange=0,previous;
  for(let i=0;i<=320;i++){
    const x=w*i/320;
    const {y,roll,size,haze}=ridgePose(x,w,h,camera,base);
    const ground=ridgeFootY(x,w,h,camera);
    const raw=-Math.atan(ridgeAt(x,w,h,camera).slope);
    assert(size>0 && size<base && Math.abs(roll)<.51);
    assert((ground-y)>.22*size && (ground-y)<.36*size);
    if(previous){
      angleChange+=(previous.roll-roll)**2;
      terrainChange+=(previous.raw-raw)**2;
    }
    previous={raw,roll};

    // Place a synthetic rig at the prescribed screen position. Project the
    // local crest back through the uniform used by the skinned mesh shader.
    const range=2.2+haze*75;
    const unit=2*range*Math.tan(camera.fov*Math.PI/360)/h;
    body.position.set((x-w/2)*unit,(h/2-y)*unit,-range).applyMatrix4(camera.matrixWorld);
    body.scale.setScalar(unit*size);
    mask.update({x,y,size,ridge:1},camera,w,h,body);
    assert.equal(depth.value.x,1);
    assert(Math.abs(depth.value.y-range)<1e-6);
    assert(Math.abs(depth.value.z*body.scale.x-1)<1e-6);
    assert(lip.value[8]>.10,'The center of the chassis stays above the lip');
    for(const dx of [-.5,0,.5]){
      const u=x+dx*size, v=ridgeAt(u,w,h,camera).y;
      const hit=new Vector4((u-w/2)*unit,(h/2-v)*unit,-range,1)
        .applyMatrix4(camera.matrixWorld).applyMatrix4(clip.value);
      assert(Math.abs(hit.x/hit.w-dx)<1e-6);
      assert(Math.abs(hit.y/hit.w-lip.value[8+dx*10])<1e-6);
    }
  }
  assert(angleChange<terrainChange*.8,'Body pitch must be smoother than individual footholds');
  mask.update({ridge:.88,x:w/2,y:h/3,size:base},camera,w,h,body);
  assert(Math.abs(depth.value.x-.5)<1e-6);
  mask.update(null,camera,w,h,body);
  assert.equal(depth.value.x,0,'Leaving the ridge must disable clipping');
}
console.log('Ridge body suspension, distant haze, foot contact and depth mask projection passed');
