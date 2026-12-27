import {modelLoader} from './reference/pack-model.js';
import assert from 'node:assert/strict';
import {fixture} from './fixtures.mjs';
import {inspectGLB} from './reference/imports.js';
import {atlasPlugin,monitorAtlas} from './reference/atlas.js';
import {BufferAttribute,ImageLoader,SkinnedMesh} from 'three';
assert.equal(inspectGLB(fixture()).animations[0].name,'Walk');
assert(!inspectGLB(fixture(false)).animations);
assert.throws(()=>inspectGLB(fixture(false,true)),/EXTERNAL_RESOURCE/);
assert.throws(()=>inspectGLB(fixture().subarray(0,120)));
assert.throws(()=>inspectGLB(new Uint8Array(32)));
assert.equal(inspectGLB(fixture(true,false,true)).images[0].mimeType,'image/png');
console.log('GLB validation passed');

assert.doesNotThrow(()=>modelLoader(fixture(true,false,true)));
assert.throws(()=>modelLoader(fixture(false,true)),/EXTERNAL_RESOURCE/);
assert.throws(()=>modelLoader(new Uint8Array(32)),/GLB_VERSION/);
assert.throws(()=>modelLoader(new Uint8Array(30*1024**2+1)),/FILE_SIZE/);
console.log('Pack and standalone GLB validation passed');

const model=new Uint8Array(fixture(false));
for(const last of [255,256]){
  const mesh=new SkinnedMesh(),indices=[0,20,12,last];
  mesh.geometry.setAttribute('skinIndex',new BufferAttribute(new Uint16Array(indices),4));
  await modelLoader(model).register(()=>({name:'SyntheticRig',loadNode:async()=>mesh})).parseAsync(model.buffer,'');
  const packed=mesh.geometry.attributes.skinIndex.array;
  assert.deepEqual([...packed],indices);
  assert.equal(packed.BYTES_PER_ELEMENT,last===255?1:2);
}

// Use an odd final strip and transparent pixels. The small and large paths
// must both pass the full RGBA buffer to the original glTF sampler.
const load=ImageLoader.prototype.load;
try{
  for(const [w,h] of [[2,3],[2048,1031]]){
    const source=new Uint8ClampedArray(w*h*4);
    for(let i=0;i<source.length;i++)source[i]=(i*11+(i>>>13))%256;
    let row=0,clears=0,reads=0;
    const canvas={getContext:()=>({
      clearRect(){clears++;},
      drawImage(_image,_x,y){row=y;},
      getImageData(_x,_y,width,count){
        assert.equal(width,w);
        assert(canvas.width*canvas.height<=1024*1024 && count<=canvas.height);
        reads++;
        return {data:source.slice(row*w*4,(row+count)*w*4)};
      }
    })};
    ImageLoader.prototype.load=(_url,done)=>done({naturalWidth:w,naturalHeight:h});
    globalThis.document={createElement:()=>canvas};
    const plugin=atlasPlugin({
      options:{},json:{materials:[{pbrMetallicRoughness:{baseColorTexture:{index:0}}}],textures:[{source:0}]},
      loadTextureImage:(_i,_src,loader)=>new Promise((ok,fail)=>loader.load('',ok,null,fail))
    });
    const map=await plugin.loadTexture(0);
    assert.deepEqual(map.image.data,new Uint8Array(source.buffer));
    assert.equal(clears,reads-1);
    assert.equal(canvas.width*canvas.height,1);
    const probe=monitorAtlas({getContext:()=>({isContextLost:()=>false}),
      setRenderTarget(){},getRenderTarget(){return null;},render(){},
      readRenderTargetPixels(_t,_x,_y,_w,_h,rgba){rgba.set([0,0,0,255]);}},map);
    assert.equal(probe.check(1),true);
    assert.equal(map.image.data.byteLength,w*h*4,'Re-upload keeps the wake backup');
    probe.dispose();
    assert.equal(map.image.data,null,'Retiring a rig releases its CPU atlas');
  }
}finally{
  ImageLoader.prototype.load=load;
  delete globalThis.document;
}
console.log('Atlas strip continuity, sampler recovery and retired texture release passed');
