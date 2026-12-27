import {Camera,DataTexture,ImageLoader,Mesh,PlaneGeometry,Scene,ShaderMaterial,WebGLRenderTarget} from 'three';

// A 4096² atlas already needs 64 MiB for its wake-safe RGBA copy. Keep the
// conversion surface at 4 MiB instead of allocating another full-size canvas.
function readPixels(image,canvas){
  const w=image.naturalWidth,h=image.naturalHeight;
  const rows=Math.min(h,Math.max(1,Math.floor(1024*1024/w)));
  canvas.width=w;canvas.height=rows;
  const ctx=canvas.getContext('2d',{willReadFrequently:true});
  if(rows===h){
    ctx.drawImage(image,0,0);
    const {data}=ctx.getImageData(0,0,w,h);
    return new Uint8Array(data.buffer,data.byteOffset,data.byteLength);
  }
  const pixels=new Uint8Array(w*h*4);
  for(let y=0;y<h;y+=rows){
    const count=Math.min(rows,h-y);
    if(y)ctx.clearRect(0,0,w,count);
    ctx.drawImage(image,0,y,w,count,0,0,w,count);
    pixels.set(ctx.getImageData(0,0,w,count).data,y*w*4);
  }
  return pixels;
}

// Keep the original sRGB texels available even if WebKit discards a graphics
// surface overnight. The glTF parser still applies its UV orientation, sampler
// and colour space. Decoding happens once, at the full resolution of the atlas.
export function atlasPlugin(parser){
  const images=new ImageLoader(parser.options.manager);
  const colorIndices=new Set(parser.json.materials.map(m=>m.pbrMetallicRoughness?.baseColorTexture?.index));
  const pixels={
    load(url,done,_progress,fail){
      images.load(url,image=>{
        const canvas=document.createElement('canvas');
        try{
          const texture=new DataTexture(readPixels(image,canvas),image.naturalWidth,image.naturalHeight);
          texture.needsUpdate=true;
          done(texture);
        }catch(error){fail(error);}
        finally{canvas.width=canvas.height=1;}
      },undefined,fail);
    }
  };
  return {
    name:'ColorAtlas',
    loadTexture(index){
      if(!colorIndices.has(index))return null;
      return parser.loadTextureImage(index,parser.json.textures[index].source,pixels);
    }
  };
}

// A live WebGL context can still have an empty sampler. Check three mip levels
// of the actual GPU atlas on wake and occasionally during a long-running patrol.
export function monitorAtlas(renderer,map){
  const target=new WebGLRenderTarget(1,1,{depthBuffer:false,stencilBuffer:false});
  const scene=new Scene(),camera=new Camera();
  const material=new ShaderMaterial({
    uniforms:{atlas:{value:map}},depthTest:false,depthWrite:false,
    vertexShader:'void main(){gl_Position=vec4(position.xy,0.,1.);}',
    fragmentShader:`uniform sampler2D atlas;
      float lightAt(float level){return dot(textureLod(atlas,vec2(.5),level).rgb,vec3(.3333));}
      void main(){gl_FragColor=vec4(step(vec3(.025),vec3(lightAt(0.),lightAt(4.),lightAt(8.))),1.);}`
  });
  const quad=new Mesh(new PlaneGeometry(2,2),material);quad.frustumCulled=false;scene.add(quad);
  const sample=new Uint8Array(4);
  let nextCheck=0;
  return {
    dispose(){
      target.dispose();quad.geometry.dispose();material.dispose();
      // This monitor belongs to the retiring rig. Shared render lists may
      // still reference the old material until its scene is rendered again.
      if(map.isDataTexture)map.image.data=null;
    },
    invalidate(){nextCheck=0;},
    check(now){
      if(now<nextCheck || renderer.getContext().isContextLost())return;
      nextCheck=now+120000;
      const saved=renderer.getRenderTarget();
      try{
        renderer.setRenderTarget(target);renderer.render(scene,camera);
        renderer.readRenderTargetPixels(target,0,0,1,1,sample);
      }finally{renderer.setRenderTarget(saved);}
      if(sample[3]===255 && (sample[0]===0 || sample[1]===0 || sample[2]===0)){
        map.dispose();map.needsUpdate=true;
        return true;
      }
    }
  };
}
