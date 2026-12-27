import * as T from 'three';

const gravity=9.81, slots=24, beadsPerStep=29;
const sun=new T.Vector3(-.60,.77,.35).normalize();
const opticalShader=`
 varying vec3 vWorld,vNormal;
 varying float vRim;
 uniform vec3 lightDir;
 void main(){
   vec3 eye=normalize(cameraPosition-vWorld),n=normalize(vNormal);
   if(!gl_FrontFacing)n=-n;
   float fres=.027+.90*pow(1.-abs(dot(n,eye)),3.);
   vec3 reflected=reflect(-eye,n);
   float glint=pow(max(dot(n,normalize(eye+lightDir)),0.),72.);
   vec3 env=mix(vec3(.035,.15,.15),vec3(.78,.92,1.),smoothstep(-.32,.62,reflected.y));
   vec3 col=env+vec3(1.,.99,.95)*(glint*1.8+vRim*.51);
   float opacity=.025+.42*fres+.47*vRim+glint;
   gl_FragColor=vec4(col,clamp(opacity,0.,.92));
   #include <colorspace_fragment>
 }`;

function makeCurtain(){
 const sectors=80,positions=[],indices=[];
 for(let i=0;i<=sectors;i++)for(let j=0;j<4;j++){
  const a=i/sectors*Math.PI*2;
  positions.push(Math.cos(a),j/3,Math.sin(a));
  const k=i*4+j;
  if(i<sectors && j<3)indices.push(k,k+1,k+4,k+1,k+5,k+4);
 }
 const g=new T.BufferGeometry();
 g.setAttribute('position',new T.Float32BufferAttribute(positions,3));g.setIndex(indices);
 return g;
}

