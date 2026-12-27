// The native surface stays click-through. Only the small, transparent WebGL
// layer moves. Keep screen-space projection for IK, the cutout and the beam.
export function petSurface(renderer){
  const canvas=renderer.domElement;
  let current=null;
  function apply(left,top,width,height,ratio,small){
    if(!current || width!==current.width || height!==current.height || ratio!==current.ratio){
      renderer.setDrawingBufferSize(width,height,ratio);
      canvas.style.width=width+'px';
      canvas.style.height=height+'px';
    }
    if(!current || small!==current.small || left!==current.left || top!==current.top){
      canvas.style.transform=small?'translate3d('+left+'px,'+top+'px,0)':'';
    }
    current={left,top,width,height,ratio,small};
    return current;
  }
  function full(w,h,density){
    return apply(0,0,w,h,density,false);
  }
  function follow(path,w,h,density){
    // Fits the six extended limbs through a somersault. Use integer CSS
    // origins and a fixed allocation through corners, including offscreen entry.
    const side=Math.ceil(path.size*.8+8)*2;
    const width=Math.min(w,side),height=Math.min(h,side);
    const left=Math.min(w-width,Math.max(0,Math.round(path.x-width/2)));
    const top=Math.min(h-height,Math.max(0,Math.round(path.y-height/2)));
    return apply(left,top,width,height,density,true);
  }
  function release(){
    current=null;
    canvas.style.transform='';
    canvas.style.width=canvas.style.height='100%';
  }
  return {full,follow,release};
}
