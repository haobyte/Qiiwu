// The directional sun and shore never move. The pet and debris are added
// after lake construction. A pet walking on the screen border or the distant
// ridge is positioned for the main lens only and cannot cast a local shadow.
export function lakePasses(scene,camera,shadow,field,surface){
  const shore=new Set(scene.children), muted=[];
  let canvas,staticMap=false;
  function restore(){
    for(const mesh of muted)mesh.castShadow=true;
    muted.length=0;
  }
  function invalidate(){
    staticMap=false;
    field.invalidate();
    surface.invalidate();
  }
  scene.onAfterRender=(_renderer,_scene,view)=>{
    if(view===camera)restore();
  };
  function prepare(renderer,screenPet,quietWater){
    if(canvas!==renderer.domElement){
      canvas?.removeEventListener('webglcontextrestored',invalidate);
      canvas=renderer.domElement;
      canvas?.addEventListener('webglcontextrestored',invalidate);
      staticMap=false;
    }
    restore();
    const moving=scene.children.some(o=>o.visible && o!==screenPet && !shore.has(o));
    shadow.autoUpdate=moving;
    if(!moving && (!staticMap || !shadow.map || shadow.needsUpdate)){
      // Refresh once to erase the last moving shadow. Restore the original
      // flags after the main render, not during the nested water passes.
      screenPet?.traverseVisible(o=>{
        if(o.castShadow){muted.push(o);o.castShadow=false;}
      });
      shadow.needsUpdate=true;
    }
    staticMap=!moving;
    surface.prepare(screenPet,!moving && quietWater);
  }
  function dispose(){
    restore();
    canvas?.removeEventListener('webglcontextrestored',invalidate);
    canvas=null;
  }
  return {prepare,dispose};
}
