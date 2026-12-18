import assert from 'node:assert/strict';
import test from 'node:test';
import {profileJpegData,profilePhotoSrc,mountSchoolProfilePhoto} from '../school-profile-photo.mjs';
const jpeg='/9j/2Q==';
test('only bounded JPEG data is accepted as profile image',()=>{
 assert.equal(profileJpegData('data:image/jpeg;base64,'+jpeg),jpeg);
 assert.equal(profilePhotoSrc(jpeg),'data:image/jpeg;base64,'+jpeg);
 assert.equal(profileJpegData('data:image/svg+xml;base64,'+jpeg),null);
 assert.equal(profilePhotoSrc('data:image/jpeg;base64,'+jpeg),null);
 assert.equal(profilePhotoSrc(jpeg.repeat(23000)),null);
});
function element(tag='div'){
 return {tag,children:[],events:{},attrs:{},style:{},ownerDocument:{createElement:element},
  addEventListener(k,f){this.events[k]=f},setAttribute(k,v){this.attrs[k]=v},
  append(...items){this.children.push(...items)},replaceChildren(...items){this.children=items},removeAttribute(k){delete this[k]}};
}
const all=n=>[n,...n.children.flatMap(all)];
test('own-photo controls load, preview, save and remove without auto-upload',async()=>{
 const root=element();let stored=null;const calls=[];
 await mountSchoolProfilePhoto(root,{current:()=>true,normalize:async()=>jpeg,call:async(action,data)=>{
  calls.push([action,data]);if(action==='save')stored=data;if(action==='remove')stored=null;
  return {jpeg_base64:stored};
 }});
 const input=all(root).find(n=>n.tag==='input'),form=all(root).find(n=>n.tag==='form');
 input.files=[{type:'image/jpeg',size:20}];await input.events.change();
 assert.deepEqual(calls.map(x=>x[0]),['read']);
 await form.events.submit({preventDefault(){}});
 assert.deepEqual(calls.map(x=>x[0]),['read','save']);assert.equal(stored,jpeg);
 await all(root).find(n=>n.textContent==='Remove photo').events.click();
 assert.deepEqual(calls.map(x=>x[0]),['read','save','remove']);assert.equal(stored,null);
});
