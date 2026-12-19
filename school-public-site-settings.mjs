export const publicSitePages=['home','about','branches','admissions','jobs','contact'];
export const publicSitePresets=['sage','navy','indigo','stone'];
export const publicSiteSections={
 home:['welcome','highlights'],about:['mission','values'],branches:['overview','visits'],
 admissions:['steps','requirements'],jobs:['working_here','application_process'],contact:['enquiries','visiting']
};
const label=x=>x.charAt(0).toUpperCase()+x.slice(1).replaceAll('_',' ');
function make(parent,tag,text,className){
 const el=parent.ownerDocument.createElement(tag);if(text!==undefined)el.textContent=text;
 if(className)el.className=className;parent.append(el);return el;
}
export const publicSiteIcons=['book','compass','people','building','calendar','briefcase','mail'];
const designLimits={eyebrow:80,navigation_label:60,primary_label:60,secondary_label:60,artwork_caption:160,brand_mark:12,footer_text:160};
const images={hero_image:{maximum:180000,width:1100,height:720},logo_image:{maximum:48000,width:320,height:320}};
const uploadTypes=new Set(['image/jpeg','image/png','image/webp']);
const homeDesign=new Set(['brand_mark','footer_text','logo_image']);
function cleanText(value,limit,single=false){
 if(typeof value!=='string'||value.length>limit*2||[...value].length>limit||/[<>\u0000-\u0009\u000b\u000c\u000e-\u001f\u007f]/.test(value)
  ||single&&/[\r\n]/.test(value))return null;
 return value.trim();
}
function jpeg(value,maximum){
 return typeof value==='string'&&value.length<=maximum&&value.length%4===0&&/^\/9j\/[A-Za-z0-9+/]*={0,2}$/.test(value);
}
function pageDesign(page,raw){
 if(!raw||typeof raw!=='object'||Array.isArray(raw))return null;
 const result={};
 for(const [key,limit] of Object.entries(designLimits)){
  if(!Object.hasOwn(raw,key))continue;
  const value=cleanText(raw[key],limit,true);
  if(value===null||value&&homeDesign.has(key)&&page!=='home')return null;
  if(value)result[key]=value;
 }
 for(const mode of ['primary','secondary']){
  const key=mode+'_page', value=raw[key]??'';
  if(value!==''&&!publicSitePages.includes(value))return null;
  if(Boolean(value)!==Boolean(result[mode+'_label']))return null;
  if(value)result[key]=value;
 }
 if(Object.hasOwn(raw,'artwork')&&raw.artwork!==''){
  if(!['dawn','none'].includes(raw.artwork))return null;
  result.artwork=raw.artwork;
 }
 for(const [key,spec] of Object.entries(images)){
  if(!Object.hasOwn(raw,key))continue;
  const value=raw[key];
  if(!value||typeof value!=='object'||homeDesign.has(key)&&page!=='home'||!jpeg(value.jpeg_base64,spec.maximum))return null;
  const alt=cleanText(value.alt,140,true);if(!alt)return null;
  result[key]={jpeg_base64:value.jpeg_base64,alt};
 }
 return result;
}
export function publicSitePageInput(page,{title='',content='',preset='',sections={},design={}}={}){
 const keys=publicSiteSections[page];
 if(!Array.isArray(keys)||!publicSitePresets.includes(preset)||!sections||typeof sections!=='object'||Array.isArray(sections))return null;
 title=cleanText(title,100,true);content=cleanText(content,2000);
 if(!title||content===null)return null;
 const settings=pageDesign(page,design);if(!settings)return null;
 const parts=[];
 for(const key of keys){
  const field=sections[key]??'';
  const value=typeof field==='string'?{text:field}:field;
  if(!value||typeof value!=='object'||Array.isArray(value))return null;
  const text=cleanText(value.text??'',1000);if(text===null)return null;
  if(!text)continue;
  const heading=cleanText(value.heading??'',100,true),icon=value.icon??'';
  if(heading===null||icon!==''&&!publicSiteIcons.includes(icon))return null;
  parts.push({key,text,...(heading?{heading}:{}),...(icon?{icon}:{})});
 }
 return {title,content,preset,sections:parts,...(Object.keys(settings).length?{design:settings}:{})};
}
export function publicSiteDraftPreview(state,page,values,schoolName){
 const slug=state?.slug;
 if(typeof slug!=='string'||slug.length>80||!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug)||!publicSitePages.includes(page)||!values)return null;
 const safe=(key,row)=>row?publicSitePageInput(key,{...row,sections:Object.fromEntries(
  (Array.isArray(row.sections)?row.sections:[]).filter(x=>Object.hasOwn(publicSiteSections,key)&&publicSiteSections[key].includes(x?.key)).map(x=>[x.key,x]))}):null;
 const active=safe(page,values);if(!active)return null;
 const navigation={};let branding;
 for(const key of publicSitePages){
  const clean=key===page?active:safe(key,state.draft?.[key]);
  if(clean?.design?.navigation_label)navigation[key]=clean.design.navigation_label;
  if(key==='home'&&clean?.design){
   branding=Object.fromEntries(['brand_mark','footer_text','logo_image'].filter(k=>clean.design[k]).map(k=>[k,clean.design[k]]));
  }
 }
 return {slug,school_name:cleanText(schoolName??'',500,true)||'School website',page,...active,navigation,...(branding?{branding}:{})};
}
export async function encodePublicSitePhoto(file,key,{
 decode=image=>globalThis.createImageBitmap(image),createCanvas=()=>globalThis.document.createElement('canvas')
}={}){
 const spec=images[key];
 if(!spec||!file||!uploadTypes.has(file.type)||!Number.isSafeInteger(file.size)||file.size<1||file.size>8*1024*1024)
  throw Error('Choose a JPEG, PNG or WebP image up to 8 MB.');
 const bitmap=await decode(file);
 try{
  if(!Number.isSafeInteger(bitmap?.width)||!Number.isSafeInteger(bitmap.height)||bitmap.width<1||bitmap.height<1
   ||bitmap.width*bitmap.height>24000000)throw Error('That image is too large. Choose a smaller photo.');
  const initial=Math.min(1,spec.width/bitmap.width,spec.height/bitmap.height);
  const canvas=createCanvas(),context=canvas.getContext('2d',{alpha:false});
  if(!context)throw Error('Image processing is unavailable in this browser.');
  for(const fraction of [1,.82,.66,.5]){
   canvas.width=Math.max(1,Math.round(bitmap.width*initial*fraction));
   canvas.height=Math.max(1,Math.round(bitmap.height*initial*fraction));
   context.fillStyle='#ffffff';context.fillRect(0,0,canvas.width,canvas.height);
   context.drawImage(bitmap,0,0,canvas.width,canvas.height);
   for(const quality of [.87,.74,.60,.46]){
    const value=canvas.toDataURL('image/jpeg',quality);
    if(value.startsWith('data:image/jpeg;base64,')){
     const bytes=value.slice(23);
     if(jpeg(bytes,spec.maximum))return bytes;
    }
   }
  }
  throw Error('Could not make a JPEG small enough. Choose a smaller photo.');
 }finally{bitmap?.close?.();}
}
export function ownerPublicWebsiteDestination(state){
 const slug=state?.slug;
 if(typeof slug!=='string'||slug.length>80||!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug))return null;
 if(state.enabled===true&&state.published?.home&&typeof state.published.home==='object')
  return {href:'/school/'+slug,legacy:false};
 // Dawn already has its separately published public homepage. Do not activate the editable template.
 return slug==='dsc'?{href:'/dawn-science-school',legacy:true}:null;
}
export async function mountPublicSiteSettings(root,{current=()=>true,call,schoolName='',previewRenderer=null}){
 if(!current())return;
 const doc=root.ownerDocument;
 if(!doc.querySelector('link[data-school-public-site-settings-css]')){
  const css=doc.createElement('link');css.rel='stylesheet';css.href='./school-public-site-settings.css?v=2';css.dataset.schoolPublicSiteSettingsCss='';doc.head.append(css);
 }
 root.replaceChildren();
 const panel=make(root,'section',undefined,'public-site-settings');
 make(panel,'h2','Public website settings');
 make(panel,'p','Edit only the six fixed pages. Saving a draft will not change the live website.');
 const status=make(panel,'p','Loading website settings…');status.setAttribute('role','status');
 const body=make(panel,'div');
 let state,page='home',busy=false,drawRun=0;
 const blocks=(parent,copy,fn)=>{
  const button=make(parent,'button',copy,'quiet');button.type='button';
  button.addEventListener('click',fn);return button;
 };
 async function request(action,values={}){
  if(busy||!current())return;
  busy=true;const buttons=new Map([...body.querySelectorAll('button')].map(b=>[b,b.disabled]));
  for(const b of buttons.keys())b.disabled=true;
  try{
   const result=await call({p_action:action,p_revision:state.revision,...values});
   if(!current())return;
   state=result;draw();
   status.textContent={save:'Draft saved. The public page was not changed.',publish:'Published '+label(page)+'.',enable:'Public website enabled.',disable:'Public website disabled.'}[action];
  }catch(e){if(current())status.textContent=e?.serverMessage||'Could not save website settings. Reload and try again.';}
  finally{busy=false;for(const [b,disabled] of buttons)b.disabled=disabled;}
 }
 function draw(){
  const rendered=++drawRun,active=()=>current()&&drawRun===rendered;
  body.replaceChildren();
  const summary=make(body,'section',undefined,'public-site-settings-card');
  make(summary,'h3',state.enabled?'Website enabled':'Website disabled');
  make(summary,'p','School website slug: '+state.slug);
  const published=publicSitePages.filter(p=>state.published?.[p]);
  make(summary,'p',published.length+' of 6 pages published. All six must be published before enabling the website.');
  const site=ownerPublicWebsiteDestination(state);
  const controls=make(summary,'div',undefined,'row');
  if(site){
   const open=make(controls,'a','Go to website','action');
   open.href=site.href;open.target='_blank';open.rel='noopener noreferrer';
   open.setAttribute('aria-label','Go to website (opens in a new tab)');
  }else{
   const unavailable=make(controls,'button','Go to website','quiet');unavailable.type='button';unavailable.disabled=true;
  }
  const toggle=blocks(controls,state.enabled?'Disable public website':'Enable public website',()=>void request(state.enabled?'disable':'enable'));
  if(site?.legacy)make(summary,'p','Opens Dawn’s current public website. The editable website above is not active yet.','muted');
  else if(!site)make(summary,'p','Publish and enable the website before opening its public link.','muted');
  toggle.disabled=!state.enabled&&published.length<6;
  const tabs=make(body,'nav',undefined,'public-site-settings-tabs');tabs.setAttribute('aria-label','Website pages');
  for(const p of publicSitePages){
   const b=blocks(tabs,label(p),()=>{if(!busy){page=p;status.textContent='';draw();}});
   if(p===page)b.setAttribute('aria-current','page');
  }
  const d=state.draft?.[page]??{title:label(page),content:'',preset:'sage',sections:[]}, live=state.published?.[page];
  const card=make(body,'section',undefined,'public-site-settings-card');
  make(card,'h3',label(page)+' draft');
  make(card,'p',live?'This page has a published version. Only Publish changes it.':'This page has not been published.');
  const form=make(card,'form');
  const field=(parent,name,tag,value,limit)=>{
   const n=make(make(parent,'label',name),tag);n.value=value??'';n.maxLength=limit;if(tag==='textarea')n.rows=4;return n;
  };
  const title=field(form,'Page title','input',d.title,100);title.required=true;
  const content=field(form,'Page text','textarea',d.content,2000);
  const preset=make(make(form,'label','Color preset'),'select');
  for(const p of publicSitePresets)make(preset,'option',label(p)).value=p;
  preset.value=d.preset;
  const fields=Object.fromEntries(publicSiteSections[page].map(key=>{
   const saved=(Array.isArray(d.sections)?d.sections:[]).find(s=>s?.key===key);
   const group=make(form,'fieldset',undefined,'public-site-settings-group');
   make(group,'legend',label(key)+' section');
   const heading=field(group,'Heading (optional)','input',saved?.heading,100);
   const icon=pick(group,'Icon (optional)',[['','Default icon'],...publicSiteIcons.map(key=>[key,label(key)])],saved?.icon);
   const text=field(group,'Text (leave blank to hide this section)','textarea',saved?.text,1000);
   return [key,{text,heading,icon}];
  }));
  const designed=make(form,'fieldset',undefined,'public-site-settings-group');
  make(designed,'legend','Page design and navigation');
  const design=Object.create(null),stored=d.design??{};
  for(const [key,caption] of [['eyebrow','Text above the headline'],['navigation_label','Navigation label'],
   ['primary_label','Main button label'],['secondary_label','Second button label'],['artwork_caption','Artwork caption']]){
   design[key]=field(designed,caption+' (optional)','input',stored[key],designLimits[key]);
   if(key==='primary_label'||key==='secondary_label'){
    const route=key.replace('_label','_page');
    design[route]=pick(designed,key==='primary_label'?'Main button target':'Second button target',
     [['','No button'],...publicSitePages.map(p=>[p,label(p)])],stored[route]);
   }
  }
  design.artwork=pick(designed,'Illustration',[['','Template default'],['dawn','Dawn illustration'],['none','None']],stored.artwork);
  if(page==='home'){
   make(designed,'h4','Across the website');
   design.brand_mark=field(designed,'Short brand mark (optional)','input',stored.brand_mark,designLimits.brand_mark);
   design.footer_text=field(designed,'Footer text (optional)','input',stored.footer_text,designLimits.footer_text);
  }
  // File selection creates an in-browser draft only. Nothing is sent until Save draft.
  const photos=Object.create(null);let converting=0;
  media('hero_image','Hero photo');
  if(page==='home')media('logo_image','School logo');
  function media(key,caption){
   const group=make(form,'fieldset',undefined,'public-site-settings-group');
   make(group,'legend',caption+' (optional)');
   make(group,'p','Use a photo your school can publish. JPEG, PNG or WebP up to 8 MB. Save the draft to keep your changes.','muted');
   const file=make(make(group,'label','Choose '+caption.toLowerCase()),'input');file.type='file';file.accept='image/jpeg,image/png,image/webp';
   const alt=field(group,'Image description (alt text)','input',stored[key]?.alt,140);
   const controls=make(group,'div',undefined,'public-site-settings-actions');
   const feedback=make(group,'p','');feedback.setAttribute('role','status');
   let bytes=jpeg(stored[key]?.jpeg_base64,images[key].maximum)?stored[key].jpeg_base64:'';
   let revision=0;
   photos[key]=()=>bytes?{jpeg_base64:bytes,alt:alt.value}:null;
   const clear=blocks(controls,'Clear '+caption.toLowerCase(),()=>{
    if(!active()||busy)return;
    revision++;bytes='';file.value='';alt.value='';refresh();
    feedback.textContent='Removed from this draft. Save the draft to keep this change.';dirty();
   });
   const image=make(group,'img',undefined,'public-site-settings-image');
   function refresh(){
    alt.required=Boolean(bytes);alt.disabled=!bytes;clear.disabled=!bytes&&!file.value;
    image.hidden=!bytes;
    if(bytes){image.src='data:image/jpeg;base64,'+bytes;image.alt=alt.value;}
    else{image.removeAttribute('src');image.alt='';}
   }
   alt.addEventListener('input',refresh);
   file.addEventListener('change',async()=>{
    if(!active()||busy)return;
    const input=file.files?.[0];if(!input)return;
    const selected=++revision;converting++;dirty();refresh();
    feedback.textContent='Preparing a smaller JPEG…';
    try{
     const value=await encodePublicSitePhoto(input,key,{createCanvas:()=>doc.createElement('canvas')});
     if(!active()||revision!==selected)return;
     bytes=value;feedback.textContent='Image ready in this editor. Add a short description, then save the draft.';
    }catch{
     if(active()&&revision===selected)feedback.textContent='Could not prepare this image. Choose a smaller JPEG, PNG or WebP.';
    }finally{
     converting--;
     if(active()){if(revision===selected)file.value='';refresh();dirty();}
    }
   });
   refresh();
  }
  function pick(parent,caption,choices,value){
   const select=make(make(parent,'label',caption),'select');
   for(const [key,text] of choices)make(select,'option',text).value=key;
   select.value=choices.some(([key])=>key===value)?value:choices[0][0];
   return select;
  }
  const read=()=>publicSitePageInput(page,{title:title.value,content:content.value,preset:preset.value,
   sections:Object.fromEntries(Object.entries(fields).map(([key,row])=>[key,Object.fromEntries(Object.entries(row).map(([name,input])=>[name,input.value]))])),
   design:{...Object.fromEntries(Object.entries(design).map(([key,input])=>[key,input.value])),
    ...Object.fromEntries(Object.entries(photos).map(([key,get])=>[key,get()]).filter(([,value])=>value))}});
  const savedInput=publicSitePageInput(page,{...d,sections:Object.fromEntries((Array.isArray(d.sections)?d.sections:[]).filter(x=>x?.key).map(x=>[x.key,x]))});
  const actions=make(form,'div',undefined,'public-site-settings-actions');
  const submit=make(actions,'button','Save draft','action');submit.type='submit';
  let publish;
  const preview=make(card,'section',undefined,'public-site-settings-preview');preview.hidden=true;
  let previewRun=0;
  const previewButton=blocks(actions,'Preview draft',async()=>{
   if(busy||converting||!active())return;
   const values=read(),site=publicSiteDraftPreview(state,page,values,schoolName);
   if(!site){status.textContent='Check the page title, plain text, button destinations and image descriptions.';return;}
   const attempt=++previewRun;
   preview.replaceChildren();preview.hidden=false;
   make(preview,'p','Draft preview (not public). Links and forms are inactive.','public-site-settings-preview-label');
   const canvas=make(preview,'div',undefined,'public-site-settings-preview-canvas');
   make(canvas,'p','Loading template…');
   try{
    const render=previewRenderer??(await import('./school-public-site.mjs?v=dawn-design-1')).renderPublicSchoolSite;
    if(!active()||previewRun!==attempt)return;
    const savedTitle=doc.title;
    // Preview is a renderer call only. It never calls the loader, forms, or analytics.
    try{render(canvas,site,{preview:true});}finally{if(doc.title!==savedTitle)doc.title=savedTitle;}
    for(const link of (canvas.querySelectorAll?.('a, area')??[]))link.removeAttribute('href');
    for(const form of (canvas.querySelectorAll?.('form')??[]))form.remove();
    for(const node of (canvas.querySelectorAll?.('[data-analytics-section]')??[]))node.removeAttribute('data-analytics-section');
    preview.tabIndex=-1;preview.focus?.();
   }catch{if(active()&&previewRun===attempt){canvas.replaceChildren();make(canvas,'p','Could not load the public template preview. Try again.','note warn');}}
  });
  publish=blocks(actions,'Publish saved '+label(page)+' page',()=>{
   if(busy||publish.disabled)return;
   const confirm=make(card,'section',undefined,'public-site-settings-confirm');
   publish.disabled=true;
   make(confirm,'p','Publish this saved page now? Other pages will not change.');
   blocks(confirm,'Cancel',()=>{confirm.remove();publish.disabled=false;});
   blocks(confirm,'Publish page',()=>void request('publish',{p_page:page}));
  });
  const dirty=()=>{
   const data=read();
   publish.disabled=converting>0||!data||JSON.stringify(data)!==JSON.stringify(savedInput);
   previewButton.disabled=converting>0;
   submit.disabled=converting>0;
  };
  dirty();
  form.addEventListener('input',dirty);form.addEventListener('change',dirty);
  form.addEventListener('submit',e=>{
   e.preventDefault();if(busy||converting||!active())return;
   const values=read();if(!values){status.textContent='Check the page title, plain text, button destinations and image descriptions.';return;}
   void request('save',{p_page:page,p_input:values});
  });
 }
 try{
  state=await call({p_action:'read'});if(!current())return;
  draw();status.textContent='';
 }catch{if(current())status.textContent='Could not load public website settings.';}
}
