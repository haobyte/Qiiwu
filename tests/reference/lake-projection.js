import * as T from 'three';

// Reference lens for the original plate. Project in world coordinates so a
// dolly moves nearby stones relative to the remote shore on any display.
export const plateEye=new T.Vector3(0,1.67,6.35);
const lens=new T.PerspectiveCamera(48,1672/941,.04,200);
lens.position.copy(plateEye);
lens.lookAt(0,1.25,-3.68);
lens.updateMatrixWorld();
const plateMatrix=new T.Matrix4().multiplyMatrices(lens.projectionMatrix,lens.matrixWorldInverse);

export function plateUniforms(texture){
 return {originalLens:{value:!!texture.userData.originalLens},plateMap:{value:texture},plateLens:{value:plateMatrix},plateEye:{value:plateEye}};
}

export const plateShader=`
 uniform bool originalLens;uniform sampler2D plateMap;uniform mat4 plateLens;uniform vec3 plateEye;
 vec2 plateUV(vec4 world){
   vec4 clip=plateLens*world;
   return clamp(.5+.5*clip.xy/max(.001,clip.w),.0005,.9995);
 }
 // Invert refraction at a flat reference surface. A bottom point projects
 // through the waterline before reaching the original lens.
 vec2 floorUV(vec3 bottom){
   vec2 delta=bottom.xz-plateEye.xz;
   float range=max(.001,length(delta)),air=range,depth=max(0.,-bottom.y);
   for(int i=0;i<3;i++){
     float sinAir=air*inversesqrt(air*air+plateEye.y*plateEye.y);
     air=max(0.,range-depth*sinAir*inversesqrt(1.333*1.333-sinAir*sinAir));
   }
   vec2 entry=plateEye.xz+delta*(air/range);
   if(originalLens)return plateUV(vec4(entry.x,0.,entry.y,1.));
   // The foreground extends past the reference frame when the camera dips.
   // Roll the bed UVs smoothly back over nearby gravel instead of smearing
   // the last row of the source image. Keep the sky projection independent.
   vec4 clip=plateLens*vec4(entry.x,0.,entry.y,1.);
   vec2 uv=.5+.5*clip.xy/max(.001,clip.w);
   float y=uv.y;
   if(y<.11){
     float d=.11-y;
     uv.y=.11-d/(1.+d*10.);
     uv.x+=.018*sin(d*21.+4.*entry.x)*smoothstep(.0,.16,d);
   }
   uv.x=1.-abs(mod(uv.x,2.)-1.);
   return clamp(uv,.001,.999);
 }`;
