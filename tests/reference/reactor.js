import * as T from 'three';
import {smooth} from './attack-timeline.mjs';
import {HIT} from './palm-parry.mjs';

// A repeatable field shared by the two detonations, including mirror passes.
function turbulence(){
  let seed=7919;
  const data=new Uint8Array(32**3);
  for(let i=0;i<data.length;i++){
    seed=(Math.imul(seed,1664525)+1013904223)>>>0;
    data[i]=seed>>>24;
  }
  const map=new T.Data3DTexture(data,32,32,32);
  map.format=T.RedFormat;
  map.wrapS=map.wrapT=map.wrapR=T.RepeatWrapping;
  map.minFilter=map.magFilter=T.LinearFilter;
  map.needsUpdate=true;
  return map;
}

// Each lobe samples a rolling 3D density field along the view chord.
// Hot gas burns through the cooler crust, then turns into drifting soot.
const fieldGLSL=`
 uniform highp sampler3D field;
 uniform float age,seed;
 float cloud(vec3 p){
   p=p*.093+vec3(seed,seed*.73-age*.095,seed*.41);
   float a=texture(field,p).r;
   float b=texture(field,p*2.17+a*.046).r;
   return .55*a+.29*b+.16*texture(field,p*4.57+b*.036).r;
 }
`;
const vertexShader=fieldGLSL+`
 varying vec3 loc,ray;
 void main(){
   loc=position;
   vec4 view=modelViewMatrix*vec4(position,1.);
   vec3 dir=isOrthographic?vec3(0.,0.,-1.):normalize(view.xyz);
   ray=normalize(dir*mat3(modelViewMatrix));
   gl_Position=projectionMatrix*view;
 }`;
const fragmentShader=fieldGLSL+`
 uniform float heat,opacity;
 varying vec3 loc,ray;
 void main(){
   vec3 dir=normalize(ray);
   float chord=max(0.,-2.*dot(loc,dir));
   vec3 accumulated=vec3(0.);
   float alpha=0.;
   for(int i=0;i<7;i++){
     vec3 q=loc+dir*(chord*(float(i)+.45)/7.);
     vec3 v=q+vec3(.15*sin(q.y*5.+age*4.),.16*cos(q.x*4.+seed),0.);
     float n=cloud(v);
     float depth=.81-length(q)+.73*(n-.5);
     float density=smoothstep(-.055,.15,depth)*min(1.,chord*.68);
     float f=heat+.38*depth+.83*(n-.58)-.13*q.y;
     float shade=clamp(.46+.38*q.y-.27*q.x+.9*(n-.5),0.,1.);
     vec3 soot=mix(vec3(.008,.008,.016),vec3(.19,.235,.30),shade*shade);
     vec3 fire=mix(soot,vec3(.34,.025,.004),smoothstep(.27,.52,f));
     fire=mix(fire,vec3(1.,.135,.002),smoothstep(.5,.65,f));
     fire=mix(fire,vec3(1.,.77,.09),smoothstep(.64,.83,f));
     fire=mix(fire,vec3(1.,.994,.91),smoothstep(.83,1.04,f));
     float weight=density*(1.-alpha);
     accumulated+=fire*weight;
     alpha+=weight;
   }
   if(alpha<.008)discard;
   gl_FragColor=vec4(accumulated/alpha,alpha*opacity);
   #include <colorspace_fragment>
 }`;

function shafts(){
  const vertices=[],uv=[];
  for(let i=0;i<25;i++){
    const a=i*2.39996, length=.47+.36*(.5+.5*Math.cos(17*i));
    const width=i%3===0?.014:.05+.086*(.5+.5*Math.sin(11*i));
    for(const [u,v] of [[0,-1],[1,-1],[1,1],[0,-1],[1,1],[0,1]]){
      const r=.035+length*u, side=v*(.004+width*u);
      vertices.push(r*Math.cos(a)-side*Math.sin(a),r*Math.sin(a)+side*Math.cos(a),-.08+u*.18*Math.sin(i*4));
      uv.push(u,v);
    }
  }
  const g=new T.BufferGeometry();
  g.setAttribute('position',new T.Float32BufferAttribute(vertices,3));
  g.setAttribute('uv',new T.Float32BufferAttribute(uv,2));
  const m=new T.ShaderMaterial({transparent:true,depthWrite:false,side:T.DoubleSide,
    uniforms:{energy:{value:0}},
    vertexShader:`varying vec2 v;
      void main(){v=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}`,
    fragmentShader:`varying vec2 v;uniform float energy;
      void main(){
        float core=exp(-8.*v.y*v.y);
        float fog=1.-smoothstep(.0,1.,abs(v.y));
        float taper=1.-smoothstep(.31,1.,v.x);
        gl_FragColor=vec4(mix(vec3(.022,.35,1.),vec3(.89,1.,1.),core*taper),
          energy*min(1.,.8*core+.62*fog)*taper);
        #include <colorspace_fragment>
      }`});
  m.forceSinglePass=true;
  return new T.Mesh(g,m);
}

