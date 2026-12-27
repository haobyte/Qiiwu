import * as T from 'three';
import {flight,fracture,chirp} from './flight.mjs';

export function makeStage(renderer,scene,creature,effects){
  const camera=new T.OrthographicCamera(0,1,1,0,.01,5000);
  camera.position.z=1500;
  let lastHit=-1;
  function drawActor(actor,pose,hidden,cutout,target){
    const w=innerWidth,h=innerHeight;
    camera.right=w;camera.top=h;camera.updateProjectionMatrix();
    const {size,x,y,yaw,tilt=0,peck=0}=pose;
    creature.visible=!hidden;
    creature.scale.setScalar(size);
    creature.rotation.set(0,yaw,tilt,'YXZ');
    creature.position.set(x,h-y,0);
    if(peck>0){
      const tip=actor.anchor.getWorldPosition(new T.Vector3());
      creature.position.x+=(target.x-tip.x)*peck;
      creature.position.y+=(h-target.y-tip.y)*peck;
    }
    renderer.setViewport(0,0,w,h);
    renderer.setScissorTest(false);renderer.clear();renderer.render(scene,camera);
    if(cutout){
      renderer.setScissor(cutout.left,h-cutout.height,cutout.width,cutout.height);
      renderer.setScissorTest(true);renderer.clear();renderer.setScissorTest(false);
    }
  }
  function draw(actor,pose,hidden,cutout,target){
    effects.clear();
    drawActor(actor,pose,hidden,cutout,target);
  }
  function start(options,origin){
    lastHit=-1;
    return {elapsed:0,start:origin,target:options.apple||{x:21,y:14},cutout:options.cutout};
  }
  function perform(actor,config,run,dt,muted){
    run.elapsed+=dt;
    const t=run.elapsed;
    const hit=config.hits.findIndex((at,i)=>i>lastHit&&t>=at);
    // Render an exact contact even when a WebKit frame arrives late.
    const pose=flight(hit>=0?config.hits[hit]:t,config,run.start,run.target,innerWidth,innerHeight);
    if(hit>=0){
      if(!muted)chirp(hit===2?'crack':'tap');
      lastHit=hit;
    }
    if(!muted&&t-dt<.32&&t>=.32)chirp('tweet');
    actor.pose(t,pose);
    drawActor(actor,pose,false,run.cutout,run.target);
    if(hit===2){
      const tip=actor.anchor.getWorldPosition(new T.Vector3());
      run.origin={x:tip.x,y:innerHeight-tip.y};
    }
    if(run.origin && pose.age<2.6)fracture(effects.begin(),run.origin,pose.age,innerWidth,innerHeight);
    else effects.clear();
    return pose.finished;
  }
  return {draw,start,perform};
}
