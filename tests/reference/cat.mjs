import * as T from 'three';

export const ground = -.282;
const vec = (x,y,z) => new T.Vector3(x,y,z);
export const legs = [[1,1,0],[1,-1,.5],[-1,1,.5],[-1,-1,0]].map(([end,side,phase])=>({
  hip:vec(.123*end,-.044,.089*side),
  knee:vec(.015*end,-.145,.12*side),
  foot:vec(.15*end,ground,.117*side), phase
}));

// Local +X points forward. Both leg segments rotate in the body frame.
export function makeCat(){
  const root=new T.Group(),head=new T.Group(),tail=new T.Group();
  root.add(head,tail);
  const material=color=>new T.MeshStandardMaterial({color,roughness:.72});
  const ginger=material(0xee792e),amber=material(0xbc4822),cream=material(0xffedc7);
  const pink=material(0xff9e90),ink=material(0x281f29),white=material(0xffffff);
  const ball=new T.SphereGeometry(1,24,16);
  function shape(parent,mat,x,y,z,w,h,d,geometry=ball){
    const mesh=new T.Mesh(geometry,mat);
    mesh.position.set(x,y,z);
    mesh.scale.set(w,h,d);
    mesh.castShadow=mesh.receiveShadow=true;
    parent.add(mesh);
    return mesh;
  }
  shape(root,ginger,-.02,-.012,0,.238,.161,.155);
  shape(root,cream,.06,-.069,0,.163,.113,.133);
  for(const x of [-.14,-.07,0])shape(root,amber,x,.059,0,.022,.08,.14);
  tail.position.set(-.19,0,0);
  const path=new T.CatmullRomCurve3([vec(0,0,0),vec(-.10,.04,0),vec(-.156,.16,0),vec(-.23,.216,0)]);
  shape(tail,ginger,0,0,0,1,1,1,new T.TubeGeometry(path,20,.045,12,false));
  shape(tail,cream,-.23,.216,0,.066,.047,.047).rotation.z=-.50;
  head.position.set(.14,.086,0);
  shape(head,ginger,0,0,0,.173,.168,.206);
  const eyes=[];
  for(const side of [-1,1]){
    for(const [x,y,size,mat] of [[0,.143,.094,ginger],[.036,.15,.054,pink]]){
      const ear=shape(head,mat,x,y,.129*side,size*.77,size*1.14,size,new T.ConeGeometry(1,2,12));
      ear.rotation.x=.30*side;
    }
    shape(head,cream,.121,-.062,.056*side,.065,.069,.094);
    const eye=new T.Group();
    head.add(eye);eyes.push(eye);
    eye.position.set(.155,.017,.084*side);
    shape(eye,ink,0,0,0,.022,.044,.031);
    shape(eye,white,.018,.016,.006,.008,.011,.009);
    shape(head,pink,.133,-.026,.131*side,.012,.012,.028).rotation.y=-side*.72;
  }
  shape(head,ink,.184,-.033,0,.015,.014,.021);
  for(const i of [-1,0,1])shape(head,amber,.096,.116,.044*i,.047,.044,.013).rotation.z=-.84;
  const paws=legs.map(({hip,knee,foot,phase},index)=>{
    const upperRest=knee.clone().sub(hip), lowerRest=foot.clone().sub(knee);
    function joint(start,rest,radius){
      const group=new T.Group();
      root.add(group);group.position.copy(start);
      const link=shape(group,ginger,...rest.clone().multiplyScalar(.5).toArray(),radius,rest.length()/2+.034,radius);
      link.quaternion.setFromUnitVectors(vec(0,1,0),rest.clone().normalize());
      return group;
    }
    const a=joint(hip,upperRest,.066),b=joint(knee,lowerRest,.048);
    const paw=shape(b,cream,lowerRest.x+.008,lowerRest.y+.018,lowerRest.z,.061,.039,.05);
    return {a,b,paw,index,hip,foot,phase,target:foot.clone(),upperRest,lowerRest,
      kneeBias:knee.clone().sub(hip.clone().lerp(foot,.5)),l1:upperRest.length(),l2:lowerRest.length()};
  });
  const anchor=new T.Object3D();
  head.add(anchor);anchor.position.set(.192,-.03,0);
  function update(time,glow){
    tail.rotation.y=.5*Math.sin(time*2.3);
    tail.rotation.z=.1*Math.sin(time*3);
    const blink=Math.pow(Math.max(0,Math.cos(time*1.65+Math.PI)),170);
    for(const eye of eyes)eye.scale.y=1-.93*blink;
    amber.emissive.setHex(0xff7828).multiplyScalar(glow);
  }
  return {root,head,anchor,paws,update};
}
