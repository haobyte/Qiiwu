import * as T from 'three';
import {plateShader,plateUniforms} from './lake-projection.js';
import {Reflector} from 'three/addons/objects/Reflector.js';

export const wind=`
 float swell(vec2 p,float t){
   return .011*sin(dot(p,vec2(2.4,1.1))-t*2.1)+.007*sin(dot(p,vec2(-1.7,3.2))-t*1.85)
         +.004*sin(dot(p,vec2(6.5,-3.3))-t*3.7+.8*sin(p.y*1.4+t*.32));
 }`;

// The same centred .02 m differences as sampling swell four times. Resolve
// each travelling wave analytically, including the modulated z phase.
const gradient=`
 vec2 swellSlope(vec2 p,float t){
   vec2 slope=.55*sin(vec2(.048,.022))*cos(dot(p,vec2(2.4,1.1))-t*2.1)
             +.35*sin(vec2(-.034,.064))*cos(dot(p,vec2(-1.7,3.2))-t*1.85);
   float carrier=dot(p,vec2(6.5,-3.3))-t*3.7,phase=p.y*1.4+t*.32;
   float modulation=.8*sin(phase);
   return slope+.2*vec2(sin(.13)*cos(carrier+modulation),
                 sin(-.066+.8*cos(phase)*sin(.028))*cos(carrier+modulation*cos(.028)));
 }`;

// The spectrum is deterministic. Reuse its two CPU channels across visits,
// but release the GPU texture when the lake closes.
const windSize=256;
let windData;
function spectrum(){
 const size=windSize,sx=new Float32Array(size*size),sz=new Float32Array(size*size);
 let seed=3819;
 const random=()=>{seed=(Math.imul(seed,1664525)+1013904223)>>>0;return seed/4294967296;};
 for(let wave=0;wave<44;wave++){
  const length=3+24*random()**1.4,angle=1.03+(random()-.5)*2.1;
  const kx=Math.round(length*Math.cos(angle)),kz=Math.round(length*Math.sin(angle));
  const phase=random()*Math.PI*2,amp=.029*(.65+.70*random())/(1+length*.027);
  const lut=Float32Array.from({length:size},(_,j)=>amp*Math.cos(2*Math.PI*j/size+phase));
  for(let y=0;y<size;y++)for(let x=0;x<size;x++){
   const a=lut[(kx*x+kz*y)&255],i=y*size+x;
   sx[i]+=a*kx/length;sz[i]+=a*kz/length;
  }
 }
 const data=new Uint8Array(size*size*2);
 for(let i=0;i<sx.length;i++){
  data[i*2]=Math.round(255*T.MathUtils.clamp(.5+sx[i],0,1));
  data[i*2+1]=Math.round(255*T.MathUtils.clamp(.5+sz[i],0,1));
 }
 return data;
}
function windSlopes(){
 const map=new T.DataTexture(windData??=spectrum(),windSize,windSize,T.RGFormat);
 map.wrapS=map.wrapT=T.RepeatWrapping;map.generateMipmaps=true;
 map.minFilter=T.LinearMipmapLinearFilter;map.magFilter=T.LinearFilter;map.anisotropy=4;map.needsUpdate=true;
 return map;
}

