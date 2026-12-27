import * as T from 'three';

// Local +X is forward. Each wing folds from a shoulder, with a second
// independently flexing joint for the fan of primary feathers.
export function makeBird(colors){
  const root=new T.Group();
  function joint(parent,x,y,z){
    const pivot=new T.Group();parent.add(pivot);pivot.position.set(x,y,z);return pivot;
  }
  const [blue,night,orange,cream,black,teal,white,bronze]=[...colors,'#100f1a','#56d9d4','#ffffff','#cb5517']
    .map(color=>new T.MeshStandardMaterial({color,roughness:.61}));
  const sphere=new T.SphereGeometry(1,24,18);
  function part(parent,mat,x,y,z,w,h,d,angle=0,geometry=sphere){
    const o=new T.Mesh(geometry,mat);
    o.scale.set(w,h,d);o.position.set(x,y,z);o.rotation.z=angle;
    o.castShadow=o.receiveShadow=true;parent.add(o);return o;
  }
  const body=joint(root,0,-.012,0),head=joint(body,.114,.136,0),tail=joint(body,-.178,-.02,0);
  part(body,blue,-.027,.006,0,.244,.176,.16,.29);
  part(body,orange,.043,-.037,0,.195,.151,.146,.33);
  part(body,cream,.114,.008,0,.139,.114,.147,.27);
  part(head,blue,0,0,0,.185,.162,.188);
  part(head,cream,.069,-.06,0,.129,.091,.163);
  for(let i=-2;i<=2;i++){
    part(tail,i%2?blue:night,-.116,0,i*.025,.148,.026,.032,.14).rotation.y=i*.09;
    part(head,i%2?blue:teal,-.113,.113-Math.abs(i)*.011,i*.033,.121,.031,.028,-.32);
  }
  const eyes=[],wings=[],feet=[];
  for(const side of [-1,1]){
    part(head,night,.012,.008,.165*side,.143,.058,.03,-.09);
    part(head,orange,-.061,-.055,.155*side,.066,.036,.024,.21);
    const eye=joint(head,.077,.014,.168*side);
    eyes.push(eye);
    part(eye,cream,0,0,0,.058,.063,.028);
    part(eye,black,.004,0,.012*side,.05,.056,.031);
    part(eye,white,.018,.023,.04*side,.014,.014,.008);
    part(eye,teal,-.014,-.027,.039*side,.006,.005,.004);
    const wing=joint(body,.033,.066,.122*side),tip=joint(wing,-.168,0,0);
    wings.push({wing,tip,side});
    part(wing,night,-.105,0,0,.146,.055,.106);
    for(let i=0;i<6;i++){
      const f=part(tip,i%2?night:blue,-.113+i*.008,-.004,(i-2.5)*.028,.149-i*.005,.024,.032);
      f.rotation.y=(i-2.5)*.123;
      part(wing,i%2?teal:blue,-.109,.033,(i-2.5)*.029,.088,.021,.024);
    }
    const foot=joint(body,.012,-.14,.075*side);
    feet.push({foot,side});
    part(foot,bronze,0,-.051,0,.017,.075,.015,-.17);
    for(const k of [-1,0,1])part(foot,orange,.022,-.111,k*.012,.055,.014,.012).rotation.y=k*.26;
  }
  const bill=new T.ConeGeometry(1,1,16);
  part(head,night,.242,.001,0,.043,.19,.048,-Math.PI/2,bill);
  part(head,bronze,.235,-.021,0,.025,.173,.039,-Math.PI/2+.085,bill);
  const anchor=joint(head,.337,.001,0);
  function pose(t,{fly=0,stride=0,peck=0,startle=0,look=0}={}){
    const cycle=Math.sin(t*34),step=Math.sin(t*12);
    body.position.y=-.012+.009*Math.sin(t*3)+.024*Math.abs(step)*stride-.021*peck;
    body.rotation.z=-.16*fly+.19*startle+.12*peck;
    head.rotation.set(.16*look,look*.42,.1*Math.sin(t*3)+.22*peck+.14*startle);
    tail.rotation.z=.18*Math.sin(t*5)-.19*fly;
    for(const e of eyes)e.scale.y=(1-.96*Math.max(0,Math.cos(t*1.96+2))**170)*(1+.17*startle);
    for(const {foot,side} of feet)foot.rotation.z=step*.6*side*stride-1.1*fly;
    for(const {wing,tip,side} of wings){
      wing.rotation.order='YXZ';
      wing.rotation.y=side*(.05+1.18*fly);
      wing.rotation.x=side*(1.24*(1-fly)+.06*Math.sin(t*3));
      wing.rotation.z=.35*(1-fly)-fly*(.22+.94*cycle);
      tip.rotation.z=.09-.42*fly*Math.sin(t*34-1.1);
      tip.scale.x=.47+fly*.53;
    }
  }
  return {root,head,anchor,paws:[],ground:-.277,pose};
}
