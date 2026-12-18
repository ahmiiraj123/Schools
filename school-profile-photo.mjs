const maxBytes=65536;
const maxChars=Math.ceil(maxBytes/3)*4;
const dataPrefix='data:image/jpeg;base64,';
const fileTypes=new Set(['image/jpeg','image/png','image/webp','image/avif','image/heic','image/heif']);
const validBase64=s=>{
 if(typeof s!=='string'||s.length<8||s.length>maxChars||!/^\/9j\/[A-Za-z0-9+/]*={0,2}$/.test(s)||s.length%4!==0)return false;
 const padding=s.endsWith('==')?2:s.endsWith('=')?1:0;
 return (s.length/4)*3-padding<=maxBytes;
};
export function profilePhotoSrc(value){return validBase64(value)?dataPrefix+value:null;}
export function profileJpegData(dataUrl){return typeof dataUrl==='string'&&dataUrl.startsWith(dataPrefix)&&validBase64(dataUrl.slice(dataPrefix.length))?dataUrl.slice(dataPrefix.length):null;}
export async function normalizeSchoolProfilePhoto(file,doc=document){
 if(!file||!Number.isFinite(file.size)||file.size<=0||file.size>8*1024*1024)
  throw new Error('Choose an image smaller than 8 MB.');
 if(!fileTypes.has(file.type))throw new Error('Choose a JPG, PNG, WebP or supported phone photo.');
 let source, objectUrl=null;
 try{
  if(typeof createImageBitmap==='function')try{source=await createImageBitmap(file);}catch{}
  if(!source){
   objectUrl=URL.createObjectURL(file);
   source=doc.createElement('img');
   await new Promise((resolve,reject)=>{
    source.onload=resolve;source.onerror=()=>reject(new Error('This image format could not be opened. Try a JPG or PNG.'));
    source.src=objectUrl;
   });
  }
  const width=source.naturalWidth||source.width,height=source.naturalHeight||source.height;
  const side=Math.min(width,height);
  if(!Number.isFinite(side)||side<1)throw new Error('This image could not be opened.');
  const canvas=doc.createElement('canvas'),ctx=canvas.getContext('2d');
  if(!ctx)throw new Error('This browser cannot prepare photos.');
  canvas.width=canvas.height=256;
  ctx.fillStyle='#fff';ctx.fillRect(0,0,256,256);
  ctx.drawImage(source,(width-side)/2,(height-side)/2,side,side,0,0,256,256);
  for(const quality of [.88,.72,.52,.35]){
   const data=profileJpegData(canvas.toDataURL('image/jpeg',quality));
   if(data)return data;
  }
  throw new Error('This photo could not be resized. Try another image.');
 }finally{
  source?.close?.();
  if(objectUrl)URL.revokeObjectURL(objectUrl);
 }
}
export async function mountSchoolProfilePhoto(root,{current,call,schoolName='',roleLabel='',normalize=normalizeSchoolProfilePhoto}){
 if(!current())return;
 const doc=root.ownerDocument;
 const el=(tag,copy='',cls='')=>{const node=doc.createElement(tag);if(copy)node.textContent=copy;if(cls)node.className=cls;return node;};
 const stylesheet=el('link');stylesheet.rel='stylesheet';stylesheet.href='./school-profile-photo.css?v=1';
 const card=el('section','','school-profile-photo-card');
 const meta=el('div','','school-profile-photo-meta'),headline=el('h2','Profile photo');
 const avatar=el('div','','school-profile-avatar'),fallback=el('span','◉','school-profile-avatar-placeholder'),image=el('img');
 fallback.setAttribute('aria-hidden','true');image.alt='Your profile photo';image.width=image.height=112;image.hidden=true;avatar.append(fallback,image);
 const scope=el('p',[schoolName,roleLabel].filter(Boolean).join(' · '),'school-profile-photo-scope');
 const privacy=el('p','Your photo is private to your school account. It isn’t shown in class lists.','school-profile-photo-privacy');
 meta.append(scope,headline,privacy);
 const form=el('form','','school-profile-photo-form'),label=el('label','Choose photo','school-profile-photo-label'),input=el('input');
 input.type='file';input.accept='image/jpeg,image/png,image/webp,image/avif,image/heic,image/heif';input.disabled=true;label.append(input);
 const actions=el('div','','school-profile-photo-actions'),save=el('button','Save photo','action'),remove=el('button','Remove photo','quiet');
 save.type='submit';remove.type='button';save.disabled=true;remove.hidden=true;
 actions.append(save,remove);
 const note=el('p','Loading photo…','school-profile-photo-note');note.setAttribute('role','status');
 const guid=el('small','A square crop is previewed before you save. Maximum 8 MB.');
 form.append(label,guid,actions,note);card.append(avatar,meta,form);root.replaceChildren(stylesheet,card);
 let stored=null,pending=null,busy=true;
 function paint(){
  const src=profilePhotoSrc(pending||stored);image.hidden=!src;fallback.hidden=!!src;
  if(src)image.src=src;else image.removeAttribute('src');
  input.disabled=busy;save.disabled=busy||!pending;remove.disabled=busy;remove.hidden=!stored;
 }
 const accept=data=>{
  if(!data||!Object.hasOwn(data,'jpeg_base64')||(data.jpeg_base64!==null&&!validBase64(data.jpeg_base64)))throw new Error('Unexpected photo response.');
  stored=data.jpeg_base64;
 };
 input.addEventListener('change',async()=>{
  if(!current()||busy||!input.files?.[0])return;
  pending=null;busy=true;note.textContent='Preparing your photo…';paint();
  try{
   const next=await normalize(input.files[0],doc);
   if(!current())return;
   if(!validBase64(next))throw new Error('This photo could not be prepared.');
   pending=next;note.textContent='Preview ready. Choose Save photo to keep it.';
  }catch(e){if(current())note.textContent=e?.message||'Could not prepare this photo.';}
  finally{if(current()){input.value='';busy=false;paint();}}
 });
 form.addEventListener('submit',async e=>{
  e.preventDefault();if(!current()||busy||!pending)return;
  busy=true;paint();note.textContent='Saving photo…';
  try{const data=await call('save',pending);if(current()){accept(data);pending=null;note.textContent='Profile photo saved.';}}
  catch{if(current())note.textContent='Photo could not be saved. Try again.';}
  finally{if(current()){busy=false;paint();}}
 });
 remove.addEventListener('click',async()=>{
  if(!current()||busy||!stored)return;
  busy=true;paint();note.textContent='Removing photo…';
  try{const data=await call('remove');if(current()){accept(data);pending=null;note.textContent='Profile photo removed.';}}
  catch{if(current())note.textContent='Photo could not be removed. Try again.';}
  finally{if(current()){busy=false;paint();}}
 });
 try{const data=await call('read');if(current()){accept(data);note.textContent='';}}
 catch{if(current())note.textContent='Could not load the current photo. Refresh to try again.';}
 finally{if(current()){busy=false;paint();}}
}
