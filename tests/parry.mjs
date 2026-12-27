import assert from 'node:assert/strict';
import {SHOW,cinematicFrame} from './reference/cinematic-timeline.mjs';
import {parryFrame,RETURN,CONTACT,HIT,EXTRA,BREAK,BIRTH,FADE,CLEAR,waveDepth,blastFrame} from './reference/palm-parry.mjs';
import {makeReactor} from './reference/reactor.js';
import {partition,salvage} from './reference/salvage.mjs';
import {BufferGeometry,Float32BufferAttribute,Group} from 'three';

const point={x:.3,y:.5}, show={palmID:1,hand:point};
function frame(t,state=show) {
  const c=cinematicFrame(t,state.blocked?EXTRA:0);
  return {c, p:parryFrame(state,c)};
}
assert.equal(frame(6).p,null);
assert.equal(frame(8, {hand:point}).p,null);
frame(8);
assert.equal(frame(8.3).p.shield,1);
assert.equal(frame(SHOW.fireAt).p.age,0);
show.hand=null;
for(let t=SHOW.fireAt; t<SHOW.end+EXTRA; t+=1/60){
  const {p,c}=frame(t);
  assert.equal(p.hand,point);
  assert(!c.restore && !c.viewerShot && c.white===0);
  assert.equal(c.bodyVisible,p.hit<BREAK || p.hit>=BIRTH);
  assert.equal(p.broken,p.hit>=BREAK);
  assert(Number.isFinite(p.wave+p.power+p.shield+p.fade));
}
const phase=t=>frame(SHOW.fireAt+HIT+t).p;
assert.equal(BIRTH-CLEAR,2.5);
assert(phase(BIRTH+.2).born && phase(BIRTH+.2).fade===0);
for(let t=BREAK+.01;t<BIRTH;t+=1/60)assert(!phase(t).born);
assert(BIRTH+SHOW.fireAt+HIT+5<SHOW.end+EXTRA);
assert(phase(FADE+.32).fade<1 && phase(CLEAR+.1).fade===0);
assert.equal(frame(SHOW.end+EXTRA).p,null);
for(let i=0;i<=100;i++){
  const u=i/100;
  const incoming=waveDepth(CONTACT*u),back=waveDepth(HIT-(HIT-RETURN)*u);
  assert(Math.abs(incoming-back)<1e-6);
  if(i>0)assert(incoming>waveDepth(CONTACT*(u-.01)));
}
assert.equal(waveDepth((CONTACT+RETURN)/2),1);
const miss={palmID:2,hand:point};
frame(9,miss);
miss.hand=null;
assert.equal(frame(10.2,miss).p,null);
frame(SHOW.fireAt,miss);
miss.hand=point;
assert.equal(frame(10.85,miss).p,null);
assert.equal(frame(10.85,miss).c.white,1);
assert(!frame(14,miss).c.active);

const parent={}, head={parent},geometry=new BufferGeometry();
geometry.setAttribute('position',new Float32BufferAttribute([1,0,0,0,0,1,1,1,1,-1,0,0],3));
geometry.setAttribute('skinIndex',new Float32BufferAttribute([0,1,0,0, 1,0,0,0, 0,0,0,0, 0,0,0,0],4));
geometry.setAttribute('skinWeight',new Float32BufferAttribute([0,1,0,0, 1,0,0,0, 1,0,0,0, 1,0,0,0],4));
geometry.setIndex([0,1,2, 2,3,1]);
const batches=partition({geometry,skeleton:{bones:[parent,head]}},head);
assert.deepEqual(batches.get(1),[0,1,2]);
assert.deepEqual([...batches.values()].flat(),[0,1,2,2,3,1]);
console.log('Frontal projection, parry, mesh partition, respawn, fade and miss passed');

