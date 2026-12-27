import {strict as assert} from 'node:assert';
import {Group} from 'three';
import {walkSpeed,contactPoints,waterSteps} from './reference/locomotion.js';
assert.equal(walkSpeed(.4,2,.5),.1);
for(const x of [NaN,Infinity,0,-1,null,undefined,'1',200])assert.equal(walkSpeed(x,1,1),null);
const root=new Group(),foot=new Group(),invalid=new Group();
root.add(foot,invalid);
foot.userData.qiiwu={footContact:[0,-.1,0]};
invalid.userData.qiiwu={footContact:[0,null,1]};
const markers=contactPoints(root);
assert.equal(markers.length,1);
const events=[];
const lake={footfall(...data){events.push(data);return true;}};
function sample(y,dt){
  foot.position.set(2-y,y,1);root.updateMatrixWorld(true);
  return waterSteps(markers,lake,dt);
}
assert.equal(sample(.2,.05),0);
assert.equal(sample(0,.05),1);
assert.equal(sample(-.1,.05),0);
assert.equal(events[0][0],1.9);
assert.equal(events[0][3],4);
assert.equal(sample(.15,0),0);
assert.equal(sample(0,.05),0);
console.log('Stride scaling, contact interpolation and pause tests passed');