export function makeSurface(scene,bed,field,plate,distant){
 const geom=new T.PlaneGeometry(54,36,300,230);
 const points=geom.attributes.position;
 for(let i=0;i<points.count;i++){
  const u=points.getX(i)/27,v=points.getY(i);
  points.setXY(i,27*(.29*u+.71*u**3)+Math.sign(u)*95*Math.abs(u)**10,v+94*Math.max(0,(v-7)/11)**2);
 }
 geom.computeBoundingSphere();
 const water=new Reflector(geom,{textureWidth:960,textureHeight:600,multisample:0,clipBias:.001,
  shader:{uniforms:{...plateUniforms(plate),textureMatrix:{value:null},color:{value:null},tDiffuse:{value:null},below:{value:null},
    blast:{value:new T.Vector4()},shock:{value:0},heightMap:{value:null},windMap:{value:null},mapping:{value:field.mapping},clock:{value:0},bottomDepth:{value:null}},
  vertexShader:`uniform mat4 textureMatrix;uniform float clock;uniform sampler2D heightMap;uniform vec4 mapping;uniform bool wavesActive;
   varying vec3 worldP;varying vec4 mirrorUV;${wind}
   void main(){
    mirrorUV=textureMatrix*vec4(position,1.);
    worldP=(modelMatrix*vec4(position,1.)).xyz;
    worldP.y+=swell(worldP.xz,clock);
    if(wavesActive)worldP.y+=texture2D(heightMap,(worldP.xz-mapping.xy)*mapping.z).r;
    gl_Position=projectionMatrix*viewMatrix*vec4(worldP,1.);
   }`,
  fragmentShader:`uniform vec4 blast;uniform float shock;uniform sampler2D bottomDepth;uniform float clock;uniform sampler2D tDiffuse,below,heightMap,windMap;uniform vec4 mapping;uniform bool wavesActive;
   varying vec3 worldP;varying vec4 mirrorUV;
   ${gradient}
   ${plateShader}
   vec2 atlasUV(vec2 p){return (p-vec2(0.,-5.))*vec2(.05,-.05)+.5;}
   float groundY(vec2 p){return .03-8.*texture2D(bottomDepth,atlasUV(p)).r;}
   void main(){
    vec2 p=worldP.xz,uv=(p-mapping.xy)*mapping.z,cell=vec2(mapping.w,0.);
    float t=clock;
    vec2 slope=swellSlope(p,t);
    if(wavesActive)slope+=vec2(texture2D(heightMap,uv+cell).r-texture2D(heightMap,uv-cell).r,
                    texture2D(heightMap,uv+cell.yx).r-texture2D(heightMap,uv-cell.yx).r)*(.5*mapping.z/mapping.w);
    float gust=.72+.23*sin(.83*p.y+.41*p.x-t*.49)+.12*cos(1.44*p.x-.69*p.y+t*.58);
    vec2 drift=vec2(.013*sin(.7*p.y+t*.42),.016*cos(.64*p.x-t*.38));
    vec2 ripples=texture2D(windMap,p*.32+drift-vec2(.023,.044)*t).rg-.5;
    mat2 crosswind=mat2(.82,-.572,.572,.82);
    ripples+=.51*transpose(crosswind)*(texture2D(windMap,crosswind*p*.71+vec2(.037,-.054)*t).rg-.5);
    slope=slope/(1.+.33*length(slope))+(.95*gust)*ripples;
    vec3 n=normalize(vec3(-slope.x,1.,-slope.y)),V=normalize(cameraPosition-worldP);
    vec2 atlas=atlasUV(p);
    float margin=min(min(atlas.x,1.-atlas.x),min(atlas.y,1.-atlas.y));
    float offshore=max(1.-smoothstep(.012,.12,margin),smoothstep(5.,16.,-p.y));
    vec3 through=vec3(0.);
    if(offshore<1.){
     float shelf=smoothstep(1.98,5.2,abs(p.x-.38*sin(p.y*.7)));
     float depth=.143-.027*sin(.82*p.x+.6*p.y)-.014*sin(2.1*p.x-1.2*p.y)+shelf*(.55+.24*cos(p.y*1.4))+5.*smoothstep(8.3,23.,-p.y);
     vec3 ray=refract(-V,n,1./1.333);
     // Find the first submerged surface along the refracted ray. A top-down
     // colour/depth capture includes claws and granite as well as the sand;
     // with a grazing view a screen-space sample can see a different boulder.
     float maxPath=(depth+.16+worldP.y)/max(.25,-ray.y),lo=0.,hi=maxPath;
     for(int i=1;i<=6;i++){
      float walk=maxPath*float(i)/6.;vec3 sampleP=worldP+ray*walk;
      if(sampleP.y<=groundY(sampleP.xz)){hi=walk;break;}
      lo=walk;
     }
     for(int i=0;i<3;i++){
      float mid=(lo+hi)*.5;vec3 sampleP=worldP+ray*mid;
      if(sampleP.y>groundY(sampleP.xz))lo=mid;else hi=mid;
     }
     vec3 hit=worldP+ray*hi;
     vec3 colour=texture2D(below,atlasUV(hit.xz)).rgb;
     float relief=smoothstep(.019,.098,depth+hit.y);
     vec3 tint=exp(-(.05+hi)*vec3(1.28,.57,.37));
     vec3 lighting=textureLod(plateMap,floorUV(hit),1.6).rgb;
     vec3 mineral=colour*vec3(.60,.84,.84)*clamp(.70+dot(lighting,vec3(.34,1.09,.41)),.70,1.22);
     vec3 shallow=mix(colour,mineral,relief)*tint+vec3(.029,.197,.198)*(1.-tint);
     through=mix(shallow,colour,smoothstep(4.,12.,-p.y)*(1.-relief));
    }
    vec2 farUV=plateUV(vec4(p.x,0.,p.y,1.));
    vec2 driftUV=n.xz*vec2(.009,.005)*smoothstep(.0,.07,.55-farUV.y);
    float waveTime=t*.19+1.6*farUV.y;
    vec2 travel=vec2(.0045,.007)*smoothstep(.0,.045,.55-farUV.y);
    vec2 a=farUV+driftUV+(fract(waveTime)-.5)*travel;
    vec2 b=farUV+driftUV+(fract(waveTime+.5)-.5)*travel;
    // Take derivatives before the branch to retain mip selection at the
    // transition. Shallow pixels need none of the five offshore samples.
    vec4 dx=dFdx(vec4(a,b)),dy=dFdy(vec4(a,b));
    if(offshore>0.){
     vec3 calm=textureLod(plateMap,farUV,3.).rgb;
     vec3 fineA=textureGrad(plateMap,a,dx.xy,dy.xy).rgb-textureLod(plateMap,a,3.).rgb;
     vec3 fineB=textureGrad(plateMap,b,dx.zw,dy.zw).rgb-textureLod(plateMap,b,3.).rgb;
     vec3 farWater=calm+mix(fineA,fineB,abs(2.*fract(waveTime)-1.));
     through=mix(through,farWater,offshore);
    }
    // The distant radiance already includes the sky. The live mirror carries
    // the local rocks, six-legged walker and spray into the near water.
    vec3 col=through;
    if(offshore<1.){
     vec2 reflUV=mirrorUV.xy/mirrorUV.w+n.xz*vec2(.025,.036);
     vec4 reflected=textureLod(tDiffuse,clamp(reflUV,.001,.999),0.);
     float fres=.0204+.9796*pow(1.-clamp(dot(V,n),0.,1.),5.);
     float mirrorWeight=min(.63,fres)*(1.-offshore);
     col=through*(1.-reflected.a*mirrorWeight)+reflected.rgb*mirrorWeight;
    }
    vec3 L=normalize(vec3(-.60,.77,.35)),H=normalize(V+L);
    col+=vec3(1.,.94,.81)*pow(max(dot(n,H),0.),152.)*.91;
    // Local irradiance and a broken specular streak on the live water normals.
    if(blast.z+blast.w>0. || shock>0.){
     vec2 off=p-blast.xy;
     float d=length(off);
     vec3 halfLight=normalize(V+normalize(vec3(-off.x,.88,-off.y)));
     float glint=pow(max(0.,dot(n,halfLight)),46.);
     vec3 flux=blast.z*vec3(.08,.55,1.45)+blast.w*vec3(1.7,.43,.044);
     col+=flux*(.41/(1.+d*d*1.55)+glint*3.8/(1.+d*d*.46));
     float front=abs(d-shock+.12*(n.x+n.z));
     col+=vec3(1.,.72,.48)*smoothstep(.01,.45,shock)*(1.-smoothstep(1.1,3.6,shock))
       *(1.-smoothstep(.01,.13,front))*(.12+abs(n.x)*2.);
    }
    gl_FragColor=vec4(max(col,vec3(0.)),1.);
    #include <colorspace_fragment>
   }`}});
 water.material.toneMapped=false;
 water.rotation.x=-Math.PI/2;water.position.z=-6;scene.add(water);
 // The near plane clips away dry geometry. Depth is linear in metres. Colour
 // and depth use the same top-down grid for the entire playable cove.
 const bottom=new T.WebGLRenderTarget(1024,1024,{type:T.HalfFloatType,depthBuffer:true});
 bottom.depthTexture=new T.DepthTexture(1024,1024,T.UnsignedIntType);
 const plan=new T.OrthographicCamera(-10,10,10,-10,.97,8.97);
 plan.position.set(0,1,-5);plan.up.set(0,0,-1);plan.lookAt(0,0,-5);plan.updateMatrixWorld();
 const mirror=water.onBeforeRender,captureCamera=new T.PerspectiveCamera();
 let screenPet=null,quiet=false,lastBed=-Infinity;
 function invalidate(){lastBed=-Infinity;}
 function prepare(detached,still){
  if(!still || still!==quiet || detached!==screenPet)invalidate();
  screenPet=detached;quiet=still;
 }
 water.onBeforeRender=function(renderer,scene,camera){
  const prior=renderer.getRenderTarget(),shadows=renderer.shadowMap.autoUpdate,xr=renderer.xr.enabled;
  const visible=screenPet?.visible;
  if(screenPet)screenPet.visible=false;
  distant.visible=false;
  try{
   const clock=uniforms.clock.value;
   // The orthographic seabed does not move with the viewing camera. In
   // calm water its texture drift is under a quarter pixel per 1/15 s.
   // Keep the live mirror and water normals at full frame rate.
   if(!quiet || Math.abs(clock-lastBed)>=1/15-1e-6){
    water.visible=false;bed.visible=true;
    renderer.shadowMap.autoUpdate=false;renderer.setRenderTarget(bottom);
    renderer.state.buffers.depth.setMask(true);renderer.clear();renderer.render(scene,plan);
    renderer.setRenderTarget(prior);renderer.shadowMap.autoUpdate=shadows;
    bed.visible=false;water.visible=true;
    lastBed=clock;
   }
   captureCamera.copy(camera,false);captureCamera.zoom=camera.zoom*.90;captureCamera.updateProjectionMatrix();
   mirror.call(water,renderer,scene,captureCamera);
  }finally{
   if(renderer.getRenderTarget()!==prior)renderer.setRenderTarget(prior);
   renderer.xr.enabled=xr;renderer.shadowMap.autoUpdate=shadows;
   if(screenPet)screenPet.visible=visible;
   bed.visible=false;water.visible=true;distant.visible=true;
  }
 };
 const uniforms=water.material.uniforms;
 uniforms.wavesActive=field.activity;
 uniforms.plateMap.value=plate;uniforms.windMap.value=windSlopes();
 uniforms.below.value=bottom.texture;uniforms.bottomDepth.value=bottom.depthTexture;
 function resize(w,h){
  invalidate();
  const mirrorWidth=Math.min(1400,Math.ceil(w*.81)),belowWidth=Math.min(2048,Math.max(1200,Math.ceil(w)));
  water.getRenderTarget().setSize(mirrorWidth,Math.max(1,Math.round(mirrorWidth*h/w)));
  bottom.setSize(belowWidth,belowWidth);
 }
 return {uniforms,prepare,invalidate,resize,dispose(){
  screenPet=null;scene.remove(water);water.dispose();geom.dispose();bottom.dispose();uniforms.windMap.value.dispose();
 }};
}
