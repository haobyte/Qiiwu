import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {zipSync,strToU8} from 'fflate';
import {flight} from './reference/flight.mjs';
import {unpack,canSummon,petActions,catPack,decode,disposeActor,replaceMusic} from './reference/packs.js';
import {Group,Mesh,MeshStandardMaterial,Texture} from 'three';

const bytes=Uint8Array.from({length:65537},(_,i)=>i%256);
const encoded=Buffer.from(bytes).toString('base64');
assert.deepEqual(decode(encoded),bytes);
const nativeDecoder=Uint8Array.fromBase64;
try{
  Uint8Array.fromBase64=undefined;
  assert.deepEqual(decode(encoded),bytes);
  assert.throws(()=>decode('!'));
}finally{
  if(nativeDecoder)Uint8Array.fromBase64=nativeDecoder;
  else delete Uint8Array.fromBase64;
}

const skin=JSON.parse(readFileSync(new URL('../packs/Kingfisher/manifest.json',import.meta.url)));
const {model,skin:binding,...legacy}=skin;
const bird={...legacy,colors:['#138998','#133451','#ff9139','#ffefd6']};
const archive=(m,files={})=>zipSync({'manifest.json':strToU8(JSON.stringify(m)),...files});
assert.equal(model,'pet.glb');
assert.equal(binding,'qiiwu-v1');
assert.throws(()=>unpack(archive(skin)),/skin/);
assert.deepEqual(unpack(archive(skin,{[model]:new Uint8Array(32)})).m,skin);
assert.deepEqual(unpack(archive(bird)).m,bird);
for(const name of ['../outside.glb','/outside.glb','code.js','folder/file.wav']){
  assert.throws(()=>unpack(archive(bird,{[name]:new Uint8Array(2)})));
}
for(const invalid of [{version:3},{driver:'script'},{music:'missing.wav'},{show:{...bird.show,hits:[0,1,2]}},
  {wallpaper:{...bird.wallpaper,perches:[[.3,.4],[1.2,.8]]}}]){
  assert.throws(()=>unpack(archive({...bird,...invalid})));
}
const start={x:630,y:18,home:495},target={x:24,y:18};
const at=t=>flight(t,bird.show,start,target,1440,900);
for(const hit of bird.show.hits)assert.equal(at(hit).peck,1);
assert.equal(at(0).x,start.x);
assert.equal(at(8).x,start.home);
assert.ok(at(8).finished);
assert.ok(at(1.4).fly>.9);
assert.ok(at(5.4).startle>.8);
console.log('Pack validation, three contacts and flight passed');

assert.equal(unpack(archive({version:1,driver:'cat',name:'Plain'})).m.wallpaper.type,'none');
assert.equal(canSummon({...bird,features:{eyeSummon:true}}),false);
const original={driver:'six-leg',skeleton:{model:'guardian-test'}};
assert.equal(canSummon(original),true);
assert.equal(canSummon({...original,features:{eyeSummon:false}}),false);
assert.equal(canSummon({driver:'six-leg',skeleton:{model:'other'}}),false);
assert.throws(()=>unpack(archive({...bird,skin:'qiiwu-v1'})));
assert.throws(()=>unpack(archive({...bird,model:'pet.glb',skin:'other'},{'pet.glb':new Uint8Array(32)})));

assert.deepEqual(petActions(catPack),[]);
assert.equal(catPack.wallpaper.type,'none');
const oldCat=unpack(archive({...catPack,wallpaper:{type:'lake',name:'Lake'},features:{actions:['flip','aim','hide','pause','entrance']}})).m;
assert.equal(oldCat.wallpaper.type,'none');
assert.deepEqual(petActions(oldCat),[]);
assert.deepEqual(petActions(bird),['peck']);
assert.deepEqual(petActions(original),['pause','hide','flip','aim','entrance']);
assert.deepEqual(petActions({driver:'glb',features:{actions:['pause','aim']}}),['pause']);
assert.deepEqual(petActions({driver:'glb'}),[]);
assert.throws(()=>unpack(archive({...bird,features:{actions:'flip'}})));

