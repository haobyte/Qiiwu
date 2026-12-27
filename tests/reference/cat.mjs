import * as T from 'three';

export const ground = -.282;
const vec = (x,y,z) => new T.Vector3(x,y,z);
export const legs = [[1,1,0],[1,-1,.5],[-1,1,.5],[-1,-1,0]].map(([end,side,phase])=>({
  hip:vec(.123*end,-.044,.089*side),
  knee:vec(.015*end,-.145,.12*side),
  foot:vec(.15*end,ground,.117*side), phase
}));