// Move a small synthetic mesh through the same flight and release code used
// by the real pack. Protect the original geometry across repeated entrances.
const actor={root:{getObjectByProperty:()=>({geometry,skeleton:{bones:[parent,head]},material:{map:null}})},head};
const creature=new Group(),scene=new Group();
scene.add(creature);
for(const lake of [false,true]){
  const debris=salvage(actor);
  debris.launch(creature,lake,false,()=>-.1,1.6);
  assert.equal(scene.children.length,2);
  const events=[];
  for(const t of [BREAK,BREAK+.3,BREAK+.8,BIRTH,FADE,CLEAR+.1]){
    debris.update({hit:t,fade:t>CLEAR?0:1},lake?{footfall:(...args)=>events.push(args)}:null);
    for(const {piece} of debris.parts)assert(piece.position.toArray().every(Number.isFinite));
  }
  assert(!debris.root.visible);
  assert.equal(events.length,lake?debris.parts.length:0);
  debris.dispose();
  assert.deepEqual(scene.children,[creature]);
  assert.equal(geometry.index.count,6);
}
console.log('Debris motion, landing, cleanup and original mesh retention passed');

assert.equal(phase(.09).blast.first,1);
assert(!phase(BREAK-.02).broken && phase(BREAK-.02).blast.overload>.98);
assert(phase(BREAK+.03).broken && phase(BREAK+.03).blast.flash>.9);
assert(phase(BREAK+.42).blast.flame>.9 && !phase(BREAK+.42).born);
assert(phase(BREAK+1.2).blast.smoke>.98 && phase(BREAK+1.3).blast.flame===0);
assert.equal(phase(BIRTH+.22).blast.smoke,0);
assert.equal(phase(BIRTH).blast.first,0);
for(const edge of [true,false]){
  const fx=makeReactor();
  let maxParticles=0;
  for(let k=-2;k<=840;k++){
    const hit=k/60;
    const blast=blastFrame(Math.max(0,hit));
    for(const name of ['first','overload','flash','flame','smoke'])assert(blast[name]>=0 && blast[name]<=1);
    fx.update({hit,age:HIT+hit,blast},creature,edge,!edge);
    if(!fx.group.visible)continue;
    for(const m of fx.group.children){
      if(!m.visible)continue;
      if(m.isInstancedMesh)maxParticles=Math.max(maxParticles,m.count);
      assert(m.scale.toArray().every(n=>Number.isFinite(n)&&n>0));
      assert(m.position.toArray().every(Number.isFinite));
    }
  }
  assert(maxParticles>100 && !fx.group.visible);
  fx.dispose();
  assert.deepEqual(scene.children,[creature]);
}
console.log('Impact, overload silhouette, blast, embers, smoke and cleanup passed');

// Signed little-endian stereo and late-frame correction in a pack with audio.
const {recordedCues,makeParrySound}=await import('./reference/parry-sound.js');
const pcm=new DataView(Uint8Array.from([0,128,255,127,0,64,0,192]).buffer);
const scheduled=[];
const mock={
  currentTime:2,
  createBuffer(n,size,hz){
    assert.equal(hz,44100);assert.equal(n,2);assert.equal(size,2);
    const channels=[new Float32Array(size),new Float32Array(size)];
    return {channels,duration:size/hz,getChannelData:i=>channels[i]};
  },
  createBufferSource(){return {connect(){},start(when,offset){scheduled.push({when,offset,buffer:this.buffer})}};}
};
const bank=recordedCues(mock,{charge:pcm,parry:pcm,miss:pcm});
bank.charge(null,.11);bank.parry(null,0,1/44100);bank.miss(null);
bank.parry(null,0,.5);
assert.equal(scheduled.length,3);
assert.equal(scheduled[0].when,2.11);
assert.equal(scheduled[1].offset,1/44100);
assert.deepEqual([...scheduled[2].buffer.channels[0]],[-1,.5]);
assert.deepEqual([...scheduled[2].buffer.channels[1]],[32767/32768,-.5]);
console.log('Pack cue stereo decoding, charge, parry, miss and offset passed');

// A pack switch must disconnect active audio and discard the previous bank.
let disconnected=0;
globalThis.window=globalThis;
globalThis.AudioContext=class {
  constructor(){
    Object.assign(this,mock);
    this.state='running';
  }
  async resume(){}
  createGain(){return {connect(){},disconnect(){disconnected++;}};}
};
const player=makeParrySound();
for(const bytes of [pcm,new DataView(new ArrayBuffer(8))]){
  player.setCues({charge:bytes,parry:bytes,miss:bytes});
  player.prepare();
  assert.equal(player.charge(0,0),true);
}
assert.equal(disconnected,1);
assert.equal(scheduled.at(-1).buffer.channels[0][0],0);
player.setCues(null);
assert.equal(disconnected,2);
assert.equal(player.cues,null);
console.log('Pack change disconnects active audio and releases previous samples');

