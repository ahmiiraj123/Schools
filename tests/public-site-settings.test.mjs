import test from 'node:test';import assert from 'node:assert/strict';
import {publicSitePages,publicSitePageInput,publicSiteDraftPreview,encodePublicSitePhoto,mountPublicSiteSettings} from '../school-public-site-settings.mjs';
test('owner page editor sends only safe, fixed section fields',()=>{
 assert.deepEqual(publicSitePages,['home','about','branches','admissions','jobs','contact']);
 const model={title:' About ',content:'First\nsecond',preset:'navy',sections:{values:'Kindness',mission:'Learning',injected:'secret'}};
 assert.deepEqual(publicSitePageInput('about',model),{title:'About',content:'First\nsecond',preset:'navy',sections:[{key:'mission',text:'Learning'},{key:'values',text:'Kindness'}]});
 assert.equal(publicSitePageInput('arbitrary',model),null);
 assert.equal(publicSitePageInput('about',{...model,content:'<img src=x>'}),null);
 assert.equal(publicSitePageInput('about',{...model,preset:'css(foo)'}),null);
});

const basic={title:'Title',content:'',preset:'sage'};
test('per-page safe design builds plain one-line editable values and optional section metadata',()=>{
 const input=publicSitePageInput('home',{...basic,sections:{welcome:{text:' Welcome ',heading:' Our school ',icon:'compass'},highlights:{heading:'Hidden'}},design:{
  eyebrow:'  Our campus ',navigation_label:'School home',primary_label:'Apply',primary_page:'admissions',secondary_label:'About',secondary_page:'about',
  artwork:'dawn',artwork_caption:'Campus illustration',brand_mark:'AWS',footer_text:'Contact our offices',additional:'not returned'
 }});
 assert.deepEqual(input.design,{eyebrow:'Our campus',navigation_label:'School home',primary_label:'Apply',primary_page:'admissions',secondary_label:'About',
  secondary_page:'about',artwork:'dawn',artwork_caption:'Campus illustration',brand_mark:'AWS',footer_text:'Contact our offices'});
 assert.deepEqual(input.sections,[{key:'welcome',text:'Welcome',heading:'Our school',icon:'compass'}]);
 for(const design of [
  {eyebrow:'<img src=x>'},{navigation_label:'Two\nlines'},{eyebrow:'x'.repeat(81)},
  {primary_label:'Apply',primary_page:'https://example.invalid'}, {primary_page:'jobs'},
  {secondary_label:'Missing target'},{artwork:'https://example.invalid'}
 ])assert.equal(publicSitePageInput('home',{...basic,design}),null);
 assert.equal(publicSitePageInput('about',{...basic,sections:{mission:{text:'Mission',icon:'script'}}}),null);
 assert.equal(publicSitePageInput('about',{...basic,design:{brand_mark:'Logo'}}),null);
});
const jpg='/9j/2Q==';
test('optional site images use only bounded JPEG values with alt text',()=>{
 const photo={jpeg_base64:jpg,alt:' School frontage '};
 assert.deepEqual(publicSitePageInput('home',{...basic,design:{hero_image:photo,logo_image:photo}}).design,{
  hero_image:{jpeg_base64:jpg,alt:'School frontage'},logo_image:{jpeg_base64:jpg,alt:'School frontage'}
 });
 assert.equal(publicSitePageInput('jobs',{...basic,design:{logo_image:photo}}),null);
 for(const hero_image of [{jpeg_base64:'https://example.invalid/img.jpg',alt:'Image'},{jpeg_base64:jpg,alt:''},{jpeg_base64:jpg,alt:'<script>'},
  {jpeg_base64:'/9j/'+'a'.repeat(180000),alt:'Too big'},{jpeg_base64:'data:image/jpeg;base64,'+jpg,alt:'Photo'}]){
  assert.equal(publicSitePageInput('home',{...basic,design:{hero_image}}),null);
 }
});
test('preview uses only sanitized drafts, Home branding and active unsaved page values',()=>{
 const state={slug:'dsc',draft:{home:{...basic,design:{brand_mark:'Dawn',footer_text:'Campus contact',logo_image:{jpeg_base64:jpg,alt:'Logo'}}},
  branches:{...basic,design:{navigation_label:'Campuses'}}},published:{home:{...basic,design:{brand_mark:'Do not use'}}},secret:'hidden'};
 const values=publicSitePageInput('about',{...basic,design:{navigation_label:'Our School'}});
 const preview=publicSiteDraftPreview(state,'about',values,'Dawn Science School');
 assert.equal(preview.school_name,'Dawn Science School');
 assert.deepEqual(preview.navigation,{about:'Our School',branches:'Campuses'});
 assert.deepEqual(preview.branding,{brand_mark:'Dawn',footer_text:'Campus contact',logo_image:{jpeg_base64:jpg,alt:'Logo'}});
 assert.equal(JSON.stringify(preview).includes('Do not use'),false);
 assert.equal(JSON.stringify(preview).includes('hidden'),false);
 assert.equal(publicSiteDraftPreview({...state,slug:'https://example.invalid'},'about',values,'Dawn'),null);
});
test('image conversion accepts selected image bytes, outputs generated JPEG only, and enforces size',async()=>{
 const file={type:'image/png',size:2000};
 let closed=0,white=0,draws=0,drawn=[];
 const decoded={width:1200,height:1000,close(){closed++;}};
 const canvas={
  getContext:()=>({fillRect(){white++;},drawImage(){draws++;drawn=[canvas.width,canvas.height];}}),
  toDataURL:(type)=>'data:'+type+';base64,'+jpg
 };
 const deps={decode:async input=>{assert.equal(input,file);return decoded;},createCanvas:()=>canvas};
 assert.equal(await encodePublicSitePhoto(file,'logo_image',deps),jpg);
 assert.deepEqual(drawn,[320,267]);assert.equal(closed,1);assert.equal(draws,1);assert.equal(white,1);
 canvas.toDataURL=()=> 'data:image/png;base64,'+jpg;
 await assert.rejects(()=>encodePublicSitePhoto(file,'hero_image',deps));
 await assert.rejects(()=>encodePublicSitePhoto({...file,size:9*1024*1024},'hero_image',deps));
 await assert.rejects(()=>encodePublicSitePhoto({...file,type:'image/svg+xml'},'hero_image',deps));
});

