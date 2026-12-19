import test from 'node:test';
import assert from 'node:assert/strict';
import {profilePhotoSrc,paintProfileButton} from '../school-profile-photo.mjs';
test('private verified JPEG replaces only the header icon; remove restores fallback',()=>{
 const logo={hidden:false},attrs={},image={hidden:true,removeAttribute:k=>delete attrs[k],set src(value){attrs.src=value}};
 const button={querySelector:s=>s==='svg'?logo:image};
 assert.equal(paintProfileButton(button,'/9j/AAAA'),true);
 assert.equal(attrs.src,profilePhotoSrc('/9j/AAAA'));
 assert.equal(logo.hidden,true);assert.equal(image.hidden,false);
 assert.equal(paintProfileButton(button,'https://example.test/image'),false);
 assert.equal(image.hidden,true);assert.equal(logo.hidden,false);assert.equal(attrs.src,undefined);
});
