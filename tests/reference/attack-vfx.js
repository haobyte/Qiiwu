import {RETURN,HIT,shieldLayout} from './palm-parry.mjs';
import {ATTACK,smooth} from './attack-timeline.mjs';
import {drawShatter,shatterFrame} from './shatter.mjs';
import {drawTimeStop} from './battle-stage.mjs';
import {drawRicochet,REDIRECT_END} from './ricochet.mjs';

const BURST_END=.51;

// Reuse the transparent effect canvas. It follows the display and pixel
// density of the same WebGL view as the pet.
export function createAttackVFX(effects){
 let ctx;
 function glow(x,y,r,color,alpha=1){
   if(r<=0||alpha<=0)return;const g=ctx.createRadialGradient(x,y,0,x,y,r);g.addColorStop(0,`rgba(255,255,255,${alpha})`);g.addColorStop(.12,`rgba(${color},${alpha*.95})`);g.addColorStop(.42,`rgba(${color},${alpha*.25})`);g.addColorStop(1,`rgba(${color},0)`);ctx.fillStyle=g;ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.fill();
 }
 function line(a,b,color,width,alpha=1){ctx.globalAlpha=alpha;ctx.strokeStyle=color;ctx.lineWidth=width;ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.lineTo(b.x,b.y);ctx.stroke();ctx.globalAlpha=1;}
 function ring(x,y,r,color,alpha,width=1.5){ctx.globalAlpha=alpha;ctx.strokeStyle=color;ctx.lineWidth=width;ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.stroke();ctx.globalAlpha=1;}
 // Energy rings are rippled and incomplete, not a HUD reticle.
 function energyRing(x,y,r,angle,flatten,t,alpha,s){
   ctx.save();ctx.translate(x,y);ctx.rotate(angle);ctx.scale(flatten,1);
   ctx.beginPath();for(let i=0;i<=100;i++){
     const q=i/100*Math.PI*2,rr=r*(1+.045*Math.sin(q*13+t*19)+.025*Math.sin(q*23-t*23));
     const px=Math.cos(q)*rr,py=Math.sin(q)*rr;i?ctx.lineTo(px,py):ctx.moveTo(px,py);
   }
   for(const [width,color,a] of [[7,'#168fff',.22],[3.2,'#47daff',.8],[1.1,'#e5ffff',1]]){
     ctx.strokeStyle=color;ctx.lineWidth=width*s;ctx.globalAlpha=alpha*a;ctx.stroke();
   }
   ctx.restore();
 }
 function lance(a,b,r,color,opacity){
   const dx=b.x-a.x,dy=b.y-a.y,length=Math.hypot(dx,dy);if(length<1||opacity<=0)return;
   ctx.save();ctx.translate(a.x,a.y);ctx.rotate(Math.atan2(dy,dx));
   const fill=ctx.createLinearGradient(0,0,length,0);fill.addColorStop(0,color);fill.addColorStop(.8,color);fill.addColorStop(1,'#ffffff');
   ctx.fillStyle=fill;ctx.globalAlpha=opacity;ctx.beginPath();ctx.moveTo(0,-r*.43);
   ctx.bezierCurveTo(length*.2,-r,length*.72,-r*.65,length,0);
   ctx.bezierCurveTo(length*.72,r*.65,length*.2,r,0,r*.43);ctx.closePath();ctx.fill();ctx.restore();
 }
 function shieldPath(k=1){
   ctx.beginPath();
   ctx.moveTo(0,-k);
   ctx.lineTo(.82*k,-.56*k);
   ctx.quadraticCurveTo(.80*k,.14*k,.66*k,.42*k);
   ctx.quadraticCurveTo(.46*k,.76*k,0,k);
   ctx.quadraticCurveTo(-.46*k,.76*k,-.66*k,.42*k);
   ctx.quadraticCurveTo(-.80*k,.14*k,-.82*k,-.56*k);
   ctx.closePath();
 }
 function drawDefaultShield(s,alpha,flash){
   // Original heraldic kite shield in normalized [-1, 1] coordinates.
   ctx.save();
   ctx.globalAlpha=alpha;
   ctx.shadowColor='#2ecbff';ctx.shadowBlur=(12+16*flash)*s;
   shieldPath(1);
   const rim=ctx.createLinearGradient(-.8,-.9,.8,.9);
   rim.addColorStop(0,'#e2e4dc');rim.addColorStop(.45,'#b8bbb3');rim.addColorStop(1,'#6d7177');
   ctx.fillStyle=rim;ctx.fill();
   ctx.shadowBlur=0;
   ctx.lineWidth=.032;ctx.strokeStyle='#44484f';ctx.stroke();

   // Beveled inner frame and royal blue field.
   shieldPath(.89);ctx.fillStyle='#3b4252';ctx.fill();
   shieldPath(.84);
   const face=ctx.createLinearGradient(-.65,-.75,.65,.8);
   face.addColorStop(0,'#394f88');face.addColorStop(.52,'#24335e');face.addColorStop(1,'#151d3a');
   ctx.fillStyle=face;ctx.fill();

   // Original geometric emblem clipped to the shield face.
   ctx.save();shieldPath(.83);ctx.clip();
   // Subtle twin silver chevrons flanking the crest.
   for(const dir of [-1,1]){
     ctx.save();ctx.scale(dir,1);
     ctx.beginPath();
     ctx.moveTo(.24,-.48);ctx.lineTo(.54,-.36);ctx.lineTo(.48,-.17);ctx.lineTo(.28,-.22);
     ctx.lineTo(.34,-.32);ctx.lineTo(.42,-.29);ctx.lineTo(.45,-.36);ctx.lineTo(.22,-.43);
     ctx.closePath();
     ctx.fillStyle='#cfd2ca';ctx.fill();
     ctx.lineWidth=.014;ctx.strokeStyle='#4e5460';ctx.stroke();
     ctx.restore();
   }
   // Faceted golden four-point star crest.
   const star=[[0,-.49,.07,-.33,0,-.29,'#f9dd7a'],[0,-.49,0,-.29,-.07,-.33,'#d7a12c'],
     [.21,-.29,.07,-.33,0,-.29,'#e8b841'],[.21,-.29,0,-.29,.07,-.25,'#a97619'],
     [0,-.09,.07,-.25,0,-.29,'#916314'],[0,-.09,0,-.29,-.07,-.25,'#c89226'],
     [-.21,-.29,-.07,-.33,0,-.29,'#f4cf62'],[-.21,-.29,0,-.29,-.07,-.25,'#b9831e']];
   for(const [x1,y1,x2,y2,x3,y3,col] of star){
     ctx.beginPath();ctx.moveTo(x1,y1);ctx.lineTo(x2,y2);ctx.lineTo(x3,y3);ctx.closePath();
     ctx.fillStyle=col;ctx.fill();
   }
   // Geometric crimson wing bars and central spear motif.
   ctx.fillStyle='#c94423';
   ctx.beginPath();
   ctx.moveTo(0,-.02);ctx.lineTo(.11,.13);ctx.lineTo(.05,.21);ctx.lineTo(.09,.44);
   ctx.lineTo(0,.64);ctx.lineTo(-.09,.44);ctx.lineTo(-.05,.21);ctx.lineTo(-.11,.13);
   ctx.closePath();ctx.fill();
   for(const dir of [-1,1]){
     ctx.save();ctx.scale(dir,1);
     const feathers=[
       [[.12,.14],[.68,-.02],[.58,.11],[.17,.22]],
       [[.16,.24],[.56,.14],[.47,.26],[.18,.32]],
       [[.16,.34],[.42,.29],[.34,.40],[.14,.41]]
     ];
     for(const pts of feathers){
       ctx.beginPath();
       pts.forEach(([px,py],i)=>i?ctx.lineTo(px,py):ctx.moveTo(px,py));
       ctx.closePath();ctx.fill();
     }
     ctx.restore();
   }
   // Diagonal shadow pass for crisp cel-shaded depth.
   ctx.beginPath();ctx.moveTo(.28,-1.1);ctx.lineTo(1.1,-1.1);ctx.lineTo(1.1,1.1);ctx.lineTo(-.22,1.1);ctx.closePath();
   ctx.fillStyle='rgba(10,15,30,.24)';ctx.fill();
   ctx.restore();

   // Reinforced corner brackets and metallic rivets.
   const brackets=[
     [[0,-1],[.22,-.86],[.14,-.64],[-.14,-.64],[-.22,-.86]],
     [[0,1],[.18,.84],[.12,.68],[-.12,.68],[-.18,.84]]
   ];
   for(const pts of brackets){
     ctx.beginPath();pts.forEach(([px,py],i)=>i?ctx.lineTo(px,py):ctx.moveTo(px,py));ctx.closePath();
     ctx.fillStyle='#c9ccc4';ctx.fill();
     ctx.lineWidth=.018;ctx.strokeStyle='#4e535c';ctx.stroke();
   }
   for(const [rx,ry] of [[-.68,-.46],[.68,-.46],[0,.84]]){
     ctx.beginPath();ctx.arc(rx,ry,.048,0,Math.PI*2);ctx.fillStyle='#5c616a';ctx.fill();
     ctx.beginPath();ctx.arc(rx-.01,ry-.01,.034,0,Math.PI*2);ctx.fillStyle='#e7e9e2';ctx.fill();
   }
   // Subtle cyan energy outline and impact flash.
   shieldPath(1.015);
   ctx.lineWidth=.024;ctx.strokeStyle=`rgba(165,248,255,${.45+.5*flash})`;ctx.stroke();
   if(flash>.01){
     shieldPath(1);
     ctx.fillStyle=`rgba(185,252,255,${.45*flash})`;ctx.fill();
   }
   ctx.restore();
 }
 function drawParry(p,eye,w,h,shieldImage){
   const {age,shield}=p;
   const s=Math.min(w,h)/720, base=110*s;
   const {x,y,radius,impact,flash:shieldFlash,tilt}=p.modelPose??shieldLayout(p,w,h);
   const center={x,y};
   if(shield>0&&!p.modelPose){
     glow(x,y,radius*(.95+.25*shieldFlash),'34,211,255',(.38+.32*shieldFlash)*shield);
     ctx.save();ctx.translate(x,y);
     const zoom=radius*(.35+.65*shield)*(1-.07*shieldFlash);
     ctx.rotate(tilt);
     if(shieldImage?.naturalWidth && shieldImage?.naturalHeight){
       const maxDim=zoom*2.05;
       const ratio=shieldImage.naturalWidth/shieldImage.naturalHeight;
       const dw=ratio>=1?maxDim:maxDim*ratio, dh=ratio>=1?maxDim/ratio:maxDim;
       ctx.globalAlpha=shield;
       ctx.shadowColor='#2ecbff';ctx.shadowBlur=(12+16*shieldFlash)*s;
       ctx.drawImage(shieldImage,-dw/2,-dh/2,dw,dh);
       ctx.shadowBlur=0;
       if(shieldFlash>.01){
         ctx.globalCompositeOperation='screen';
         glow(0,0,Math.max(dw,dh)*.55,'175,248,255',.65*shieldFlash*shield);
       }
     }else{
       ctx.scale(zoom,zoom);
       drawDefaultShield(s,shield,shieldFlash);
     }
     ctx.restore();
   }
   if(age<0){
     if(p.diverted&&shield>.45){
       ctx.save();ctx.translate(x,y);
       ctx.rotate(p.direction==='right'?0:p.direction==='down'?Math.PI/2:Math.PI);
       const r=radius*.97;
       ctx.shadowColor='#32bfee';ctx.shadowBlur=6*s;
       for(let i=0;i<2;i++){
         const dx=r+i*11*s;
         for(const sign of [-1,1])line({x:dx-10*s,y:sign*12*s},{x:dx,y:0},'#daffff',4*s,shield);
       }
       ctx.restore();
     }
     return;
   }
   function sparks(point,t,color){
     if(t<0||t>.55)return;
     const fade=(1-t/.55)**2;
     const onModel=p.modelPose&&point===center;
     glow(point.x,point.y,radius*((onModel ? .76 : 1.3)+t),color,fade*(onModel ? .72 : 1));
     ring(point.x,point.y,radius*(.18+t*3.6),'#bcffff',fade,3*s);
     for(let i=0;i<34;i++){
       const q=i*2.399, r=radius*(.11+t*(1.3+i%7*.58)), dx=Math.cos(q)*r,dy=Math.sin(q)*r;
       line({x:point.x+dx,y:point.y+dy+t*t*radius},{x:point.x+dx*.8,y:point.y+dy*.8+t*t*radius},
          i%4?'#b2faff':'#ffd58c',s*(1+i%3),fade);
     }
   }
   if(age<=HIT&&(!p.diverted||age<RETURN)){
     const returning=age>=RETURN, u=p.wave;
     const color=returning?'80,255,232':'48,154,255';
     const cx=eye.x+(w*.5-eye.x)*u,cy=eye.y+(h*.5-eye.y)*u;
     const r=s*(26+191*u);
     // Successive circular fronts and radial streaks share a vanishing
     // point at the eye. No beam segment connects two screen-space points.
     ctx.save();ctx.globalCompositeOperation='screen';
     for(let i=0;i<3;i++){
       const k=1-i*.26;
       const px=eye.x+(cx-eye.x)*k,py=eye.y+(cy-eye.y)*k;
       energyRing(px,py,r*k,0,1,age+i,.94-i*.29,s*(1.35+u));
     }
     for(let i=0;i<32;i++){
       const a=i*2.39996,dx=Math.cos(a),dy=Math.sin(a);
       const length=r*(.7+.57*Math.sin(5*i+age*18)**2);
       const tip={x:cx+dx*length,y:cy+dy*length};
       const from={x:eye.x+(tip.x-eye.x)*.64,y:eye.y+(tip.y-eye.y)*.64};
       line(from,tip, returning?'#bafff6':'#a8deff',s*(1+i%3),.38+.48*u);
     }
     // The 3D face is already lit by the impact. Keep the wave front visible
     // without washing out the raised details underneath the contact point.
     glow(cx,cy,r*(p.modelPose?1.26:1.85),color,p.modelPose ? .61 : .98);
     ring(cx,cy,r*.6,'#efffff',.92,3.3*s);
     glow(cx,cy,r*(p.modelPose ? .52 : .72),color,1);
     ctx.restore();
   }
   sparks(center,impact,'0,232,255');
   if(p.diverted){drawRicochet(ctx,p,w,h);return;}
   if(p.direction==='perfect'&&age<1.3){
     drawTimeStop(ctx,w,h,p.contactTime);
     const strength=smooth((impact+.16)/.16)*(1-smooth((impact-.19)/.71));
     ctx.save();
     ctx.globalCompositeOperation='screen';
     const k=radius*(1.06+impact*.5);
     for(let i=0;i<72;i++){
       const a=i*2.399+age*.42,dx=Math.cos(a),dy=Math.sin(a);
       const r=k*(.74+(i%9)*.065+impact*(.55+i%4));
       const tip={x:x+r*dx,y:y+r*dy};
       const len=(i%3===0?18:7)*s;
       line(tip,{x:tip.x+len*dx,y:tip.y+len*dy},i%4?'#ffc96d':'#fff7d3',s*1.9,strength);
       if(i%5===0)glow(tip.x,tip.y,13*s,'255,166,47',strength);
     }
     ring(x,y,Math.max(0,k),'#ffd178',strength,2.8*s);
     ring(x,y,Math.max(0,k+9*s),'#fff3cd',strength*.8,1.1*s);
     ctx.restore();
   }
   if(age<HIT)return;
   const {burst,flash,overload}=p.blast;
   if(p.hit<.52){
     glow(eye.x,eye.y,base*1.6,'255,137,31',1-smooth(p.hit/.32));
     sparks(eye,p.hit,'255,142,43');
   }
   const core={x:eye.x,y:eye.y+h*.14};
   if(overload>0){
     glow(core.x,core.y,base*1.1,'61,180,255',overload*.56);
     const reach=base*overload*1.82;
     line({x:core.x-reach,y:core.y},{x:core.x+reach,y:core.y},'#c4faff',1.6*s,overload*.76);
   }
   if(burst>=0 && burst<BURST_END){
     glow(core.x,core.y,base*(2.6+burst*3),'255,175,57',flash);
     glow(core.x,core.y,base*1.7,'255,246,180',flash);
     ring(core.x,core.y,base*(.31+burst*6.3),'#ffe09a',.76*(1-burst/BURST_END)**2,s*3);
   }
 }
 function draw(f,eye,target,scale=1,sf={active:false},parry=null,shieldImage=null){
   if(!f.active&&!sf.active)return effects.clear();
   const t=f.time,c=f.charge,s=scale;
   const aim=f.aim&&!sf.active,charge=c>0&&t<ATTACK.fireAt;
   const flash=f.flash>0&&(!parry||parry.age<0);
   const beam=sf.active?0:f.beam,impact=f.impact>0&&!sf.active;
   const shot=sf.active&&sf.viewerShot,white=sf.active&&sf.white>0;
   const block=parry&&(parry.diverted?parry.age<REDIRECT_END:parry.blast.burst<BURST_END);
   const animated=aim||charge||flash||beam||impact||shot||white||block;
   const glass=shatterFrame(sf.glassAge);
   if(!animated&&!glass)return effects.clear();
   // The opaque white flash and settled glass hold still over moving WebGL.
   ctx=effects.begin(white&&sf.white===1&&!glass?'white':!animated?glass:null);
   if(!ctx)return;
   const w=innerWidth,h=innerHeight;
   ctx.lineCap='round';ctx.globalCompositeOperation='source-over';
   if(aim){
     line(eye,target,'#ff174c',1.05*s,.70);line(eye,target,'#ff274a',5*s,.10);
     const pulse=(t*(1.8+c*6))%1;
     ring(target.x,target.y,(12+12*(1-pulse))*s,'#ff315d',(1-pulse)*.75,1.2*s);
     ring(target.x,target.y,9*s,'#ff5578',.85,1.2*s);
     line({x:target.x-16*s,y:target.y},{x:target.x-5*s,y:target.y},'#ff5372',1.2*s);
     line({x:target.x+5*s,y:target.y},{x:target.x+16*s,y:target.y},'#ff5372',1.2*s);
     line({x:target.x,y:target.y-16*s},{x:target.x,y:target.y-5*s},'#ff5372',1.2*s);
     line({x:target.x,y:target.y+5*s},{x:target.x,y:target.y+16*s},'#ff5372',1.2*s);
     glow(target.x,target.y,14*s,'255,30,75',.5);
   }
   const angle=Math.atan2(target.y-eye.y,target.x-eye.x);
   if(charge){
     const pulse=.84+.16*Math.sin(t*(12+c*28)),r=(27+44*c)*s;
     glow(eye.x,eye.y,r*1.5,'40,170,255',(.25+c*.6)*pulse);
     energyRing(eye.x,eye.y,r, sf.active?0:angle,sf.active?.9:.58,t,(.25+.75*c)*pulse,s);
     // Long curved streamers converge toward the lens as charging accelerates.
     for(let i=0;i<6;i++){
       const q=i*Math.PI/3+.22*Math.sin(t*1.2+i),u=(t*(.55+c*.7)+i*.17)%1;
       const reach=r*(1.35+1.5*(1-u));
       const a={x:eye.x+Math.cos(q)*reach,y:eye.y+Math.sin(q)*reach};
       const b={x:eye.x+Math.cos(q+.58)*r*.8,y:eye.y+Math.sin(q+.58)*r*.8};
       const gradient=ctx.createLinearGradient(a.x,a.y,eye.x,eye.y);
       gradient.addColorStop(0,'rgba(70,170,255,0)');gradient.addColorStop(.3,'rgba(90,215,255,.65)');gradient.addColorStop(1,'#f3ffff');
       ctx.save();ctx.strokeStyle=gradient;ctx.globalAlpha=c*(.35+.65*Math.sin(u*Math.PI));ctx.lineWidth=(.8+1.2*c)*s;
       ctx.shadowColor='#42bfff';ctx.shadowBlur=4*s;ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.quadraticCurveTo(b.x,b.y,eye.x,eye.y);ctx.stroke();ctx.restore();
     }
     glow(eye.x,eye.y,(8+18*c)*s,'130,235,255',.5+c*.45);
   }
   if(flash){
     glow(eye.x,eye.y,(42+65*f.flash)*s,'75,200,255',f.flash);
     line({x:eye.x-140*s*f.flash,y:eye.y},{x:eye.x+140*s*f.flash,y:eye.y},'#9fe9ff',1.5*s,f.flash*.9);
     line({x:eye.x,y:eye.y-68*s*f.flash},{x:eye.x,y:eye.y+68*s*f.flash},'#e9fcff',1.5*s,f.flash*.8);
   }
   if(beam){
     const age=t-ATTACK.fireAt,travel=smooth(age/.065);
     const tip={x:eye.x+(target.x-eye.x)*travel,y:eye.y+(target.y-eye.y)*travel};
     ctx.save();ctx.globalCompositeOperation='screen';ctx.shadowColor='#159fff';ctx.shadowBlur=18*s;
     lance(eye,tip,34*s,'#097dff',beam*.24);
     lance(eye,tip,21*s,'#21bcff',beam*.6);
     lance(eye,tip,12*s,'#baf7ff',beam);
     lance(eye,tip,7*s,'#ffffff',beam);
     ctx.restore();
     energyRing(eye.x+Math.cos(angle)*12*s,eye.y+Math.sin(angle)*12*s,(28+age*40)*s,angle,.35,t,beam,s);
     for(let i=0;i<3;i++){
       const u=(age*4.5+i/3)%1;
       if(u>travel)continue;
       energyRing(eye.x+(target.x-eye.x)*u,eye.y+(target.y-eye.y)*u,(12+10*u)*s,angle,.22,t+i,beam*.38,s*.5);
     }
     glow(eye.x,eye.y,74*s,'100,215,255',beam);
   }
   if(impact){
     const age=Math.max(0,t-ATTACK.fireAt-.06),a=f.impact;
     glow(target.x,target.y,(55+age*70)*s,'70,185,255',a);
     ring(target.x,target.y,(8+age*85)*s,'#8de5ff',a*.85,2.1*s);
     ring(target.x,target.y,(4+age*50)*s,'#ffffff',a*.8,1.2*s);
     for(let i=0;i<22;i++){
       const angle=i*2.399,velocity=42+(i%5)*18,r=age*velocity*s;
       const p={x:target.x+Math.cos(angle)*r,y:target.y+Math.sin(angle)*r+age*age*50*s};
       const q={x:p.x+Math.cos(angle)*6*s,y:p.y+Math.sin(angle)*6*s};
       line(p,q,i%3?'#b7f0ff':'#ffc38a',1.4*s,a*.9);
     }
   }
   if(block)drawParry(parry,eye,w,h,shieldImage);
   if(shot){
     const age=Math.max(0,t-ATTACK.fireAt),rush=smooth(age/.23);
     const radius=30*s+Math.hypot(w,h)*rush;
     const cx=eye.x+(w/2-eye.x)*rush,cy=eye.y+(h/2-eye.y)*rush;
     glow(cx,cy,radius,'55,193,255',Math.max(.4,f.beam));
     energyRing(cx,cy,radius*.62,0,.9,t,(1-rush)*.9,3*s);
     if(age<.24)for(let i=0;i<12;i++){
       const a=i*Math.PI/6+.05*Math.sin(i*7),r0=radius*.05,r1=radius*(.6+(i%3)*.15);
       line({x:eye.x+Math.cos(a)*r0,y:eye.y+Math.sin(a)*r0},{x:cx+Math.cos(a)*r1,y:cy+Math.sin(a)*r1},i%3?'#9feeff':'#fff',(2+i%3)*s,(1-rush)*.8);
     }
   }
   if(white){ctx.globalAlpha=sf.white;ctx.fillStyle='#ffffff';ctx.fillRect(0,0,w,h);}
   ctx.globalAlpha=1;
   if(glass)drawShatter(ctx,w,h,sf.glassAge);
 }
 return {draw,clear:effects.clear};
}