export function createSplashes(scene,supportAt,reentry){
 const root=new T.Group();scene.add(root);
 const curtain=makeCurtain(),phase=new T.InstancedBufferAttribute(new Float32Array(slots),1);
 const seed=new T.InstancedBufferAttribute(new Float32Array(slots),1);
 curtain.setAttribute('age',phase);curtain.setAttribute('seed',seed);
 const sheetMaterial=new T.ShaderMaterial({
  uniforms:{lightDir:{value:sun}},side:T.DoubleSide,transparent:true,depthWrite:false,
  vertexShader:`attribute float age,seed;varying vec3 vWorld,vNormal;varying float vRim;varying vec4 film;
   vec3 sheet(float a,float v){
    vec2 dir=vec2(cos(a),sin(a));
    float teeth=.5+.5*sin(5.*a+seed+.61*sin(3.*a-seed));
    float flare=.68+.32*dir.x;
    float radius=.032+.12*age+v*(.021+.10*sin(age*2.65))*flare;
    float fingers=pow(teeth,5.)*(.78+.22*cos(11.*a-seed));
    float h=v*(.17+.86*fingers)*.101*sin(3.14159*age)*flare;
    return vec3(dir.x*radius+v*v*.05*age,h-.006,dir.y*radius);
   }
   void main(){
    vec2 dir=position.xz;float a=atan(dir.y,dir.x),v=position.y;
    vec4 world=modelMatrix*instanceMatrix*vec4(sheet(a,v),1.);
    mat3 axes=mat3(modelMatrix*instanceMatrix);
    vec3 tangent=axes*(sheet(a+.014,v)-sheet(a-.014,v));
    vec3 rib=axes*(sheet(a,v+.012)-sheet(a,v-.012));
    vWorld=world.xyz;vNormal=normalize(cross(rib,tangent));
    vRim=smoothstep(.91,1.,v)*(.72+.28*sin(5.*a+seed))*(1.-smoothstep(.62,1.,age));
    film=vec4(dir.x,dir.y,v,age);
    gl_Position=projectionMatrix*viewMatrix*world;
   }`,fragmentShader:'varying vec4 film;\n'+opticalShader.replace('float fres=',`
    float a=atan(film.y,film.x),v=film.z,life=film.w;
    float opening=sin(a*3.0+6.*life+.8*sin(5.*a))+sin(8.*a-5.*v+3.*life)*.42;
    if(opening < -.69+.91*life+.13*v || (life>.78 && v<life-.65))discard;
    float holes=sin(12.*a+11.*life+.6*sin(8.*v))+cos(7.*v-5.*life+3.*sin(a*4.));
    if(holes>2.12-.73*life && v>.32 && v<.92)discard;
    if(dot(n,eye)<0.)n=-n;
    float fres=`).replace('gl_FragColor=vec4(col',`
    float thinning=smoothstep(.12,.74,v)*(1.-smoothstep(.88,.99,v));
    opacity*=mix(.87,.28,thinning)*(1.-smoothstep(.71,1.,life));
    gl_FragColor=vec4(col`)
 });
 const crowns=new T.InstancedMesh(curtain,sheetMaterial,slots);
 const dropMaterial=new T.ShaderMaterial({
  uniforms:{lightDir:{value:sun}},transparent:true,depthWrite:false,
  vertexShader:`varying vec3 vWorld,vNormal;varying float vRim;
   void main(){
    vec4 world=modelMatrix*instanceMatrix*vec4(position,1.);
    vWorld=world.xyz;
    mat3 axes=mat3(instanceMatrix);
    vNormal=mat3(modelMatrix)*axes*(normal/vec3(dot(axes[0],axes[0]),dot(axes[1],axes[1]),dot(axes[2],axes[2])));
    vRim=.28+.35*smoothstep(.40,.97,normal.y);
    gl_Position=projectionMatrix*viewMatrix*world;
   }`,fragmentShader:opticalShader
 });
 const drops=new T.InstancedMesh(new T.SphereGeometry(1,7,5),dropMaterial,slots*beadsPerStep);
 for(const mesh of [crowns,drops]){
  mesh.frustumCulled=false;mesh.count=0;mesh.visible=false;
  mesh.instanceMatrix.setUsage(T.DynamicDrawUsage);root.add(mesh);
 }
 phase.setUsage(T.DynamicDrawUsage);seed.setUsage(T.DynamicDrawUsage);
 root.visible=false;
 function upload(attribute,count){
  // The renderer may have skipped a hidden frame. Replace any pending range.
  attribute.clearUpdateRanges();
  attribute.addUpdateRange(0,count*attribute.itemSize);
  attribute.needsUpdate=true;
 }
 const bursts=Array.from({length:slots},()=>({active:false,drops:Array.from({length:beadsPerStep},()=>({}))}));
 const dummy=new T.Object3D(),up=new T.Vector3(0,1,0),velocity=new T.Vector3();
 let serial=0,landings=0,peak=0,last=null;
 function emit(x,z,hit,leg){
  root.visible=true;
  const b=bursts[serial%slots];
  let state=(++serial*2654435761)>>>0;
  const random=()=>{state=(Math.imul(1664525,state)+1013904223)>>>0;return state/4294967296;};
  Object.assign(b,{active:true,x,z,t:0,hit,leg,seed:random()*6.28,id:serial});
  last={x,z,leg,id:serial,...hit};
  const dx=Math.cos(hit.angle),dz=Math.sin(hit.angle);
  const launch=Math.sqrt(2*gravity*hit.height);
  const flightTime=2*launch/gravity;
  for(let i=0;i<hit.beads;i++){
   const a=b.seed+2.39996*i+random()*.48;
   const forward=Math.cos(a)+.60*hit.sweep,side=Math.sin(a)*(.96-.26*hit.sweep);
   const speed=(.54+random()*.88)*hit.spread/flightTime;
   const r=.018+.032*hit.load;
   Object.assign(b.drops[i],{x:x+r*(dx*forward-dz*side),z:z+r*(dz*forward+dx*side),
    vx:(dx*forward-dz*side)*speed,vz:(dz*forward+dx*side)*speed,
    vy:launch*(i===0?1:.39+.60*random()),radius:(.005+.011*random()**1.5)*(.68+.97*hit.load),landed:false});
  }
 }
 function advance(dt){
  if(!root.visible)return;
  let n=0,c=0;
  for(const b of bursts){
   if(!b.active)continue;
   b.t+=dt;const t=b.t,hit=b.hit,age=t/(.15+.16*hit.load);
   b.firstDrop=n;b.crown=-1;
   if(age<1){
    dummy.position.set(b.x,0,b.z);dummy.rotation.set(0,-hit.angle,0);
    dummy.scale.set(hit.spread*4.8,hit.height*4.75,hit.spread*(4.4-1.0*hit.sweep));dummy.updateMatrix();
    b.crown=c;
    crowns.setMatrixAt(c,dummy.matrix);phase.setX(c,age);seed.setX(c,b.seed);c++;
   }
   let flying=false;
   for(let i=0;i<hit.beads;i++){
    const d=b.drops[i];if(d.landed)continue;
    const x=d.x+d.vx*t,z=d.z+d.vz*t,y=.018+d.vy*t-.5*gravity*t*t;
    const floor=supportAt(x,z);
    if(y<=Math.max(0,floor)){
     d.landed=true;
     if(y<=0 && floor<0){
      landings++;
      // Only the larger returning drops transfer a resolvable impulse to the grid.
      if(d.radius>.012)reentry(x,z,.0025+d.radius*.21,.061+d.radius*2.1);
     }
     continue;
    }
    flying=true;peak=Math.max(y,peak);
    dummy.position.set(x,y,z);
    velocity.set(d.vx,d.vy-gravity*t,d.vz);
    dummy.quaternion.setFromUnitVectors(up,velocity.normalize());
    dummy.scale.set(d.radius,d.radius*(1.18+.72*Math.abs(d.vy-gravity*t)),d.radius);
    dummy.updateMatrix();drops.setMatrixAt(n++,dummy.matrix);
   }
   b.endDrop=n;b.active=flying || age<1;
  }
  crowns.count=c;drops.count=n;
  crowns.visible=c>0;drops.visible=n>0;root.visible=c+n>0;
  if(c){upload(crowns.instanceMatrix,c);upload(phase,c);upload(seed,c);}
  if(n)upload(drops.instanceMatrix,n);
 }
 return {emit,advance,root,bursts,crowns,drops,status:()=>({bursts:serial,airborne:drops.count,crowns:crowns.count,landings,maxHeight:peak,last})};
}
