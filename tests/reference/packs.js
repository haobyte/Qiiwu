import {loadPetSkin} from './pet-skin.js';
import {unzipSync,strFromU8} from 'fflate';
import {makeCat,ground} from './cat.mjs';
import {makeBird} from './bird.js';
import {readModel} from './pack-model.js';
import {disposeTree} from './imports.js';
import {sixLeg} from './six-leg.js';
import {inspectShield,loadShield} from './shield-model.js';

const requireField=(value,key)=>{if(!value)throw Error('Invalid pack: '+key);};
const suffix=name=>name.split('.').pop();
const types={mp3:'audio/mpeg',m4a:'audio/mp4',wav:'audio/wav'};
// The generic typed-array iterator materializes a character list for the
// entire archive. Even on WebKit without fromBase64, only allocate bytes.
export function decode(s){
  if(Uint8Array.fromBase64)return Uint8Array.fromBase64(s);
  const binary=atob(s),bytes=new Uint8Array(binary.length);
  for(let i=0;i<binary.length;i++)bytes[i]=binary.charCodeAt(i);
  return bytes;
}
const noWallpaper={type:'none',name:''};
export const catPack={name:'橘猫',driver:'cat',wallpaper:noWallpaper,version:1};

// One capability list drives both the native controls and the renderer.
// The original six-leg pack predates explicit action declarations.
export function petActions(m){
  if(m.driver==='cat')return [];
  const legacy=m.driver==='six-leg' && /^guardian-/i.test(m.skeleton?.model??'');
  const supported=['pause','hide','flip'];
  if(m.driver==='six-leg')supported.push('aim','entrance');
  const defaults=legacy?supported:[];
  const allowed=supported.filter(id=>(m.features?.actions??defaults).includes(id));
  if(m.driver==='avian'&&m.show?.type==='peck')allowed.push('peck');
  return allowed;
}

// Early six-leg packs predate the capability field. Only the original
// articulated rig family gets the legacy default. Never start a camera here.
export function canSummon(pack){
  const legacy=/^guardian-/i.test(pack.skeleton?.model??'');
  return pack.driver==='six-leg' && (pack.features?.eyeSummon ?? legacy)===true;
}

// Cue lengths follow the six-leg show clock. Read PCM directly so playback
// can start on the impact frame, even when the audio device runs at 48 kHz.
const cueSeconds={charge:3.82,parry:4.85,miss:1.52};
function readCue(bytes,seconds){
  const wav=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
  const tag=offset=>String.fromCharCode(...bytes.subarray(offset,offset+4));
  const u32=offset=>wav.getUint32(offset,true);
  const u16=offset=>wav.getUint16(offset,true);
  requireField(bytes.length>=12&&tag(0)==='RIFF'&&tag(8)==='WAVE'&&u32(4)===bytes.length-8,'cue header');
  let format=false,pcm=null;
  for(let i=12;i<bytes.length;){
    requireField(i+8<=bytes.length,'cue chunk');
    const id=tag(i),size=u32(i+4),start=i+8;
    i=start+size+(size&1);
    requireField(i<=bytes.length,'cue size');
    if(id==='fmt '){
      requireField(!format&&size>=16&&u16(start)===1&&u16(start+2)===2&&u32(start+4)===44100&&
        u32(start+8)===176400&&u16(start+12)===4&&u16(start+14)===16,'cue PCM');
      format=true;
    }else if(id==='data'){
      requireField(format&&!pcm&&size===Math.round(44100*seconds)*4,'cue duration');
      pcm=new DataView(bytes.buffer,bytes.byteOffset+start,size);
    }
  }
  requireField(pcm,'cue data');
  return pcm;
}

function packCues(m,entries){
  if(m.cues===undefined)return null;
  const names=m.cues;
  requireField(m.driver==='six-leg'&&names&&typeof names==='object'&&
    Object.keys(names).length===3&&new Set(Object.values(names)).size===3,'cues');
  const pcm={};
  for(const [key,seconds] of Object.entries(cueSeconds)){
    const file=names[key];
    requireField(typeof file==='string'&&file.endsWith('.wav')&&file!==m.music&&entries[file],'cue file');
    pcm[key]=readCue(entries[file],seconds);
  }
  return pcm;
}