class Element {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.handlers={};this.dataset={};this.textContent='';this.value='';}
 append(...nodes){for(const node of nodes){node.parentNode=this;this.nodes.push(node);}}
 replaceChildren(...nodes){this.nodes=[];this.append(...nodes);}
 setAttribute(key,value){this[key]=value;}
 removeAttribute(key){delete this[key];}
 remove(){if(this.parentNode)this.parentNode.nodes=this.parentNode.nodes.filter(x=>x!==this);}
 addEventListener(key,fn){this.handlers[key]=fn;}
 get tree(){return [this,...this.nodes.flatMap(node=>node.tree)];}
 querySelectorAll(q){
  if(q==='a, area')return this.tree.filter(x=>x.tag==='a'||x.tag==='area');
  if(q==='[data-analytics-section]')return this.tree.filter(x=>Object.hasOwn(x,'data-analytics-section'));
  return this.tree.filter(x=>x.tag===q);
 }
}
function editorDocument(){
 const doc={querySelector:()=>null,createElement:tag=>new Element(tag,doc),title:'Owner Workspace'};
 doc.head=doc.createElement('head');return doc;
}
test('editor preview shows the staged template but never saves or activates it; explicit Save is draft-only',async()=>{
 const doc=editorDocument(),root=doc.createElement('main');
 const state={enabled:false,slug:'dsc',revision:4,draft:{home:{...basic,sections:[]}},published:{}};
 const calls=[],previews=[];
 await mountPublicSiteSettings(root,{schoolName:'Test School',call:async input=>{calls.push(input);return state;},previewRenderer:(node,site,options)=>{
  previews.push({site,options});
  doc.title='Unsafe preview side effect';
  const link=doc.createElement('a'),form=doc.createElement('form'),section=doc.createElement('section');
  link.href='https://example.invalid/';form.action='/apply';section.setAttribute('data-analytics-section','hidden');
  node.replaceChildren(link,form,section);
 }});
 const button=name=>root.tree.find(x=>x.tag==='button'&&x.textContent===name);
 const setting=caption=>root.tree.find(x=>x.tag==='label'&&x.textContent===caption)?.nodes[0];
 setting('Page title').value='Only in this draft';
 setting('Navigation label (optional)').value='Campus';
 const form=root.tree.find(x=>x.tag==='form');
 form.handlers.input();
 assert.equal(button('Publish saved Home page').disabled,true);
 await button('Preview draft').handlers.click();
 assert.equal(calls.length,1);
 assert.equal(previews[0].site.title,'Only in this draft');
 assert.equal(previews[0].site.school_name,'Test School');
 assert.equal(previews[0].options.preview,true);
 const preview=root.tree.find(x=>x.className==='public-site-settings-preview-canvas');
 assert.equal(preview.querySelectorAll('a, area').every(x=>!x.href),true);
 assert.equal(preview.querySelectorAll('form').length,0);
 assert.equal(preview.querySelectorAll('[data-analytics-section]').length,0);
 assert.equal(doc.title,'Owner Workspace');
 assert.equal(root.tree.find(x=>x.tag==='a'&&x.textContent==='Go to website').href,'/dawn-science-school');
 assert.equal(button('Enable public website').disabled,true);
 form.handlers.submit({preventDefault(){}});
 await Promise.resolve();
 assert.deepEqual(calls.map(x=>x.p_action),['read','save']);
 assert.deepEqual(calls[1].p_input.design,{navigation_label:'Campus'});
 assert.equal(state.enabled,false);
});
