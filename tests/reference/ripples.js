// One transparent layer for chimes, combat and the bird's glass fracture.
// Its CSS box covers the display, but the backing store only exists at
// display resolution while an effect is visible.
export function makeRipples(){
  const canvas=document.createElement('canvas');
  canvas.style.display='none';
  canvas.width=canvas.height=1;
  document.body.appendChild(canvas);
  let ctx=null,width=1,height=1,density=1,retained=null;
  function allocate(){
    canvas.width=width;canvas.height=height;
    ctx??=canvas.getContext('2d');
    ctx.setTransform(density,0,0,density,0,0);
    retained=null;
  }
  function resize(w,h,d){
    const x=Math.max(1,Math.round(d*w)),y=Math.max(1,Math.round(d*h));
    if(x===width && y===height && d===density)return;
    width=x;height=y;density=d;
    if(ctx)allocate();
  }
  function clear(){
    if(!ctx)return;
    canvas.style.display='none';
    canvas.width=canvas.height=1;
    ctx=null;retained=null;
  }
  // An unchanged, fully drawn overlay can stay while WebGL animates below it.
  function begin(snapshot=null){
    if(snapshot!==null && retained===snapshot)return null;
    if(!ctx){
      allocate();
      canvas.style.display='block';
    }else ctx.clearRect(0,0,width/density,height/density);
    retained=snapshot;
    return ctx;
  }
  function draw(origin,target,power,elapsed,unit){
    if(!(power>.002 || elapsed>=0 && elapsed<1.6))return clear();
    begin();
    ctx.save();
    ctx.lineCap='round';ctx.globalCompositeOperation='lighter';
    const base=Math.max(16,Math.min(100,unit*.12));
    function circle(x,y,r,opacity,width,colour){
      ctx.globalAlpha=opacity;ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);
      ctx.strokeStyle=colour;ctx.lineWidth=width;ctx.stroke();
    }
    if(power>.002){
      for(let i=0;i<24;i++){
        const phase=i/24*Math.PI*2+power*5,r=base*(1.7-1.13*power)*(1+.15*Math.sin(4*phase));
        circle(origin.x+r*Math.cos(phase),origin.y+r*Math.sin(phase),.8+1.5*(i%3),power*.78,1.4,'#ffe082');
      }
      if(target){
        circle(target.x,target.y,10+19*(1-power),.73*power,1.3,'#f3bd54');
        ctx.globalAlpha=.7*power;ctx.strokeStyle='#ffdc7a';ctx.setLineDash([3,8]);
        ctx.beginPath();ctx.moveTo(origin.x,origin.y);ctx.lineTo(target.x,target.y);ctx.stroke();ctx.setLineDash([]);
      }
    }
    if(elapsed>=0 && elapsed<1.6){
      const destination=target??origin;
      if(target && elapsed<.32){
        ctx.globalAlpha=1-elapsed/.32;ctx.strokeStyle='#fff1b5';ctx.lineWidth=3;
        ctx.shadowColor='#ffb832';ctx.shadowBlur=10;
        ctx.beginPath();ctx.moveTo(origin.x,origin.y);ctx.lineTo(destination.x,destination.y);ctx.stroke();
      }
      const radius=target?130:Math.max(innerWidth,innerHeight)*.54;
      for(let i=0;i<4;i++){
        const p=(elapsed-i*.122)/1.2;
        if(p<0||p>=1)continue;
        const r=6+radius*(1-(1-p)**2);
        circle(destination.x,destination.y,r,(1-p)*.82,1+4*(1-p),i%2?'#83ffea':'#ffdf89');
        circle(destination.x,destination.y,r+6,(1-p)*.44,1.2,'#ffeeab');
      }
    }
    ctx.restore();
  }
  return {canvas,resize,begin,clear,draw};
}
