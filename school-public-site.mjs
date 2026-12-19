const host='https://rjtqpzdybheyvbobelml.supabase.co';
const pages=Object.freeze({
 home:{label:'Home',sections:{welcome:'Welcome',highlights:'School highlights'}},
 about:{label:'About',sections:{mission:'Our mission',values:'Our values'}},
 branches:{label:'Branches',sections:{overview:'Our branches',visits:'Planning a visit'}},
 admissions:{label:'Admissions',sections:{steps:'Admissions steps',requirements:'Requirements'}},
 jobs:{label:'Jobs',sections:{working_here:'Working here',application_process:'Application process'}},
 contact:{label:'Contact',sections:{enquiries:'Enquiries',visiting:'Visiting the school'}}
});
const presets=new Set(['sage','navy','indigo','stone']);
const slugValid=slug=>typeof slug==='string'&&slug.length<=80&&slug===slug.trim()&&/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug);
const pageValid=page=>typeof page==='string'&&Object.hasOwn(pages,page);

export function parsePublicSitePath(path){
 if(typeof path!=='string'||path.length>110)return null;
 const match=/^\/school\/([a-z0-9-]+)(?:\/([a-z]+))?\/?$/.exec(path);
 if(!match||match[0]!==path||!slugValid(match[1]))return null;
 const page=match[2]??'home';
 return pageValid(page)?{slug:match[1],page}:null;
}
export function publicSiteHref(slug,page='home'){
 return slugValid(slug)&&pageValid(page)?'/school/'+slug+(page==='home'?'':'/'+page):null;
}
const bounded=(x,n,required=false)=>typeof x==='string'&&x.length<=n*2&&[...x].length<=n&&(!required||x.trim().length>0);
const designKeys={eyebrow:80,navigation_label:32,primary_label:45,secondary_label:45,artwork_caption:140,brand_mark:16,footer_text:160};
const safeIcons=new Set(['book','compass','people','building','calendar','briefcase','mail']);
const plain=(value,max)=>bounded(value,max)&&!/[\x00-\x1f\x7f<>]/.test(value);
const object=value=>value&&typeof value==='object'&&!Array.isArray(value);
const draftOwn=(value,key)=>Object.hasOwn(value,key);
function checkedImage(value,cap){
 if(!object(value)||typeof value.jpeg_base64!=='string'||value.jpeg_base64.length>cap||!/^\/9j\/[A-Za-z0-9+/]*={0,2}$/.test(value.jpeg_base64)||
  value.jpeg_base64.length%4!==0||!plain(value.alt,140))return null;
 try{
  const tail=atob(value.jpeg_base64.slice(-12));
  if(tail.charCodeAt(tail.length-2)!==255||tail.charCodeAt(tail.length-1)!==217)return null;
 }catch{return null;}
 return {jpeg_base64:value.jpeg_base64,alt:value.alt};
}
function safeDesign(value,brandOnly=false){
 if(!object(value))return null;
 const output={};
 for(const [key,max] of Object.entries(designKeys))
  if((!brandOnly||key==='brand_mark'||key==='footer_text')&&draftOwn(value,key)&&plain(value[key],max))output[key]=value[key];
 if(!brandOnly){
  for(const key of ['primary_page','secondary_page'])if(draftOwn(value,key)&&pageValid(value[key]))output[key]=value[key];
  if(draftOwn(value,'artwork')&&['dawn','none'].includes(value.artwork))output.artwork=value.artwork;
  const hero=checkedImage(value.hero_image,180000);if(hero)output.hero_image=hero;
 }
 const logo=checkedImage(value.logo_image,48000);if(logo)output.logo_image=logo;
 return output;
}
function safeNav(value){
 if(!object(value))return null;
 return Object.fromEntries(Object.keys(pages).filter(key=>draftOwn(value,key)&&plain(value[key],32)).map(key=>[key,value[key]]));
}
export function validatePublicSitePage(value,route){
 if(!route||!publicSiteHref(route.slug,route.page)||!value||Array.isArray(value)||typeof value!=='object')return null;
 const {slug,school_name,page,title,content,preset,sections,published_at}=value;
 if(slug!==route.slug||page!==route.page||!bounded(school_name,500,true)||!bounded(title,100,true)||!bounded(content,2000)
  ||!presets.has(preset)||!bounded(published_at,70,true)||!Number.isFinite(Date.parse(published_at))||!Array.isArray(sections))return null;
 const allowed=Object.keys(pages[page].sections);
 if(sections.length>allowed.length)return null;
 const seen=new Map();
 for(const section of sections){
  if(!section||!allowed.includes(section.key)||seen.has(section.key)||!bounded(section.text,1000))return null;
  const heading=plain(section.heading,100)?section.heading:null;
  if(!section.text.trim()&&!heading?.trim())return null;
  const item={key:section.key,text:section.text};
  if(draftOwn(section,'heading')&&heading!==null)item.heading=heading;
  if(draftOwn(section,'icon')&&(section.icon===''||safeIcons.has(section.icon)))item.icon=section.icon;
  seen.set(item.key,item);
 }
 const result={slug,school_name,page,title,content,preset,sections:allowed.filter(key=>seen.has(key)).map(key=>seen.get(key)),published_at};
 for(const [key,normal] of [['design',safeDesign(value.design)],['navigation',safeNav(value.navigation)],['branding',safeDesign(value.branding,true)]])
  if(normal!==null&&draftOwn(value,key))result[key]=normal;
 return result;
}