// Minimal six-leg manifest with synthetic stereo samples and an odd-sized chunk.
const six={version:1,name:'Test',driver:'six-leg',model:'mesh.glb',rig:'rig.json',wallpaper:{type:'lake',name:'Lake'}};
const v=[0,0,0];
const rig={eye:v,headPivot:v,ground:0,legs:Array(6).fill({hip:v,knee:v,foot:v,phase:0})};
const files={'mesh.glb':new Uint8Array(1),'rig.json':strToU8(JSON.stringify(rig))};
const cues={charge:'charge.wav',parry:'return.wav',miss:'hit.wav'};
function wave(seconds){
  const size=Math.round(44100*seconds)*4;
  const wav=Buffer.alloc(54+size);
  wav.write('RIFF');wav.writeUInt32LE(wav.length-8,4);wav.write('WAVEJUNK',8);
  wav.writeUInt32LE(1,16);wav.write('fmt ',22);wav.writeUInt32LE(16,26);
  wav.writeUInt16LE(1,30);wav.writeUInt16LE(2,32);wav.writeUInt32LE(44100,34);
  wav.writeUInt32LE(176400,38);wav.writeUInt16LE(4,42);wav.writeUInt16LE(16,44);
  wav.write('data',46);wav.writeUInt32LE(size,50);wav.writeInt16LE(-123,54);
  return wav;
}
const samples={...files,[cues.charge]:wave(3.82),[cues.parry]:wave(4.85),[cues.miss]:wave(1.52)};
const withAudio={...six,cues};
assert.equal(unpack(archive(six,samples)).cues,null);
const audio=unpack(archive(withAudio,samples)).cues;
assert.equal(audio.parry.getInt16(0,true),-123);
assert.equal(audio.miss.byteLength,Math.round(44100*1.52)*4);
for(const bad of [null,{},[1,2,3],{...cues,other:'hit.wav'},{...cues,charge:cues.miss},{...cues,miss:'absent.wav'}]){
  assert.throws(()=>unpack(archive({...six,cues:bad},samples)),/cue/);
}
assert.throws(()=>unpack(archive({...withAudio,music:cues.parry},samples)),/cue/);
assert.throws(()=>unpack(archive({...bird,cues},samples)),/cue/);
for(const bad of [wave(3.81),wave(3.82).subarray(0,50),wave(3.82).fill(0,34,38)]){
  assert.throws(()=>unpack(archive(withAudio,{...samples,[cues.charge]:bad})),/cue/);
}
const shieldFiles={...samples,'shield.png':new Uint8Array(4),'shield.webp':new Uint8Array(4)};
assert.equal(unpack(archive({...withAudio,shield:'shield.png'},{...samples,'shield.png':new Uint8Array(4)})).m.shield,'shield.png');
assert.equal(unpack(archive({...six,shield:'shield.webp'},shieldFiles)).m.shield,'shield.webp');
for(const bad of [null,123,'shield.jpg','missing.png','../shield.png']){
  assert.throws(()=>unpack(archive({...six,shield:bad},shieldFiles)),/shield/);
}
assert.throws(()=>unpack(archive({...bird,shield:'shield.png'},{'shield.png':new Uint8Array(4)})),/shield/);
console.log('Pack audio selection, WAV metadata, timing and invalid references passed');

// A static shield is the eighth file in a pack that includes music and cues.
const {fixture}=await import('./fixtures.mjs');
const meshShield={...withAudio,shield:'cover.glb',music:'track.wav'};
const all={...samples,'track.wav':wave(1),'cover.glb':fixture(false,false,true)};
const packed=unpack(archive(meshShield,all));
assert.equal(packed.m.shield,'cover.glb');
assert.equal(Object.keys(packed.entries).length,8);
assert.throws(()=>unpack(archive({...six,shield:six.model},files)),/shield/);
assert.throws(()=>unpack(archive({...six,shield:'cover.glb'},files)),/shield/);
for(const invalid of [fixture(true),fixture(false,true),fixture(false).subarray(0,17)]){
  assert.throws(()=>unpack(archive(meshShield,{...all,'cover.glb':invalid})));
}
console.log('Static GLB shield, legacy image shields and eight-entry packs passed');

let closed=0,freed=0;
const root=new Group(),map=new Texture({close(){closed++;}});
const a=new Mesh(undefined,new MeshStandardMaterial({map,emissiveMap:map}));
root.add(a,a.clone());
for(const obj of [a.geometry,a.material,map])obj.addEventListener('dispose',()=>freed++);
disposeActor({root});
assert.equal(closed,1);
assert.equal(freed,3);

let probe,invalid=false;
globalThis.Audio=class {
  constructor(){probe=this;}
  load(){if(this.src)(invalid?this.onerror:this.onloadedmetadata)();}
  removeAttribute(name){delete this[name];}
};
const player={pause(){},load(){},removeAttribute(name){delete this[name];}};
await replaceMusic(player,new Blob([wave(1)]));
const track=player.src;
assert(track && probe.preload==='metadata' && !probe.src);
invalid=true;
await assert.rejects(replaceMusic(player,new Blob()),/Invalid audio/);
assert(!probe.src && !probe.onloadedmetadata && !probe.onerror);
assert.equal(player.src,track);
await replaceMusic(player,null);
delete globalThis.Audio;
console.log('Pack decoding, shared model disposal and audio probe cleanup passed');
