import * as T from 'three';
import {inspectGLB,disposeTree} from './imports.js';
import {modelLoader} from './pack-model.js';
import {shieldLayout} from './palm-parry.mjs';

export function inspectShield(bytes){
  const doc=inspectGLB(bytes);
  const require=ok=>{if(!ok)throw Error('Invalid static shield GLB');};
  const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
  const bin=20+view.getUint32(12,true),length=view.getUint32(bin,true);
  require(bin%4===0&&length%4===0&&bin+8+length===bytes.length&&view.getUint32(bin+4,true)===0x004e4942);
  require(length>=doc.buffers[0].byteLength&&length-doc.buffers[0].byteLength<=3);
  require(!doc.animations?.length&&!doc.skins?.length);
  require(!doc.extensionsRequired?.some(x=>/draco|meshopt|basisu|instancing/i.test(x)));
  for(const v of doc.bufferViews){
    const start=v.byteOffset??0;
    require(v.buffer===0&&Number.isSafeInteger(start)&&start>=0&&Number.isSafeInteger(v.byteLength)&&
      v.byteLength>0&&start+v.byteLength<=doc.buffers[0].byteLength&&!v.extensions?.EXT_meshopt_compression);
  }
  for(const img of doc.images??[])require(doc.bufferViews[img.bufferView]);
  for(const mesh of doc.meshes){
    require(!mesh.weights?.length&&mesh.primitives.length);
    for(const p of mesh.primitives){
      require((p.mode??4)===4&&!p.targets?.length);
      require(!Object.keys(p.attributes).some(k=>/^(JOINTS|WEIGHTS)_/.test(k))&&!p.extensions?.KHR_draco_mesh_compression);
      const pos=doc.accessors[p.attributes.POSITION];
      require(pos?.type==='VEC3');
      const idx=doc.accessors[p.indices];
      if(p.indices!==undefined)require(idx?.type==='SCALAR'&&[5121,5123,5125].includes(idx.componentType));
      require((idx??pos).count%3===0);
    }
  }
  const pending=[...doc.scenes[doc.scene??0].nodes],seen=new Set();
  let hasMesh=false;
  while(pending.length){
    const i=pending.pop(),node=doc.nodes[i];
    require(node&&!seen.has(i)&&node.skin===undefined&&!node.weights?.length&&!node.extensions?.EXT_mesh_gpu_instancing);
    seen.add(i);
    if(node.mesh!==undefined){require(doc.meshes[node.mesh]);hasMesh=true;}
    pending.push(...(node.children??[]));
  }
  require(hasMesh);
}

export async function loadShield(renderer,bytes,environment){
  const loader=modelLoader(bytes);
  let failed=false;
  loader.manager.onError=()=>{failed=true;};
  const data=bytes.byteOffset===0&&bytes.byteLength===bytes.buffer.byteLength?bytes.buffer:
    bytes.buffer.slice(bytes.byteOffset,bytes.byteOffset+bytes.byteLength);
  const {scene:root}=await loader.parseAsync(data,'');
  try {
    if(failed)throw Error('Shield texture unavailable');
    return createShield(renderer,root,environment);
  }catch(error){disposeTree(root);throw error;}
}

// Independent camera and depth, but the same WebGL context as the actor.
// The shifted frustum keeps the face at the palm even away from screen centre.
export function createShield(renderer,root,environment){
  const bounds=new T.Box3().setFromObject(root,true);
  const size=bounds.getSize(new T.Vector3()),span=Math.max(size.x,size.y);
  if(!(span>1e-6&&Number.isFinite(span)&&size.z<=span*2))throw Error('Invalid shield bounds');
  const materials=new Map();
  let triangles=0;
  root.traverse(o=>{
    if(o.isLight)o.visible=false;
    if(!o.isMesh)return;
    triangles+=(o.geometry.index??o.geometry.attributes.position).count/3;
    for(const m of [o.material].flat()){
      if(materials.has(m))continue;
      materials.set(m,m.opacity);
      // Some painted shields use the very same sRGB map and UV transform
      // for albedo and emission. Sample it once, before tint and lighting.
      if(m.isMeshStandardMaterial && m.map && m.map===m.emissiveMap){
        m.emissiveMap=null;
        m.onBeforeCompile=shader=>{
          shader.fragmentShader=shader.fragmentShader.replace('#include <emissivemap_fragment>',
            'totalEmissiveRadiance *= sampledDiffuseColor.rgb;');
        };
        m.customProgramCacheKey=()=> 'shield-shared-colour';
        m.needsUpdate=true;
      }
      m.transparent=true;
      m.depthWrite=true;
    }
  });
  if(!triangles)throw Error('Empty shield mesh');
  const scene=new T.Scene(),pivot=new T.Group(),mount=new T.Group();
  scene.environment=environment??null;
  scene.environmentIntensity=.5;
  mount.add(root);
  mount.position.copy(bounds.getCenter(new T.Vector3())).negate();
  pivot.add(mount);scene.add(pivot);
  const camera=new T.PerspectiveCamera(34,1,.05,20);
  camera.position.z=3;
  const viewHeight=2*camera.position.z*Math.tan(T.MathUtils.degToRad(camera.fov/2));
  scene.add(new T.HemisphereLight(0xf3f7ff,0xa19c95,1.38));
  const key=new T.DirectionalLight(0xfff4e2,1.65);
  key.position.set(-3,4,4);
  const rim=new T.DirectionalLight(0x87e3ff,1.6);
  rim.position.set(2,1,-1);
  const pulse=new T.DirectionalLight(0x65eeff,0);
  pulse.position.set(.4,-.4,1);
  scene.add(key,rim,pulse);
  const viewport=new T.Vector4();
  renderer.compile(scene,camera);
  function draw(p,w,h){
    if(!p||p.shield<=0)return;
    const pose=shieldLayout(p,w,h,true);
    const {x,y,diameter,tilt,yaw,pitch,push,flash}=pose;
    camera.setViewOffset(w,h,w/2-x,h/2-y,w,h);
    pivot.rotation.set(pitch,yaw,-tilt,'YXZ');
    pivot.position.z=-push;
    pivot.scale.setScalar(diameter*viewHeight/(h*span));
    for(const [material,opacity] of materials)material.opacity=opacity*pose.opacity;
    pulse.intensity=flash*2.4;
    renderer.getViewport(viewport);
    const exposure=renderer.toneMappingExposure;
    try{
      renderer.toneMappingExposure=1;
      renderer.setViewport(0,0,w,h);
      renderer.clearDepth();
      renderer.render(scene,camera);
    }finally{
      renderer.setViewport(viewport);
      renderer.toneMappingExposure=exposure;
    }
    return pose;
  }
  function dispose(){
    scene.environment=null;
    materials.clear();
    disposeTree(root);
    root.removeFromParent();
  }
  return {draw,dispose,triangles};
}
