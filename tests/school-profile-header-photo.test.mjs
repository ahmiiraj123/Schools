import test from 'node:test';
import assert from 'node:assert/strict';
import {profilePhotoSrc,paintProfileButton} from '../school-profile-photo.mjs';
test('private verified JPEG replaces only the header icon; remove restores fallback',()=>{
 const logo={attrs:new Set(),toggleAttribute(k,v){if(v)this.attrs.add(k);else this.attrs.delete(k);}},attrs={},image={hidden:true,removeAttribute:k=>delete attrs[k],set src(value){attrs.src=value}};
 const button={querySelector:s=>s==='svg'?logo:image};
 assert.equal(paintProfileButton(button,'/9j/AAAA'),true);
 assert.equal(attrs.src,profilePhotoSrc('/9j/AAAA'));
 assert.equal(logo.attrs.has('hidden'),true);assert.equal(image.hidden,false);
 assert.equal(paintProfileButton(button,'https://example.test/image'),false);
 assert.equal(image.hidden,true);assert.equal(logo.attrs.has('hidden'),false);assert.equal(attrs.src,undefined);
});
test('an actual SVG fallback uses the hidden attribute, not an unsupported SVG property',()=>{
 let toggles=0;const svg={toggleAttribute:(name,shown)=>{assert.equal(name,'hidden');assert.equal(typeof shown,'boolean');toggles++;}};
 const img={hidden:true,removeAttribute(){}};
 const b={querySelector:s=>s==='svg'?svg:img};
 paintProfileButton(b,'/9j/AAAA');paintProfileButton(b,null);assert.equal(toggles,2);
});
