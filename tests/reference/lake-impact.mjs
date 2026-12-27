// A planted claw has already slowed horizontally by the time it crosses the
// water. Use its displacement from toe-off as well as its entry velocity.
const unit = value => Math.min(1, Math.max(0, value));
export function clawImpact(stride, down, vx, vz) {
  const reach = unit((stride - .20) / .78);
  const plunge = unit((down - .32) / 3.9);
  const sweep = Math.hypot(vx, vz);
  const load = unit(.60 * reach + .27 * plunge + .13 * unit(sweep / 4.1));
  return {
    load, stride, down, angle: Math.atan2(vz, vx), sweep: unit(sweep / 4.1),
    beads: Math.round(5 + 24 * load),
    height: .046 + .35 * load ** 1.45,
    spread: .085 + .31 * load,
    waveHeight: .018 + .075 * load ** 1.25,
    waveRadius: .095 + .123 * load
  };
}
