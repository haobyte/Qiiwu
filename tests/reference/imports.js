import * as T from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {walkSpeed,contactPoints} from './locomotion.js';
export const ground = -.326;

// Support only a self-contained glTF 2 binary. A model may never initiate
// a network request or read a neighbouring file.
export function inspectGLB(bytes) {
  if(bytes.length<28 || bytes.length>30*1024**2)throw Error('FILE_SIZE');
  const v=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
  const u=i=>v.getUint32(i,true);
  if(u(0)!==0x46546c67 || u(4)!==2 || u(8)!==bytes.length || u(16)!==0x4e4f534a || u(12)>bytes.length-28)
    throw Error('GLB_VERSION');
  const doc=JSON.parse(new TextDecoder().decode(bytes.subarray(20,20+u(12))));
  if(doc.asset?.version!=='2.0' || doc.accessors?.some(a=>!Number.isSafeInteger(a.count)||a.count<1)
     || doc.images?.some(i=>!['image/png','image/jpeg','image/webp'].includes(i.mimeType)))
    throw Error('GLB_FORMAT');
  if(doc.buffers?.length!==1 || doc.buffers[0].uri!==undefined || !doc.meshes?.length ||
     doc.images?.some(i=>i.uri!==undefined||i.bufferView===undefined))
    throw Error('EXTERNAL_RESOURCE');
  if(doc.extensionsUsed?.some(x=>/draco|meshopt|basisu|instancing/i.test(x)))
    throw Error('COMPRESSION');
  const total=doc.accessors?.reduce((t,a)=>t+a.count,0);
  const vertices=doc.meshes.flatMap(m=>m.primitives).reduce((n,p)=>n+doc.accessors[p.indices??p.attributes.POSITION].count,0);
  if(!Number.isSafeInteger(total)||total>8000000||vertices>2400000||doc.nodes?.length>2000||
     doc.images?.length>24||doc.meshes.length>512||!vertices)throw Error('GEOMETRY_LIMIT');
  return doc;
}

export function disposeTree(root) {
  const textures=new Set(),materials=new Set(),geometry=new Set();
  root.traverse(o=>{
    if(o.geometry)geometry.add(o.geometry);
    if(o.skeleton)o.skeleton.dispose();
    if(o.material)for(const m of [o.material].flat()){
      materials.add(m);
      for(const value of Object.values(m))if(value?.isTexture)textures.add(value);
    }
  });
  for(const tex of textures){tex.dispose();tex.image?.close?.();}
  for(const item of [...materials,...geometry])item.dispose();
}

export async function readModel(bytes) {
  inspectGLB(bytes);
  const manager=new T.LoadingManager();
  let failed=false;
  manager.setURLModifier(url=>{
    if(!url.startsWith('blob:'))throw Error('EXTERNAL_RESOURCE');
    return url;
  });
  manager.onError=()=>{failed=true;};
  const {scene,animations}=await new GLTFLoader(manager).parseAsync(bytes.buffer,'');
  try {
    if(failed)throw Error('TEXTURE_LOAD');
    let meshes=0,textures=0;
    scene.traverse(o=>{
      if(o.isMesh){if(o.material?.map)textures++;meshes++;o.castShadow=true;o.receiveShadow=true;o.frustumCulled=false;}
      if(o.isLight)o.visible=false;
    });
    scene.updateMatrixWorld(true);
    const bounds=new T.Box3().setFromObject(scene,true);
    const center=bounds.getCenter(new T.Vector3()), size=bounds.getSize(new T.Vector3());
    const longest=Math.max(size.x,size.y,size.z);
    if(!meshes||bounds.isEmpty()||!Number.isFinite(longest)||longest<1e-6)throw Error('EMPTY_MESH');
    const root=new T.Group(), mount=new T.Group(), offset=new T.Group();
    const scale=Math.min(.69/size.y,.99/Math.max(size.x,size.z));
    offset.position.set(-center.x,-bounds.min.y,-center.z);
    mount.scale.setScalar(scale);
    mount.position.y=ground;
    root.add(mount);mount.add(offset);offset.add(scene);
    const clip=animations.find(a=>/walk|run|swim|fly|走|跑/i.test(a.name))??animations[0];
    const mixer=clip?new T.AnimationMixer(scene):null;
    if(clip)mixer.clipAction(clip).play();
    const speed=walkSpeed(scene.userData.qiiwu?.walkCycleDistance,clip?.duration,scale);
    const feet=clip?contactPoints(scene):[];
    let facing=Math.PI/2;
    mount.rotation.order='YXZ';
    return {
      root,animated:!!clip,textures,speed,feet,midY:ground + scale*size.y/2,
      turn(quarter){facing=(quarter+1)*Math.PI/2;mount.rotation.y=facing;},
      pose({dt,bob,tilt,signal,look}){
        mixer?.update(dt);
        mount.rotation.z=tilt*.55;
        mount.rotation.y=facing+.25*look;
        mount.position.y=ground+bob+.018*signal;
      },
      dispose(){mixer?.stopAllAction();mixer?.uncacheRoot(scene);disposeTree(root);}
    };
  }catch(e){disposeTree(scene);throw e;}
}
