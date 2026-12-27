import {inspectGLB} from './imports.js';
import * as T from 'three';
import {GLTFLoader} from 'three/examples/jsm/loaders/GLTFLoader.js';

// glTF permits either byte or 16-bit joint indices. Compact only plain,
// non-normalized buffers whose values all fit; leave skin weights untouched.
function compactJoints({scene}){
  scene.traverse(o=>{
    const attr=o.geometry?.attributes.skinIndex;
    if(!o.isSkinnedMesh||!attr?.isBufferAttribute||attr.normalized||!(attr.array instanceof Uint16Array))return;
    for(let i=0;i<attr.array.length;i++)if(attr.array[i]>255)return;
    o.geometry.setAttribute('skinIndex',new T.BufferAttribute(new Uint8Array(attr.array),attr.itemSize));
  });
}

// Import only self-contained glTF 2 binaries. Never resolve adjacent files or URLs.
export function modelLoader(bytes){
  inspectGLB(bytes);
  const manager=new T.LoadingManager();
  manager.setURLModifier(url=>{
    if(!url.startsWith('blob:'))throw Error('External resource');
    return url;
  });
  return new GLTFLoader(manager).register(()=>({name:'CompactJoints',afterRoot:compactJoints}));
}
export async function readModel(bytes,ground,clips={}){
  const {scene,animations}=await modelLoader(bytes).parseAsync(bytes.buffer,'');
  const frame=new T.Group();
  frame.add(scene);
  // glTF forward is +Z, Qiiwu's walking direction is +X.
  frame.rotation.y=Math.PI/2;
  const box=new T.Box3().setFromObject(frame), size=box.getSize(new T.Vector3());
  const scale=Math.min(.84/size.x,.62/size.y,.78/size.z);
  if(!Number.isFinite(scale)||scale<=0)throw Error('Empty scene');
  frame.scale.setScalar(scale);
  frame.position.copy(box.getCenter(new T.Vector3())).multiplyScalar(-scale);
  frame.position.y=ground-box.min.y*scale;
  scene.traverse(o=>{if(o.isMesh)o.castShadow=o.receiveShadow=true;});
  const mixer=new T.AnimationMixer(scene);
  const head=new T.Group(),anchor=new T.Object3D();
  frame.add(head);head.add(anchor);
  head.position.copy(frame.worldToLocal(new T.Vector3(0,ground+size.y*scale*.7,0)));
  let playing;
  function animate(dt,state){
    const clip=animations.find(c=>c.name===clips[state]) ||
      animations.find(c=>c.name.toLowerCase()===state) || animations[0];
    if(!clip)return;
    const action=mixer.clipAction(clip);
    if(action!==playing){
      playing?.fadeOut(.18);
      action.reset().fadeIn(.18).play();playing=action;
    }
    mixer.update(dt);
  }
  return {root:frame,head,anchor,paws:[],animate,ground};
}
