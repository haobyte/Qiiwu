import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {IcosahedronGeometry} from 'three';
import {strToU8,zipSync} from 'fflate';

// Tiny independent static and animated GLBs, with no import-time tooling.
export function fixture(animated=true,external=false,textured=false){
  const geometry=new IcosahedronGeometry(.6,1);
  const chunks=[geometry.attributes.position.array,geometry.attributes.normal.array];
  const tracks={};
  if(animated){
    chunks.push(new Float32Array([0,.5,1]),new Float32Array([0,0,0,0,.11,0,0,0,0]));
    tracks.animations=[{name:'Walk',samplers:[{input:2,output:3}],channels:[{sampler:0,target:{node:0,path:'translation'}}]}];
  }
  let length=0;
  const bufferViews=chunks.map(c=>{const i=length;length+=c.byteLength;return {buffer:0,byteOffset:i,byteLength:c.byteLength};});
  const json={asset:{version:'2.0'},scene:0,scenes:[{nodes:[0]}],nodes:[{mesh:0,name:"Pivot"}],
    meshes:[{primitives:[{attributes:{POSITION:0,NORMAL:1},material:0}]}],
    materials:[{pbrMetallicRoughness:{baseColorFactor:[.86,.2,.03,1],metallicFactor:.1}}],
    buffers:[{byteLength:length,...external&&{uri:'missing.bin'}}],bufferViews,
    accessors:chunks.map((a,i)=>({bufferView:i,componentType:5126,
      count:a.length/(i===2?1:3),type:i===2?'SCALAR':'VEC3',
      ...(i===0?{min:[-.6,-.6,-.6],max:[.6,.6,.6]}:i===2?{min:[0],max:[1]}:{})})),...tracks};
  if(textured){
    const uv=geometry.attributes.uv.array;
    const image=Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAE0lEQVR4nGN41Zfi73WZAYiBLAAuAgaRhfir7QAAAABJRU5ErkJggg==","base64");
    const padded=new Uint8Array(Math.ceil(image.length/4)*4);padded.set(image);
    const index=bufferViews.length;
    json.meshes[0].primitives[0].attributes.TEXCOORD_0=index;
    json.accessors.push({bufferView:index,componentType:5126,count:uv.length/2,type:'VEC2'});
    bufferViews.push({buffer:0,byteOffset:length,byteLength:uv.byteLength});length+=uv.byteLength;
    bufferViews.push({buffer:0,byteOffset:length,byteLength:image.length});length+=padded.byteLength;
    json.buffers[0].byteLength=length;
    json.images=[{bufferView:index+1,mimeType:"image/png"}];
    json.textures=[{source:0}];
    json.materials[0].pbrMetallicRoughness.baseColorFactor=[1,1,1,1];
    json.materials[0].pbrMetallicRoughness.baseColorTexture={index:0};
    chunks.push(uv,padded);
  }
  let head=JSON.stringify(json);
  while(head.length%4)head+=' ';
  return Buffer.concat([Buffer.from(new Uint32Array([0x46546c67,2,28+head.length+length,head.length,0x4e4f534a]).buffer),
    Buffer.from(head),Buffer.from(new Uint32Array([length,0x004E4942]).buffer),...chunks.map(a=>Buffer.from(a.buffer))]);
}
if(process.argv[2]){
  const dest=process.argv[2];
  const lake={version:1,name:'Lake test',driver:'glb',model:'test.glb',wallpaper:{type:'lake',name:'Lake'}};
  writeFileSync(join(dest,'Lake.zip'),zipSync({
    'manifest.json':strToU8(JSON.stringify(lake)),'test.glb':fixture(false)
  }));
  for(const [name,data] of [['test.glb',fixture(true,false,true)],['static.glb',fixture(false)],['third.glb',fixture(true)],['a-very-long-filename-for-the-fourth-pet.glb',fixture(false,false,true)],['external.glb',fixture(false,true)],['invalid.wav','not audio']]){
    writeFileSync(join(dest,name),data);
  }
}
