import assert from 'node:assert/strict';
import * as T from 'three';
import {createWaterField} from './reference/lake-water.js';
import {makeSurface} from './reference/lake-optics.js';
import {lakePasses} from './reference/lake-passes.js';
import {createSplashes} from './reference/lake-splash.js';
import {clawImpact} from './reference/lake-impact.mjs';

// Trace Three.js render passes without a graphics device. Render targets,
// the mirror camera and splash instance buffers are the production objects.
const main=new T.Scene(), eye=new T.PerspectiveCamera(44,1.6,.04,185);
eye.position.set(0,1.72,6.68);eye.lookAt(0,1.25,-3.68);eye.updateMatrixWorld();
const bed=new T.Group(), sky=new T.Group(), pet=new T.Mesh();
bed.visible=false;
pet.castShadow=true;
main.add(bed,sky);
let samples=0;
const terrain=x=>{samples++;return x<0?-.15:.2;};
const field=createWaterField(terrain);
const surface=makeSurface(main,bed,field,new T.Texture(),sky);
const mirror=main.children.find(o=>o.isReflector);
const shadow=new T.DirectionalLight().shadow;
const passes=lakePasses(main,eye,shadow,field,surface);
main.add(pet);main.updateMatrixWorld();
const restored={},sim=[],captures=[];
let target=restored,scissor=true,shadows=0,fail='';
const renderer={
  domElement:new EventTarget(),shadowMap:{autoUpdate:true},xr:{enabled:false},
  autoClear:false,state:{buffers:{depth:{setMask(){}}}},extensions:{has:()=>true},
  getRenderTarget:()=>target,setRenderTarget:value=>{target=value;},
  getScissorTest:()=>scissor,setScissorTest:value=>{scissor=value;},
  clear(){},
  render(scene,cam){
    if(scene!==main){
      assert(!scissor);
      const u=scene.children[0].material.uniforms;
      sim.push({count:u.count.value,mask:u.wet.value.image.data});
      return;
    }
    const pass=cam.isOrthographicCamera?'bed':'mirror';
    assert.equal(bed.visible,pass==='bed');
    assert(!sky.visible && !mirror.visible && !this.shadowMap.autoUpdate);
    if(pass===fail)throw Error('capture interrupted');
    captures.push({pass,pet:pet.visible});
    scene.onAfterRender(this,scene,cam);
  }
};
function frame(frameIndex,detached=true){
  const clock=frameIndex/30;
  surface.uniforms.clock.value=clock;
  field.advance(renderer,1/30);
  assert.equal(target,restored);assert(scissor);
  passes.prepare(renderer,detached?pet:null,!field.active);
  if(shadow.autoUpdate || shadow.needsUpdate){
    assert.equal(pet.castShadow,!detached);
    shadows++;shadow.map={};shadow.needsUpdate=false;
  }
  mirror.onBeforeRender(renderer,main,eye);
  main.onAfterRender(renderer,main,eye);
  assert(target===restored && renderer.shadowMap.autoUpdate);
  assert(pet.visible && pet.castShadow && sky.visible && mirror.visible && !bed.visible);
}
for(let i=0;i<120;i++)frame(i);
assert.equal(sim.length,0);
assert.equal(surface.uniforms.wavesActive.value,false);
assert.equal(shadows,1);
assert.equal(captures.filter(c=>c.pass==='bed').length,60);
assert.equal(captures.filter(c=>c.pass==='mirror').length,120);
assert(captures.every(c=>!c.pet));
assert.equal(field.surface.texture.format,T.RGFormat);
assert.equal(surface.uniforms.windMap.value.format,T.RGFormat);
console.log('120 calm frames at 30 fps: 1 shadow, 60 bed, 120 mirror and 0 grid passes');

field.impact(.1,-1);
assert(!field.active);
field.impact(-.1,-1);
assert(field.active);
assert.equal(surface.uniforms.wavesActive.value,true);
captures.length=0;
for(let i=120;i<150;i++)frame(i);
assert.equal(sim.length,40);
assert.equal(sim[0].count,1);
assert(sim.slice(1).every(step=>step.count===0));
const {mask}=sim[0];
assert.deepEqual([mask[0],mask[255],mask[256]],[31,29,0]);
assert.equal(captures.length,60);
for(let i=150;i<165;i++)frame(i,false);
assert.equal(shadows,16);
assert(captures.slice(-30).every(c=>c.pet));
frame(165);frame(166);
assert.equal(shadows,17);
for(let i=0;i<210 && field.active;i++)field.advance(renderer,.1);
assert.equal(surface.uniforms.wavesActive.value,false);
assert.equal(sim.length,800);
field.advance(renderer,.1);
assert.equal(sim.length,800);
field.impact(-1,-1);
field.advance(renderer,.025);
assert.equal(sim.at(-1).count,1);

renderer.domElement.dispatchEvent(new Event('webglcontextrestored'));
frame(167);
assert.equal(shadows,18);
const before=captures.length;
surface.resize(1920,1080);frame(168);
assert.equal(captures.length,before+2);
for(fail of ['bed','mirror']){
  surface.invalidate();
  assert.throws(()=>frame(169),/capture interrupted/);
  assert(target===restored && renderer.shadowMap.autoUpdate);
  assert(pet.visible && sky.visible && mirror.visible && !bed.visible);
}
passes.dispose();surface.dispose();field.dispose();
assert(!main.children.includes(mirror));
const previous=samples, fallback=createWaterField(terrain);
assert.equal(samples,previous);
renderer.extensions.has=()=>false;
fallback.advance(renderer,0);
assert.equal(fallback.surface.texture.format,T.RGBAFormat);
fallback.dispose();
console.log('Wet contacts, camera passes, shadow refresh, failure cleanup and half-float fallback passed');

let splashes=0;
const spray=createSplashes(main,()=>-.02,()=>splashes++);
const {crowns,drops,root}=spray;
const versions=()=>[crowns.instanceMatrix.version,drops.instanceMatrix.version,
  crowns.geometry.attributes.age.version,crowns.geometry.attributes.seed.version];
for(let i=0;i<120;i++)spray.advance(1/30);
assert.deepEqual(versions(),[0,0,0,0]);
assert(!root.visible);
const hit=clawImpact(.75,2.9,1.1,-.1);
spray.emit(-.7,0,hit,0);
spray.advance(.01);
assert(root.visible && crowns.visible && drops.visible);
assert.equal(drops.count,hit.beads);
assert.equal(drops.instanceMatrix.updateRanges[0].count,drops.count*16);
for(let i=0;i<40;i++)spray.advance(1/30);
assert(!root.visible && !crowns.visible && !drops.visible);
assert(splashes>0 && spray.status().landings===hit.beads);
const stopped=versions();
spray.advance(.1);assert.deepEqual(versions(),stopped);
spray.emit(-.4,1,hit,1);spray.advance(.01);
assert(root.visible && drops.count===hit.beads);
console.log('Idle splash uploads, active prefixes, droplet landings and restart passed');