export async function fetchPublicSitePage(route,{config,fetchFn=globalThis.fetch,signal}={}){
 if(!route||!publicSiteHref(route.slug,route.page)||config?.url!==host||!/^sb_publishable_[A-Za-z0-9_-]{1,120}$/.test(config.key||'')||typeof fetchFn!=='function')return null;
 try{
  const response=await fetchFn(host+'/rest/v1/rpc/schools_public_site_page',{
   method:'POST',credentials:'omit',cache:'no-store',redirect:'error',referrerPolicy:'no-referrer',
   headers:{apikey:config.key,'Content-Type':'application/json',Accept:'application/json'},
   body:JSON.stringify({p_slug:route.slug,p_page:route.page}),signal
  });
  if(!response.ok)return null;
  return validatePublicSitePage(await response.json(),route);
 }catch{return null;}
}
const add=(parent,tag,{text,cls,attrs}={})=>{
 const node=parent.ownerDocument.createElement(tag);
 if(text!==undefined)node.textContent=text;
 if(cls)node.className=cls;
 for(const [key,value] of Object.entries(attrs??{}))node.setAttribute(key,value);
 parent.append(node);return node;
};
const fallbackNav=Object.fromEntries(Object.entries(pages).map(([id,data])=>[id,data.label]));
const iconPaths={
 book:'M3 5h6c2 0 3 1 3 3v12c0-2-1-3-3-3H3zm18 0h-6c-2 0-3 1-3 3v12c0-2 1-3 3-3h6z',
 compass:'M12 3a9 9 0 1 0 0 18 9 9 0 1 0 0-18m4 5-2 6-6 2 2-6z',
 people:'M8 3a3 3 0 1 0 0 6 3 3 0 0 0 0-6m8 1a3 3 0 0 1 0 6M2 20v-2a5 5 0 0 1 5-5h2a5 5 0 0 1 5 5v2m3-7a5 5 0 0 1 5 5v2',
 building:'M3 21h18M5 21V8l7-5 7 5v13m-9 0v-5h4v5M9 10h.01M15 10h.01',
 calendar:'M4 5h16v16H4zm0 5h16M8 3v4m8-4v4',
 briefcase:'M3 7h18v13H3zm5 0V4h8v3m-13 6h18m-11-2h4v4h-4z',
 mail:'M3 5h18v14H3zm0 1 9 7 9-7',
 arrow:'M5 12h14m-5-5 5 5-5 5',
 menu:'M4 6h16M4 12h16M4 18h16'
};
const artworkHref='/school-public-site-artwork.svg';
export const publicSiteStyleHref='/school-public-site.css?v=dawn-design-1';
function icon(parent,key){
 if(!Object.hasOwn(iconPaths,key))return;
 const doc=parent.ownerDocument,svg=doc.createElementNS('http://www.w3.org/2000/svg','svg');
 for(const [key,value] of Object.entries({viewBox:'0 0 24 24',fill:'none',stroke:'currentColor','stroke-width':'1.65','stroke-linecap':'round','stroke-linejoin':'round','aria-hidden':'true',focusable:'false',class:'public-icon'}))svg.setAttribute(key,value);
 const path=doc.createElementNS('http://www.w3.org/2000/svg','path');path.setAttribute('d',iconPaths[key]);svg.append(path);parent.append(svg);
}
const identity=(parent,label,image)=>{
 const mark=add(parent,'span',{cls:'public-brand-mark',attrs:image?{}:{'aria-hidden':'true'}});
 if(image)add(mark,'img',{attrs:{src:'data:image/jpeg;base64,'+image.jpeg_base64,alt:image.alt}});
 else mark.textContent=label;
};
function link(parent,href,text,attrs={},preview=false){
 return add(parent,preview||!href?'span':'a',{text,attrs:preview||!href?attrs:{...attrs,href}});
}
function ensurePreviewStyle(doc){
 if(!doc?.head||doc.querySelector('link[data-public-dawn-design],link[href*="school-public-site.css"]'))return;
 add(doc.head,'link',{attrs:{rel:'stylesheet',href:publicSiteStyleHref,'data-public-dawn-design':''}});
}
export function renderPublicSchoolSite(root,payload,{preview=false}={}){
 if(preview)ensurePreviewStyle(root.ownerDocument);
 const route=payload&&{slug:payload.slug,page:payload.page};
 const source=preview&&payload?{...payload,published_at:payload.published_at||'2000-01-01T00:00:00Z'}:payload;
 const site=validatePublicSitePage(source,route);
 root.replaceChildren();
 if(!site){
  const main=add(root,'main',{cls:'public-unavailable',attrs:preview?{}:{id:'public-main',tabindex:'-1'}});
  add(main,'h1',{text:preview?'Preview not available':'School website unavailable'});
  add(main,'p',{text:preview?'Check this page’s content and try again.':'This page is not available. Check the address or try again later.'});
  if(!preview)root.ownerDocument.title='School website unavailable';
  return main;
 }
 if(!preview)root.ownerDocument.title=site.title+' | '+site.school_name;
 const design=site.design??{},brand={...design,...site.branding};
 const navModel=site.navigation??{...fallbackNav,...(draftOwn(design,'navigation_label')?{[site.page]:design.navigation_label}:{})};
 const allowed=target=>pageValid(target)&&(target===site.page||(Object.hasOwn(navModel,target)&&navModel[target].trim()!==''));
 const href=target=>allowed(target)?publicSiteHref(site.slug,target):null;
 const nav=(parent,items=Object.keys(pages))=>{
  for(const key of items)if(Object.hasOwn(navModel,key)&&navModel[key].trim()){
   const attrs=key===site.page?{'aria-current':'page'}:{};
   link(parent,publicSiteHref(site.slug,key),navModel[key],attrs,preview);
  }
 };
 const addBrand=(parent,footer=false)=>{
  const mark=draftOwn(brand,'brand_mark')?brand.brand_mark:[...site.school_name][0]?.toUpperCase()??'S';
  const node=link(parent,href('home'),'',{class:footer?'public-brand public-brand-footer':'public-brand'},preview);
  if(mark||brand.logo_image)identity(node,mark,brand.logo_image);
  add(node,'span',{text:site.school_name});return node;
 };
 const body=add(root,'div',{cls:'public-school theme-'+site.preset+(preview?' public-preview':'')});
 if(!preview)link(body,'#public-main','Skip to content',{class:'public-skip'});
 const mast=add(body,'header',{cls:'public-mast'});
 const row=add(mast,'div',{cls:'public-wrap public-header'});
 addBrand(row);
 nav(add(row,'nav',{cls:'public-nav',attrs:{'aria-label':'Main navigation'}}));
 const mobile=add(row,'details',{cls:'public-menu'});
 const summary=add(mobile,'summary',{text:'Menu'});icon(summary,'menu');
 nav(add(mobile,'nav',{attrs:{'aria-label':'Mobile navigation'}}));
 const main=add(body,'main',{attrs:preview?{}:{id:'public-main',tabindex:'-1'}});
 const home=site.page==='home';
 const art=design.hero_image?'photo':design.artwork??(home?'dawn':'icon');
 const hero=add(main,'section',{cls:'public-hero '+(home?'is-home':'is-interior')});
 const frame=add(hero,'div',{cls:'public-wrap public-hero-grid'+(art==='none'?' without-art':'')});
 const copy=add(frame,'div',{cls:'public-hero-copy'});
 if(!home){
  const crumbs=add(copy,'div',{cls:'public-breadcrumb',attrs:{'aria-label':'Breadcrumb'}});
  link(crumbs,href('home'),navModel.home||'Home',{},preview);add(crumbs,'span',{text:'›',attrs:{'aria-hidden':'true'}});
  add(crumbs,'span',{text:navModel[site.page]||pages[site.page].label,attrs:{'aria-current':'page'}});
 }
 const eyebrow=design.eyebrow??(home?site.school_name:pages[site.page].label);
 if(eyebrow)add(copy,'p',{text:eyebrow,cls:'public-kicker public-hero-kicker'});
 add(copy,'h1',{text:site.title});
 if(site.content)add(copy,'p',{text:site.content,cls:'public-intro'});
 const buttons=[];
 for(const [start,cls] of [['primary','is-primary'],['secondary','is-secondary']]){
  const label=design[start+'_label'],page=design[start+'_page'];
  if(label?.trim()&&page&&href(page))buttons.push({label,page,cls});
 }
 if(buttons.length){
  const actions=add(copy,'div',{cls:'public-actions'});
  for(const {label,page,cls} of buttons){
   const target=link(actions,href(page),label,{class:'public-button '+cls},preview);icon(target,'arrow');
  }
 }
 if(art==='dawn'||art==='photo'){
  const figure=add(frame,'figure',{cls:'public-art '+(art==='photo'?'public-art-photo':'')});
  const src=art==='photo'?'data:image/jpeg;base64,'+design.hero_image.jpeg_base64:artworkHref;
  add(figure,'img',{attrs:{src,alt:art==='photo'?design.hero_image.alt:'',decoding:'async'}});
  const caption=design.artwork_caption??(art==='dawn'?'Illustration · science and discovery':'');
  if(caption)add(figure,'figcaption',{text:caption});
 }else if(art==='icon')icon(add(frame,'div',{cls:'public-interior-art',attrs:{'aria-hidden':'true'}}),
  ({about:'book',branches:'compass',admissions:'calendar',jobs:'briefcase',contact:'mail'})[site.page]);
 if(site.sections.length){
  const sections=add(main,'section',{cls:'public-sections'});
  const wrapper=add(sections,'div',{cls:'public-wrap'});
  add(wrapper,'p',{text:home?'EXPLORE':'INFORMATION',cls:'public-kicker'});
  add(wrapper,'h2',{text:home?'Explore '+site.school_name:pages[site.page].label});
  const container=add(wrapper,'div',{cls:'public-section-grid'});
  const defaults={welcome:'book',highlights:'people',mission:'compass',values:'people',overview:'building',visits:'compass',
   steps:'calendar',requirements:'book',working_here:'briefcase',application_process:'book',enquiries:'mail',visiting:'compass'};
  for(const section of site.sections){
   const card=add(container,'section',{cls:'public-section',attrs:{'data-analytics-section':section.key}});
   const heading=section.heading??pages[site.page].sections[section.key],which=section.icon??defaults[section.key];
   if(which)icon(add(card,'div',{cls:'public-card-icon',attrs:{'aria-hidden':'true'}}),which);
   if(heading)add(card,'h3',{text:heading});
   if(section.text)add(card,'p',{text:section.text});
  }
 }
 if(site.page==='admissions'||site.page==='jobs'){
  const notice=add(main,'div',{cls:'public-wrap public-intake'});
  icon(add(notice,'div',{cls:'public-card-icon'}),site.page==='admissions'?'calendar':'briefcase');
  const message=add(notice,'div');
  add(message,'h2',{text:site.page==='admissions'?'Admissions information':'Careers information'});
  add(message,'p',{text:'Online applications aren’t available through this page.'});
  if(href('contact'))link(notice,href('contact'),'See school contact information',{class:'public-button is-outline'},preview);
 }
 const footer=add(body,'footer',{cls:'public-footer'});
 const foot=add(footer,'div',{cls:'public-wrap public-footer-row'});
 addBrand(foot,true);nav(add(foot,'nav',{attrs:{'aria-label':'Footer links'}}),['branches','admissions','jobs','contact']);
 if(brand.footer_text?.trim()||!draftOwn(brand,'footer_text'))add(footer,'div',{cls:'public-wrap public-footer-end',text:brand.footer_text??site.school_name});
 return body;
}

export async function mountPublicSchoolSite(root,{path,config,fetchFn,signal=globalThis.AbortSignal?.timeout?.(8000)}={}){
 const route=parsePublicSitePath(path);
 const page=await fetchPublicSitePage(route,{config,fetchFn,signal});
 const surface=renderPublicSchoolSite(root,page);
 if(page&&config?.websiteAnalyticsEnabled!==false){
  const {mountPublicSiteInsights}=await import('./school-public-site-insights.mjs?v=1');
  mountPublicSiteInsights(surface,{slug:page.slug,page:page.page,
   send:payload=>(fetchFn??globalThis.fetch)(host+'/rest/v1/rpc/schools_record_public_site_event',{
    method:'POST',credentials:'omit',cache:'no-store',redirect:'error',keepalive:true,
    headers:{apikey:config.key,'content-type':'application/json'},body:JSON.stringify(payload)
   })
  });
 }
}
const root=globalThis.document?.getElementById('public-school-site');
if(root) await mountPublicSchoolSite(root,{path:location.pathname,config:globalThis.SCHOOLS_PILOT});