function embers(){
  const mesh=new T.InstancedMesh(new T.OctahedronGeometry(1),
    new T.MeshBasicMaterial({color:0xffffff,toneMapped:false,transparent:true,depthWrite:false}),170);
  mesh.frustumCulled=false;
  const dummy=new T.Object3D(),up=new T.Vector3(0,1,0),velocity=new T.Vector3();
  const hot=new T.Color(0xff6a16),yellow=new T.Color(0xfff6b6),color=new T.Color();
  function scatter(t){
    let count=0;
    for(let i=0;i<170;i++){
      const a=i*2.39996, age=t-(i%13)*.035, life=.89+.088*(i%12);
      if(age<0 || age>=life)continue;
      const speed=.35+.042*(i%17), vy=.39+.103*(i%11), k=1-Math.exp(-age*2.1);
      const x=Math.cos(a)*speed, z=.46*Math.sin(a)*speed;
      dummy.position.set(x*k,vy*age-.89*age*age-.055,z*k);
      if(dummy.position.y<-.23)continue;
      velocity.set(2.1*x*(1-k),vy-1.78*age,2.1*z*(1-k));
      dummy.quaternion.setFromUnitVectors(up,velocity.normalize());
      const size=(.0027+.0012*(i%4))*(1-smooth((age/life-.33)/.67));
      dummy.scale.set(size,size+size*velocity.length()*2.55,size);
      dummy.updateMatrix();mesh.setMatrixAt(count,dummy.matrix);
      mesh.setColorAt(count,color.copy(hot).lerp(yellow,.56+.4*Math.sin(age*32+i)));
      count++;
    }
    mesh.count=count;mesh.instanceMatrix.needsUpdate=true;
    if(mesh.instanceColor)mesh.instanceColor.needsUpdate=true;
  }
  return {mesh,scatter};
}

export function makeReactor(){
  const group=new T.Group(),field=turbulence(),sphere=new T.SphereGeometry(1,24,16);
  const rays=shafts(),sparks=embers();
  group.add(rays,sparks.mesh);
  const clouds=Array.from({length:13},(_,i)=>{
    const uniforms={field:{value:field},age:{value:0},seed:{value:.317*i},
      heat:{value:0},opacity:{value:0}};
    const material=new T.ShaderMaterial({uniforms,vertexShader,fragmentShader,transparent:true,depthWrite:false});
    const mesh=new T.Mesh(sphere,material);
    mesh.renderOrder=1;
    group.add(mesh);
    return mesh;
  });
  sparks.mesh.renderOrder=2;
  function update(p,creature,edge,lake){
    const b=p.blast;
    group.visible=p.age>=HIT && b.burst<2.28;
    if(!group.visible)return;
    if(!group.parent){
      creature.parent.add(group);
      group.position.copy(creature.position);
      group.rotation.y=edge?Math.PI/2:0;
      group.scale.setScalar(creature.scale.x*(lake?1:.91));
    }
    rays.visible=b.overload>.005;
    rays.material.uniforms.energy.value=b.overload;
    rays.scale.setScalar((.44+.69*b.overload)*(1+.026*Math.sin(p.hit*48)));
    rays.rotation.z=.16*p.hit+.022*Math.sin(p.hit*11);
    sparks.mesh.visible=b.burst>0 && b.burst<1.92;
    if(sparks.mesh.visible)sparks.scatter(b.burst);
    for(let i=0;i<clouds.length;i++){
      const mesh=clouds[i], first=i<3;
      const j=first?i:i-3, a=j*2.4;
      const t=(first?p.hit:b.burst)-.035*(j%5);
      const life=first?.78:1.71+.1*(j%5);
      mesh.visible=t>=0 && t<life;
      if(!mesh.visible)continue;
      const age=t/life, grow=1-Math.exp(-t*(first?14:8)), rise=t*(first?.28:.22);
      const cooling=smooth((age-.32)/.44);
      const ring=j===0?0:(.24+.055*(j%4))*grow*(1+.28*cooling);
      const r=(first?.187:j===0?.396:.208+.05*(j%3))*(.18+.82*grow)*(1+.1*age-.24*cooling);
      mesh.position.set(Math.cos(a)*ring*(first?.44:1)+.08*t*t,
        (first?.12:-.12)+rise+ring*Math.sin(a)*.46+.064*cooling,
        (first?.16:0)+ring*Math.cos(a*3)*.54);
      mesh.rotation.set(.41*t,a+.64*t,.39*Math.sin(a+t*2));
      mesh.scale.set(r,r*(.84+.21*grow),r);
      const u=mesh.material.uniforms;
      u.age.value=t;u.opacity.value=1-smooth((age-.44)/.56);
      u.heat.value=(j===0?1.26:.86+.17*Math.sin(a))*(1-smooth((age-.11)/.49));
    }
  }
  return {group,update,dispose(){
    group.removeFromParent();sphere.dispose();field.dispose();
    for(const cloud of clouds)cloud.material.dispose();
    for(const mesh of [rays,sparks.mesh]){mesh.geometry.dispose();mesh.material.dispose();}
    sparks.mesh.dispose();
  }};
}
