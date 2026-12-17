import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizePaperLogo,readPaperLogo} from '../school-paper-logo.mjs';

const png='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==';
const jpeg='data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAoHBwgHBgoICAgLCgoLDhgQDg0NDh0VFhEYIx8lJCIfIiEmKzcvJik0KSEiMEExNDk7Pj4+JS5ESUM8SDc9Pjv/wAALCAACAAIBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAAB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AZn//2Q==';
const bytes=url=>Uint8Array.from(atob(url.split(',')[1]),c=>c.charCodeAt(0));
const file=(url,mime='image/png')=>new Blob([bytes(url)],{type:mime});
const raster=(raw,w,h)=>{
 const b=bytes(raw);const v=new DataView(b.buffer);v.setUint32(16,w);v.setUint32(20,h);
 return 'data:image/png;base64,'+btoa(String.fromCharCode(...b));
};
test('allows only strict bounded raster data URLs',()=>{
 assert.equal(normalizePaperLogo(png),png);assert.equal(normalizePaperLogo(jpeg),jpeg);
 for(const bad of ['https://x/a.png',png.replace('png','svg+xml'),png.replace('png','jpeg'),
  png.slice(0,-5),png+' ',png.slice(0,22)+'A'.repeat(64_000),raster(png,100_000,1),null]){
  assert.equal(normalizePaperLogo(bad),null);
 }
});
test('rejects fake and oversized bitmap headers before calling decoder',async()=>{
 let decoded=0;const document={defaultView:{createImageBitmap:()=>{decoded++;throw Error();}}};
 await assert.rejects(readPaperLogo(file(raster(png,20_000,1)),{document}),/dimensions/i);
 await assert.rejects(readPaperLogo(new Blob(['svg'],{type:'image/png'}),{document}),/PNG or JPEG/i);
 assert.equal(decoded,0);
});
test('renders local bitmap to a bounded transparency-preserving PNG',async()=>{
 let draws=0,closed=0,canvas;
 const document={defaultView:{createImageBitmap:async()=>({width:1,height:1,close(){closed++;}})},
 createElement(){canvas={getContext:()=>({drawImage(){draws++;}}),toDataURL:type=>type==='image/png'?png:jpeg};return canvas;}};
 assert.equal(await readPaperLogo(file(png),{document}),png);
 assert.deepEqual([draws,closed,canvas.width,canvas.height],[1,1,1,1]);
});
