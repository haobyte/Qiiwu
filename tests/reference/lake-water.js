import * as T from 'three';

// The two floating-point textures store present and previous surface heights in
// metres. A dry neighbour reflects the wave, while the outer margin absorbs it.
const size = 512, span = 36, minX = -18, minZ = -24;
const spacing = span / size, fixedStep = 1 / 40, waveSpeed = 1.64;
const maxHits = 12;
// 800 damped steps put a freely propagating wave below 0.005% of its
// starting amplitude. Wind is a separate, continuously animated surface.
const tailSteps = 800;
const masks = new WeakMap();

function shoreline(supportAt) {
  const cached = masks.get(supportAt);
  if (cached) return cached;
  const wet = new Uint8Array(size * size);
  for (let j = 0; j < size; j++) for (let i = 0; i < size; i++) {
    const x = minX + (i + .5) * spacing, z = minZ + (j + .5) * spacing;
    wet[j * size + i] = supportAt(x,z) < 0 ? 255 : 0;
  }
  // One nearest-filtered byte gives all four neighbour weights. Replicate
  // edge texels to preserve the original clamp-to-edge boundary condition.
  const flags = new Uint8Array(wet.length);
  for(let i=0;i<wet.length;i++){
    if(!wet[i])continue;
    const x=i%size;
    flags[i]=16 | (wet[x?i-1:i]&1) | (wet[x<size-1?i+1:i]&2)
      | (wet[i>=size?i-size:i]&4) | (wet[i<wet.length-size?i+size:i]&8);
  }
  masks.set(supportAt,flags);
  return flags;
}

export function createWaterField(supportAt) {
  const mask = new T.DataTexture(shoreline(supportAt),size,size,T.RedFormat);
  mask.needsUpdate = true;
  const target = () => new T.WebGLRenderTarget(size,size,{
    type:T.HalfFloatType, minFilter:T.LinearFilter, magFilter:T.LinearFilter,
    depthBuffer:false, stencilBuffer:false
  });
  let current = target(), next = target(), accumulator = 0, initialized = false, pending = 0, tail = 0;
  const activity={get value(){return pending>0 || tail>0;}};
  const impulses = Array.from({length:maxHits}, () => new T.Vector4());
  const uniforms = {
    previous:{value:null}, wet:{value:mask}, texel:{value:1/size},
    coefficient:{value:(waveSpeed*fixedStep/spacing)**2},
    impulses:{value:impulses}, count:{value:0}
  };
  const sim = new T.Scene(), camera = new T.Camera();
  const material = new T.ShaderMaterial({
    uniforms,depthTest:false,depthWrite:false,
    vertexShader:`varying vec2 coord;void main(){coord=uv;gl_Position=vec4(position.xy,0.,1.);}`,
    fragmentShader:`
      uniform sampler2D previous,wet;
      uniform float texel,coefficient;
      uniform int count;
      uniform vec4 impulses[${maxHits}];
      varying vec2 coord;
      float neighbour(vec2 uv,float center,int weight){
        return weight!=0 ? texture2D(previous,uv).r : center;
      }
      void main(){
        int flags=int(texture2D(wet,coord).r*255.+.5);
        if(flags==0){gl_FragColor=vec4(0.);return;}
        vec2 state=texture2D(previous,coord).rg;
        vec2 dx=vec2(texel,0.),dy=dx.yx;
        float lap=neighbour(coord-dx,state.r,flags&1)+neighbour(coord+dx,state.r,flags&2)
                 +neighbour(coord-dy,state.r,flags&4)+neighbour(coord+dy,state.r,flags&8)-4.*state.r;
        vec2 edge=min(coord,1.-coord);
        float damping=mix(.77,.975,smoothstep(.0,.045,min(edge.x,edge.y)));
        float height=state.r+(state.r-state.g)*damping+coefficient*lap;
        for(int i=0;i<${maxHits};i++){
          if(i>=count)break;
          vec4 hit=impulses[i];
          vec2 offset=(coord-hit.xy)*hit.w;
          float r2=dot(offset,offset);
          if(r2<8.)height+=hit.z*(r2-1.)*exp(-r2);
        }
        gl_FragColor=vec4(height,state.r,0.,1.);
      }`
  });
  const quad = new T.Mesh(new T.PlaneGeometry(2,2),material);
  quad.frustumCulled=false;
  sim.add(quad);
  function skipIdleSteps(){
    const whole=Math.floor((accumulator+1e-8)/fixedStep);
    accumulator=Math.max(0,accumulator-whole*fixedStep);
  }
  return {
    dispose(){current.dispose();next.dispose();mask.dispose();material.dispose();quad.geometry.dispose();},
    mapping:new T.Vector4(minX,minZ,1/span,1/size),
    get surface(){return current;},
    activity,
    get active(){return activity.value;},
    invalidate(){initialized=false;tail=0;},
    contains(x,z){return x>=minX && x<minX+span && z>=minZ && z<minZ+span;},
    impact(x,z,strength=.052,radius=.155){
      if(!this.contains(x,z) || supportAt(x,z)>=0)return;
      let slot=pending;
      if(pending===maxHits){
        slot=0;
        for(let i=1;i<pending;i++)if(impulses[i].z<impulses[slot].z)slot=i;
        if(impulses[slot].z>=strength)return;
      }else pending++;
      impulses[slot].set((x-minX)/span,(z-minZ)/span,strength,span/radius);
    },
    advance(renderer,dt){
      accumulator+=Math.min(.10,Math.max(0,dt));
      if(!pending && !tail)skipIdleSteps();
      if(initialized && (accumulator+1e-8<fixedStep || (!pending && !tail)))return;
      const saved=renderer.getRenderTarget(),scissor=renderer.getScissorTest();
      renderer.setScissorTest(false);
      try{
        if(!initialized){
          // Allocate the two stored channels only on renderable RG16F devices.
          current.texture.format=next.texture.format=renderer.extensions?.has('EXT_color_buffer_float')
            ? T.RGFormat : T.RGBAFormat;
          renderer.setRenderTarget(current);renderer.clear();
          initialized=true;
        }
        while((pending || tail) && accumulator+1e-8>=fixedStep){
          accumulator=Math.max(0,accumulator-fixedStep);
          uniforms.previous.value=current.texture;
          uniforms.count.value=pending;
          if(pending)tail=tailSteps;
          // The full-screen quad writes dry texels too, so the next target
          // doesn't need a clear before its first write.
          renderer.setRenderTarget(next);
          renderer.render(sim,camera);
          [current,next]=[next,current];
          pending=0;
          if(--tail===0){renderer.clear();skipIdleSteps();}
        }
      }finally{
        renderer.setRenderTarget(saved);
        renderer.setScissorTest(scissor);
      }
    }
  };
}
