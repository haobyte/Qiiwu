import * as THREE from 'three';
import {smooth} from './attack-timeline.mjs';
import {atlasPlugin,monitorAtlas} from './atlas.js';
import {modelLoader} from './pack-model.js';
import {ridgeMask} from './ridge-path.mjs';

// Six articulated legs in Blender Z-up coordinates. Preserve the original shader,
// joint rest vectors and timing offsets, with no model or rig in the engine.
export async function sixLeg(renderer,bytes,rig){
 const legs=[];let head,eyeAnchor,meshCount=0,boneCount=0,atlas;
 const gltf=await modelLoader(bytes).register(atlasPlugin).parseAsync(bytes.buffer,'');
 const root=gltf.scene;
 root.updateMatrixWorld(true);
const overload={value:0},haze={value:0};
const ridge=ridgeMask();
const maliceUniform={value:0},circuitUniform={value:0};
const clawCurl={value:new Float32Array(6)};
const clawCenters={value:rig.legs.map(d=>new THREE.Vector3(d.foot[0],-.249,-d.foot[1]))};
function prepareClaws(mesh){
 const pos=mesh.geometry.attributes.position,indices=new Uint8Array(pos.count),weights=new Float32Array(pos.count);
 for(let v=0;v<pos.count;v++){
  const y=pos.getY(v);
  if(y>=-.240)continue;
  let best=Infinity,owner=0;const x=pos.getX(v),z=pos.getZ(v);
  for(let i=0;i<clawCenters.value.length;i++){
   const c=clawCenters.value[i],d=(x-c.x)**2+(z-c.z)**2;
   if(d<best){best=d;owner=i;}
  }
  indices[v]=owner;weights[v]=smooth((-.240-y)/.025)*(1-smooth((Math.sqrt(best)-.055)/.025));
 }
 mesh.geometry.setAttribute('clawIndex',new THREE.BufferAttribute(indices,1));mesh.geometry.setAttribute('clawWeight',new THREE.BufferAttribute(weights,1));
}
function energizeMaterial(material){
 material.onBeforeCompile=shader=>{
  shader.uniforms.uOverload=overload;
  shader.uniforms.uHaze=haze;
  Object.assign(shader.uniforms,ridge.uniforms);
  shader.uniforms.uMalice=maliceUniform;shader.uniforms.uCircuit=circuitUniform;
  shader.uniforms.uClawCurl=clawCurl;shader.uniforms.uClawCenter=clawCenters;
  shader.vertexShader=`uniform mat4 uRidgeClip;uniform vec3 uRidgeDepth;varying vec3 vRidge;
    attribute float clawIndex;attribute float clawWeight;
    uniform float uClawCurl[6];uniform vec3 uClawCenter[6];
    void flexClaw(inout vec3 point,inout vec3 direction){
      if(clawWeight<0.0001)return;
      int i=int(clawIndex);vec3 pivot=uClawCenter[i];vec2 delta=position.xz-pivot.xz;
      float r=length(delta);if(r<0.0001)return;
      vec2 dir=delta/r;float a=uClawCurl[i]*clawWeight,c=cos(a),s=sin(a);
      vec3 offset=point-pivot;
      float radial=dot(offset.xz,dir);
      point.xz+=dir*(radial*(c-1.0)-offset.y*s);
      point.y=pivot.y+offset.y*c+radial*s;
      radial=dot(direction.xz,dir);
      direction.xz+=dir*(radial*(c-1.0)-direction.y*s);
      direction.y=direction.y*c+radial*s;
    }\n`+shader.vertexShader;
  // Reuse a single bend for position and normal, before skinning each one.
  shader.vertexShader=shader.vertexShader.replace('#include <beginnormal_vertex>','#include <beginnormal_vertex>\nvec3 clawPosition=position;flexClaw(clawPosition,objectNormal);');
  shader.vertexShader=shader.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\ntransformed=clawPosition;');
  shader.vertexShader=shader.vertexShader.replace('#include <project_vertex>',`#include <project_vertex>
    vRidge=vec3(0.);
    if(uRidgeDepth.x>0.)vRidge=(uRidgeClip*(modelMatrix*vec4(transformed,1.))).xyw;`);
  shader.fragmentShader=`uniform float uHaze;uniform float uOverload;uniform float uMalice;uniform float uCircuit;
    uniform vec3 uRidgeDepth;uniform float uRidgeLip[17];varying vec3 vRidge;
  `+shader.fragmentShader;
  shader.fragmentShader=shader.fragmentShader.replace('#include <emissivemap_fragment>',`#include <emissivemap_fragment>
    float redMark=smoothstep(0.12,0.24,(diffuseColor.r-max(diffuseColor.g,diffuseColor.b))/(dot(diffuseColor.rgb,vec3(1.0))+0.01))*smoothstep(0.04,0.22,diffuseColor.r);
    diffuseColor.rgb*=mix(1.0,0.48+0.52*uCircuit,redMark);
    totalEmissiveRadiance+=vec3(2.6,0.008,0.19)*redMark*(uMalice*.68+uCircuit*.65);
    totalEmissiveRadiance+=vec3(0.09,0.001,0.008)*uMalice;
    diffuseColor.rgb=mix(diffuseColor.rgb,diffuseColor.rgb*vec3(1.22,0.58,0.62),uMalice*0.32);`);
  // Suppress even the lake environment reflections on the dying armour.
  shader.fragmentShader=shader.fragmentShader.replace('#include <opaque_fragment>',`
    float seam=smoothstep(.46,.92,redMark);
    vec3 vent=vec3(.09,.75,1.85)*seam*pow(uOverload,4.)*.24;
    outgoingLight=mix(outgoingLight,outgoingLight*.025+vec3(.004,.011,.027),uOverload)+vent;
    float ridgeLight=1.;
    if(uRidgeDepth.x>0. && vRidge.z>0.){
      vec2 localScreen=vRidge.xy/vRidge.z;
      float column=clamp(8.+localScreen.x*10.,0.,15.9999);
      int i=int(column);
      float lip=mix(uRidgeLip[i],uRidgeLip[i+1],fract(column));
      // Rear claws disappear first. Lower the lip gradually during the
      // turn onto the side wall so it cannot slice across the chassis.
      float rear=smoothstep(-.28,.28,(vRidge.z-uRidgeDepth.y)*uRidgeDepth.z);
      float clearance=lip-localScreen.y-.056*rear+.65*(1.-uRidgeDepth.x);
      if(clearance<0.)discard;
      ridgeLight=1.-.32*uRidgeDepth.x*(1.-smoothstep(0.,.067,clearance));
    }
    #include <opaque_fragment>`);
  // The sky plate is already exposed. Blend in its blue distance colour
  // after the armour's tone mapping, before the output colour conversion.
  shader.fragmentShader=shader.fragmentShader.replace('#include <tonemapping_fragment>',`#include <tonemapping_fragment>
    gl_FragColor.rgb=mix(gl_FragColor.rgb*ridgeLight,vec3(.157,.292,.512),uHaze);`);
 };material.customProgramCacheKey=()=> 'circuit-v14';material.needsUpdate=true;
}
const vec=(a)=>new THREE.Vector3(a[0],a[2],-a[1]);
  const nodes=new Map();gltf.scene.traverse(o=>{nodes.set(o.name,o);if(o.isMesh){meshCount++;o.castShadow=o.receiveShadow=true;o.frustumCulled=false;prepareClaws(o);for(const m of (Array.isArray(o.material)?o.material:[o.material]))energizeMaterial(m);}if(o.isBone)boneCount++;});
  if(meshCount!==1||boneCount!==14)throw new Error('Expected a textured mesh and 14 rig joints');
  const map=gltf.scene.getObjectByProperty('isSkinnedMesh',true)?.material.map;
  if(!map?.isDataTexture)throw new Error('Missing colour atlas');
  atlas=monitorAtlas(renderer,map);
  for(const [legIndex,d] of rig.legs.entries()){
    const hip=vec(d.hip),knee=vec(d.knee),foot=vec(d.foot);
    const upperRest=knee.clone().sub(hip),lowerRest=foot.clone().sub(knee);
    const kneeBias=knee.clone().sub(hip.clone().add(foot).multiplyScalar(.5));
    const target=foot.clone();target.y=rig.ground;
    const a=nodes.get(d.hipBone),b=nodes.get(d.kneeBone);
    if(!a?.isBone||!b?.isBone)throw new Error('Missing leg joints: '+d.name);
    legs.push({...d,phase:d.phase+[0,0,.045,.045,.02,.02][legIndex],index:legIndex,hip,knee,foot,target,upperRest,lowerRest,kneeBias,l1:upperRest.length(),l2:lowerRest.length(),a,b});
  }
  head=nodes.get('head-turn');
  eyeAnchor=new THREE.Object3D();eyeAnchor.position.copy(vec(rig.eye).sub(vec(rig.headPivot)));head.add(eyeAnchor);

 return {root,head,anchor:eyeAnchor,paws:legs,ground:rig.ground,
   setRidge(path,camera,w,h){ridge.update(path,camera,w,h,root.parent);},
   curl(i,x){clawCurl.value[i]=x;},
   update(time,glow,pulse,energy=0,distanceHaze=0){haze.value=distanceHaze;overload.value=energy;maliceUniform.value=glow;circuitUniform.value=pulse;atlas.check(performance.now());},
   wake:atlas.invalidate,dispose:atlas.dispose};
}
