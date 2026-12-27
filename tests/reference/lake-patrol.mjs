import {CatmullRomCurve3, MathUtils, Vector3} from 'three';

// Arc length is also the gait clock. A stance stays at its original world
// position even through a bend or when the patrol crosses the loop seam.
const path = new CatmullRomCurve3([
  [-.45, 1.0], [-1.60, .30], [-1.55, -1.65], [-1.27, -3.8],
  [-1.48, -5.85], [-.15, -7.35], [2.20, -7.15], [2.68, -4.4],
  [2.42, -2.00], [1.35, -.42], [.78, .75]
].map(([x,z]) => new Vector3(x,0,z)), true);
path.arcLengthDivisions = 600;
export const lapLength = path.getLength();
const stance = .53;
const wrap = distance => MathUtils.euclideanModulo(distance - 1.25, lapLength) / lapLength;

export function patrolPose(distance) {
  const u = wrap(distance);
  const position = path.getPointAt(u), tangent = path.getTangentAt(u);
  return {position, yaw: -Math.atan2(tangent.z, tangent.x), walk: 1, pitch: 0};
}

// Ease into bends before the body changes heading. Integrate cadence over
// this closed profile once so all four paws use the same reversible gait clock.
const samples = 256, cycles = 34;
const speeds = [], phases = [0];
for (let i = 0; i < samples; i++) {
  const d = i * lapLength / samples;
  const a = path.getTangentAt(wrap(d - .38)), b = path.getTangentAt(wrap(d + .91));
  const bend = Math.acos(MathUtils.clamp(a.dot(b), -1, 1));
  const open = 1 - MathUtils.smoothstep(bend, .12, 1.04);
  speeds.push(.95 + .48 * open + .065 * Math.sin(4 * Math.PI * i / samples));
}
for (let i = 0; i < samples; i++) {
  const speed = (speeds[i] + speeds[(i + 1) % samples]) / 2;
  phases.push(phases[i] + lapLength / samples / (.47 + .43 * (speed - .95)));
}
const lengthInCycles = phases[samples];
for (let i = 0; i <= samples; i++) phases[i] *= cycles / lengthInCycles;

export function patrolSpeed(distance) {
  const s = MathUtils.euclideanModulo(distance, lapLength) * samples / lapLength;
  const i = Math.floor(s) % samples;
  return MathUtils.lerp(speeds[i], speeds[(i + 1) % samples], s % 1);
}

export function patrolCycle(distance) {
  const lap = Math.floor(distance / lapLength);
  const s = (distance - lap * lapLength) / lapLength * samples;
  const i = Math.min(samples - 1, Math.floor(s));
  return lap * cycles + MathUtils.lerp(phases[i], phases[i + 1], s - i);
}

function cycleDistance(cycle) {
  const lap = Math.floor(cycle / cycles), local = cycle - lap * cycles;
  let lo = 0, hi = samples;
  while (hi - lo > 1) {
    const mid = (lo + hi) >>> 1;
    if (phases[mid] <= local) lo = mid;
    else hi = mid;
  }
  return lapLength * (lap + (lo + (local - phases[lo]) / (phases[hi] - phases[lo])) / samples);
}

function anchor(distance, foot, scale) {
  const {position, yaw} = patrolPose(distance);
  const c = Math.cos(yaw), s = Math.sin(yaw);
  position.x += (c * foot.x + s * foot.z) * scale;
  position.z += (-s * foot.x + c * foot.z) * scale;
  return position;
}

export function patrolFoot(distance, leg, scale, supportAt) {
  const cycle = patrolCycle(distance) + leg.phase;
  const phase = cycle - Math.floor(cycle);
  const center = Math.floor(cycle) - leg.phase + stance / 2;
  const point = anchor(cycleDistance(center), leg.foot, scale);
  const planted = phase < stance;
  let lift = 0;
  if (!planted) {
    const next = anchor(cycleDistance(center + 1), leg.foot, scale);
    // The outside claw travels further around a bend and clears the water
    // higher. The inside claw takes a shorter recovery stroke.
    const stride = point.distanceTo(next);
    const u = (phase - stance) / (1 - stance);
    point.lerp(next, MathUtils.smoothstep(u, 0, 1));
    lift = Math.sin(Math.PI * u);
    point.y = lift * (.21 + .135 * MathUtils.smoothstep(stride, .30, .98));
  }
  point.y += supportAt(point.x, point.z);
  return {point, phase, planted, curl: -.5 * lift};
}