const {shieldLayout}=await import('./reference/palm-parry.mjs');
const {loadShield,createShield}=await import('./reference/shield-model.js');
const {fixture}=await import('./fixtures.mjs');
const {Vector4,Texture,Mesh,MeshStandardMaterial,PlaneGeometry,ShaderLib,ShaderChunk}=await import('three');
const palmSample=(age,x=.73,y=.58)=>({hand:{x,y},age,shield:1});
const pose=(...args)=>shieldLayout(palmSample(...args),1600,900,true);
assert(pose(-1).yaw<-.4 && pose(-1,.2).yaw>.4);
assert(pose(-1).x>800 && pose(-1).y>450);
assert.equal(Math.abs(pose(CONTACT-.02).yaw),0);
assert.equal(pose(CONTACT).pitch,0);
assert.equal(pose(CONTACT).x,800);
assert.equal(pose(CONTACT).y,450);
assert(pose(CONTACT+.05).push>.3 && pose(CONTACT+.15).push<-.1);
assert(Math.abs(pose(CONTACT+.37).push)<.04);
const borrowed=new Texture();
let sharedFreed=false,freed=0,passes=0,clears=0,loadedRoot;
borrowed.addEventListener('dispose',()=>{sharedFreed=true;});
const previous=new Vector4(17,21,500,300),viewport=previous.clone();
const overlay={
  toneMappingExposure:1.6,
  getViewport:v=>v.copy(viewport),
  setViewport:(x,y,w,h)=>x.isVector4?viewport.copy(x):viewport.set(x,y,w,h),
  compile(scene){
    assert.equal(scene.environment,borrowed);
    scene.traverse(o=>{
      if(o.isMesh){
        loadedRoot=o;
        o.geometry.addEventListener('dispose',()=>freed++);
        o.material.addEventListener('dispose',()=>freed++);
      }
    });
  },
  clearDepth(){clears++;},
  render(scene,camera){
    assert.deepEqual(viewport.toArray(),[0,0,1600,900]);
    assert.equal(camera.isPerspectiveCamera,true);
    assert.equal(this.toneMappingExposure,1);
    scene.updateMatrixWorld(true);
    assert(loadedRoot.matrixWorld.elements.every(Number.isFinite));
    passes++;
  }
};
const shieldModel=await loadShield(overlay,fixture(false),borrowed);
assert(shieldModel.triangles>0);
assert.equal(shieldModel.draw(null,1600,900),undefined);
shieldModel.draw({...palmSample(1),shield:0},1600,900);
assert.equal(passes,0);
for(const age of [-1,CONTACT,CONTACT+.05,CONTACT+.15]){
  const pose3D=shieldModel.draw(palmSample(age),1600,900);
  assert.deepEqual(pose3D,pose(age));
  assert(viewport.equals(previous));
  assert.equal(overlay.toneMappingExposure,1.6);
}
assert.equal(passes,4);assert.equal(clears,4);
shieldModel.dispose();
assert.equal(freed,2);
assert.equal(sharedFreed,false);
for(const shared of [true,false]){
  const map=new Texture(),emissiveMap=shared?map:new Texture();
  const mat=new MeshStandardMaterial({map,emissiveMap});
  const model=createShield({compile(){}},new Mesh(new PlaneGeometry(),mat));
  const shader={fragmentShader:ShaderLib.standard.fragmentShader};
  mat.onBeforeCompile(shader);
  assert.equal(shader.fragmentShader.includes('sampledDiffuseColor.rgb'),shared);
  assert.equal(mat.emissiveMap,shared?null:emissiveMap);
  assert.match(ShaderChunk.map_fragment,/vec4 sampledDiffuseColor/);
  model.dispose();
}
console.log('3D shield pose, forward block, recoil, rebound, viewport restoration and disposal passed');
