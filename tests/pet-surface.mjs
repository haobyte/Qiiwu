import assert from 'node:assert/strict';
import {petSurface} from './reference/pet-surface.mjs';
import {desktopPatrol,notchPatrol,FIRST_STEP} from './reference/guardian-route.mjs';
for(const [w,h,d] of [[1728,1117,2],[2560,1440,1],[900,1440,2],[3440,1440,2]]){
  const cutout={left:w/2-90,top:0,width:180,height:36};
  const style={},sizes=[];
  const surface=petSurface({domElement:{style},setDrawingBufferSize(...spec){sizes.push(spec);}});
  for(const route of [desktopPatrol,notchPatrol]){
    const start=sizes.length;
    for(let step=-40;step<52*30;step++){
      const actor=route(step/30,w,h,cutout);
      const box=surface.follow(actor,w,h,d);
      assert(box.width*box.height<w*h*.08);
      assert(box.left>=0 && box.top>=0 && box.left+box.width<=w && box.top+box.height<=h);
      for(const k of [-.72,.72]){
        const x=Math.max(0,Math.min(w,actor.x+k*actor.size));
        const y=Math.max(0,Math.min(h,actor.y+k*actor.size));
        assert(x>=box.left && x<=box.left+box.width);
        assert(y>=box.top && y<=box.top+box.height);
        // The full viewport is translated, projection is unchanged.
        const screenX=box.left+(x-box.left);
        const glY=box.height+box.top-h+(h-y);
        assert(Math.abs(screenX-x)<1e-5 && Math.abs(box.top+box.height-glY-y)<1e-5);
      }
    }
    assert.equal(sizes.length,start+1,'Only allocate once per patrol size');
    assert.match(style.transform,/translate3d/);
  }
  surface.full(w,h,1.35);
  assert.deepEqual(sizes.at(-1),[w,h,1.35]);
  assert.equal(style.transform,'');
  surface.follow(desktopPatrol(FIRST_STEP,w,h,cutout),w,h,d);
  surface.release();
  assert.equal(style.transform,'');
  assert.equal(style.width,'100%');
}
console.log('Small patrol surface, unclipped corners, viewport translation, reuse and restoration passed');