export function unpack(bytes){
  let total=0;
  const names=new Set();
  const entries=unzipSync(bytes,{filter:file=>{
    requireField(/^[a-zA-Z0-9_-]+\.(json|glb|mp3|wav|m4a|png|jpg|webp)$/.test(file.name),'file');
    requireField(!names.has(file.name)&&names.size<8,'entries');
    names.add(file.name);
    total+=file.originalSize;
    requireField(total<=48*1024**2&&(!file.name.endsWith('.json')||file.originalSize<=65536),'size');
    return true;
  }});
  const m=JSON.parse(strFromU8(entries['manifest.json']));
  requireField(m.version===1&&typeof m.name==='string'&&m.name.trim()&&m.name.length<=32,'name/version');
  const actions=m.features?.actions;
  requireField(actions===undefined||Array.isArray(actions)&&actions.every(x=>typeof x==='string'),'actions');
  // v0.6.0 cat packs included a lake by mistake. Keep the skin only.
  if(m.driver==='cat'){m.wallpaper=noWallpaper;delete m.show;delete m.music;}
  const w=m.wallpaper??=noWallpaper;
  requireField(['none','lake','grove','photo'].includes(w.type)&&typeof w.name==='string'&&w.name.length<=24,'wallpaper');
  if(w.type==='photo'||w.type==='grove'){
    requireField(Array.isArray(w.perches)&&w.perches.length>=2&&w.perches.length<=16&&
      w.perches.every(p=>Array.isArray(p)&&p.length===2&&p.every(x=>Number.isFinite(x)&&x>=.05&&x<=.95)),'perches');
    if(w.type==='photo')requireField(/\.(jpg|png|webp)$/.test(w.image)&&entries[w.image],'image');
  }
  if(m.driver==='avian'){
    requireField(w.type!=='lake','avian wallpaper');
    requireField(Array.isArray(m.colors)&&m.colors.length===4&&m.colors.every(c=>/^#[0-9a-f]{6}$/i.test(c)),'colors');
    const hits=m.show?.hits;
    requireField(m.show?.type==='peck'&&Array.isArray(hits)&&hits.length===3&&hits.every((v,i)=>Number.isFinite(v)&&v<12&&v>(i?hits[i-1]+.54:2.7))&&
      Number.isFinite(m.show.reach)&&m.show.reach>.15&&m.show.reach<.8,'show');
  }else if(['glb','six-leg'].includes(m.driver)){
    requireField(m.model.endsWith('.glb')&&entries[m.model],'model');
    if(m.driver==='six-leg'){
      const rig=JSON.parse(strFromU8(entries[m.rig]));
      const vector=a=>Array.isArray(a)&&a.length===3&&a.every(Number.isFinite);
      requireField(Array.isArray(rig.legs)&&rig.legs.length===6&&rig.legs.every(d=>vector(d.hip)&&vector(d.foot)&&vector(d.knee)&&Number.isFinite(d.phase))&&
        vector(rig.eye)&&vector(rig.headPivot)&&Number.isFinite(rig.ground)&&w.type==='lake','rig');
      m.skeleton=rig;
    }
  }else requireField(m.driver==='cat','driver');
  if(m.driver==='cat'||m.driver==='avian'){
    if(m.model||m.skin)requireField(m.skin==='qiiwu-v1'&&m.model?.endsWith('.glb')&&entries[m.model],'skin');
  }
  if(m.music)requireField(entries[m.music]&&types[suffix(m.music)],'music');
  if(m.shield!==undefined){
    requireField(m.driver==='six-leg'&&typeof m.shield==='string'&&/\.(png|webp|glb)$/.test(m.shield)&&
      m.shield!==m.model&&entries[m.shield],'shield');
    if(m.shield.endsWith('.glb'))inspectShield(entries[m.shield]);
  }
  return {m,entries,cues:packCues(m,entries)};
}

export function disposeActor(actor){
  actor.shieldModel?.dispose();
  actor.dispose?.();
  actor.root.removeFromParent();
  disposeTree(actor.root);
}

async function loadImage(bytes){
  const image=new Image(),url=URL.createObjectURL(new Blob([bytes]));
  try{image.src=url;await image.decode();return image;}finally{URL.revokeObjectURL(url);}
}

export async function prepare(renderer,{m,entries={}},environment){
  const w=m.wallpaper;
  const image=w.type==='photo'?await loadImage(entries[w.image]):undefined;
  const modelShield=m.shield?.endsWith('.glb');
  const shield=m.shield&&!modelShield?await loadImage(entries[m.shield]):null;
  const actor=m.skin==='qiiwu-v1'&&['cat','avian'].includes(m.driver)?
    await loadPetSkin(renderer,entries[m.model],m.driver):m.driver==='cat'?makeCat():m.driver==='avian'?makeBird(m.colors):
    m.driver==='six-leg'?await sixLeg(renderer,entries[m.model],m.skeleton):
    await readModel(entries[m.model],ground,m.animations);
  if(modelShield){
    try{actor.shieldModel=await loadShield(renderer,entries[m.shield],environment);}
    catch(error){disposeActor(actor);throw error;}
  }
  return {actor,image,shield,m,track:m.music?new Blob([entries[m.music]],{type:types[suffix(m.music)]}):null};
}

export async function replaceMusic(music,blob){
  const url=blob?URL.createObjectURL(blob):'';
  if(url){
    try{
      const probe=new Audio();
      let timer;
      try{
        await new Promise((resolve,reject)=>{
          timer=setTimeout(()=>reject(Error('Audio timeout')),10000);
          probe.onloadedmetadata=()=>resolve();
          probe.onerror=()=>reject(Error('Invalid audio'));
          probe.preload='metadata';probe.src=url;probe.load();
        });
      }finally{
        clearTimeout(timer);
        probe.onloadedmetadata=probe.onerror=null;
        probe.removeAttribute('src');
        probe.load();
      }
    }catch(error){URL.revokeObjectURL(url);throw error;}
  }
  music.pause();
  if(music.src)URL.revokeObjectURL(music.src);
  if(url)music.src=url;
  else music.removeAttribute('src');
  music.load();
}
