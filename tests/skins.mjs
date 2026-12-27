// Node verification of the actual skin hierarchy, independent of the GPU.
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import * as T from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {bindSkin} from './reference/pet-skin.js';
import {legStep} from './reference/gait.mjs';
import {makeStage} from './reference/stage.js';
import {flight} from './reference/flight.mjs';

for(const [species,driver,joints] of [['Ginger','cat',23],['Kingfisher','avian',12]]){
  const folder=new URL('../packs/'+species+'/',import.meta.url);
  const manifest=JSON.parse(readFileSync(new URL('manifest.json',folder)));
  assert.equal(manifest.driver,driver);
  assert.equal(manifest.skin,'qiiwu-v1');
  assert.equal(manifest.model,'pet.glb');
  const bytes=readFileSync(new URL(manifest.model,folder));
  const length=bytes.readUInt32LE(12);
  assert.equal(bytes.readUInt32LE(8),bytes.length);
  const data=JSON.parse(bytes.subarray(20,20+length));
  assert.equal(data.skins[0].joints.length,joints);
  assert.ok(data.materials[0].pbrMetallicRoughness.baseColorTexture);
  // Skip only the browser-specific JPEG decode; preserve all binary offsets.
  data.materials=[{}];data.images=[];data.textures=[];
  let json=JSON.stringify(data);
  json=json.padEnd((json.length+3)&~3);
  const bin=bytes.subarray(20+length);
  const glb=Buffer.concat([Buffer.from(new Uint32Array([0x46546c67,2,20+json.length+bin.length,json.length,0x4e4f534a]).buffer),Buffer.from(json),bin]);
  const {scene}=await new GLTFLoader().parseAsync(glb.buffer.slice(glb.byteOffset,glb.byteOffset+glb.byteLength),'');
  const actor=bindSkin(scene,driver,{check(){},dispose(){},invalidate(){}});
  const mesh=scene.getObjectByProperty('isSkinnedMesh',true);
  const {skinIndex:index,skinWeight:weight,position}=mesh.geometry.attributes;
  scene.updateMatrixWorld(true);
  let bindError=0,tip=0;
  for(let i=0;i<position.count;i++){
    const start=new T.Vector3().fromBufferAttribute(position,i);
    const rest=mesh.getVertexPosition(i,new T.Vector3());
    bindError=Math.max(bindError,start.distanceTo(rest));
    if(position.getX(i)>position.getX(tip))tip=i;
    const w=new T.Vector4().fromBufferAttribute(weight,i);
    assert.ok(Math.abs(w.x+w.y+w.z+w.w-1)<1e-5);
    for(let c=0;c<4;c++)assert.ok(index.getComponent(i,c)<joints);
  }
  assert.ok(bindError<1e-5);
  if(driver==='cat'){
    let max=0;
    for(let i=0;i<240;i++){
      const time=i/60;
      actor.update(time);
      actor.turn(i*.05,.03,true);
      for(const leg of actor.paws){
        const step=legStep(time,leg.phase,Math.sign(leg.foot.z));
        leg.paw.rotation.z=step.curl;
        const target=leg.foot.clone().add(new T.Vector3(step.x,step.y,step.side));
        leg.place(target);
        if(step.planted){
          const ankle=leg.paw.getWorldPosition(new T.Vector3());
          max=Math.max(max,Math.hypot(ankle.x-target.x,ankle.z-target.z));
        }
      }
    }
    assert.ok(max<1e-5);
    console.log('Cat',joints,'joints, rest error',bindError,'stance error',max);
  }else{
    globalThis.innerWidth=1440;globalThis.innerHeight=900;
    const creature=new T.Group();creature.add(scene);
    const mock={setViewport(){},setScissorTest(){},render(){},clear(){}};
    const stage=makeStage(mock,new T.Scene(),creature,{clear(){}});
    const target={x:23,y:16};
    for(const hit of manifest.show.hits){
      const p=flight(hit,manifest.show,{x:720,y:18},target,1440,900);
      actor.pose(hit,p);stage.draw(actor,p,false,null,target);
      creature.updateMatrixWorld(true);
      const q=mesh.localToWorld(mesh.getVertexPosition(tip,new T.Vector3()));
      const error=Math.hypot(target.x-q.x,900-q.y-target.y);
      assert.ok(error<.05,'contact error '+error);
      console.log('Bird',joints,'joints, impact',hit,'tip error',error,'px');
    }
  }
}
