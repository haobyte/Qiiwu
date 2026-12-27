import * as T from 'three';
import {attackFrame, smooth} from './attack-timeline.mjs';
import {cinematicFrame} from './cinematic-timeline.mjs';
import {notchEntranceFrame, showPerformance} from './entrance.mjs';

export function performanceAt(t, show, lake, cutout, screen) {
  const clock = lake && show ? (t < 14 ? t / 2 : t - 7) : t;
  const cinema = cinematicFrame(show ? clock : -1);
  const frame = attackFrame(show ? (cinema.restore ? -1 : cinema.attackTime) : t);
  const motion = show && !cinema.restore ? showPerformance(clock) : null;
  const entrance = motion && cutout ? notchEntranceFrame(clock, cutout, screen) : null;
  if (entrance) cinema.bodyVisible = entrance.bodyVisible;
  else if (lake && show) cinema.bodyVisible = t >= .9;
  return {frame, cinema, motion, entrance};
}

// Only a model with a matching local joint profile opts into this effect.
// The light follows the moving joint, including during turns and recoil.
export function bindBeam(root, anchor) {
  if (!anchor?.joint) return null;
  const head = root.getObjectByName(anchor.joint);
  if (!head?.parent || anchor.origin?.length !== 3 || !anchor.origin.every(Number.isFinite)) return null;
  const point = new T.Vector3().fromArray(anchor.origin);
  const glow = {value: 0}, pulse = {value: 0};
  const previous = new T.Quaternion();
  let posed = false;
  const materials = new Set();
  root.traverse(node => {
    if (node.isMesh) for (const m of [node.material].flat()) materials.add(m);
  });
  for (const material of materials) {
    if (!material.isMeshStandardMaterial) continue;
    material.onBeforeCompile = shader => {
      shader.uniforms.uCharge = glow;
      shader.uniforms.uPulse = pulse;
      shader.fragmentShader = 'uniform float uCharge; uniform float uPulse;\n' +
        shader.fragmentShader.replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
        float redMark = smoothstep(0.12,0.24,(diffuseColor.r-max(diffuseColor.g,diffuseColor.b))/(dot(diffuseColor.rgb,vec3(1.0))+0.01))*smoothstep(0.04,0.22,diffuseColor.r);
        totalEmissiveRadiance += vec3(2.6,0.008,0.19)*redMark*(uCharge*.68+uPulse*.65);
        totalEmissiveRadiance += vec3(0.09,0.001,0.008)*uCharge;
        diffuseColor.rgb = mix(diffuseColor.rgb,diffuseColor.rgb*vec3(1.22,0.58,0.62),uCharge*.32);`);
    };
    material.customProgramCacheKey = () => 'pulse-v1';
    material.needsUpdate = true;
  }

  function reset() {
    if (posed) head.quaternion.copy(previous);
    posed = false;
    glow.value = pulse.value = 0;
  }

  function pose({frame:f, motion, cinema}, camera, box, target, startYaw) {
    head.getWorldPosition(base);
    const depth = base.clone().project(camera).z;
    const world = new T.Vector3((target.x-box.left)/box.width*2-1, 1-(target.y-box.top)/box.height*2, depth).unproject(camera);
    if (motion) world.addScaledVector(camera.position.clone().sub(base), 2);
    const delta = head.parent.worldToLocal(world).sub(head.position);
    const yaw = Math.atan2(-delta.z, delta.x);
    const pitch = T.MathUtils.clamp(Math.atan2(delta.y, Math.hypot(delta.x,delta.z)), -.12, .12);
    const from = motion ? motion.headScan : startYaw;
    const blend = motion ? motion.track : smooth(f.time/.28)*(1-smooth((f.time-4.35)/1.2));
    previous.copy(head.quaternion);
    posed = true;
    head.rotation.set(0, from + Math.atan2(Math.sin(yaw-from),Math.cos(yaw-from))*blend, pitch*blend+.08*f.recoil, 'YXZ');
    const t = motion ? cinema.time*1.2 : f.time;
    glow.value = motion ? Math.max(f.malice, .1+.22*cinema.progress) : f.malice;
    pulse.value = f.active ? .2+.28*f.charge+(.16+.36*f.charge)*(.5+.5*Math.sin(t*(4+f.charge*12))) : 0;
    const p = head.localToWorld(point.clone()).project(camera);
    return {x:box.left+(p.x+1)*box.width/2, y:box.top+(1-p.y)*box.height/2};
  }
  const base = new T.Vector3();
  return {reset, pose, get yaw(){return head.rotation.y;}};
}
