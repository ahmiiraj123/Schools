import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {parsePublicSitePath,validatePublicSitePage,fetchPublicSitePage,publicSiteHref} from '../school-public-site.mjs';
const config={url:'https://rjtqpzdybheyvbobelml.supabase.co',key:'sb_publishable_fixture'};
const route={slug:'sample-academy',page:'home'};
const valid={...route,school_name:'Sample Academy',title:'Welcome',content:'Literal <script> text',preset:'sage',published_at:'2026-12-19T12:00:00Z',
 sections:[{key:'welcome',text:'Hello'},{key:'highlights',text:'Good work'}]};
test('only the frozen school path and six pages are recognized',()=>{
 assert.deepEqual(parsePublicSitePath('/school/sample-academy'),route);
 assert.deepEqual(parsePublicSitePath('/school/sample-academy/home/'),route);
 assert.equal(publicSiteHref(route.slug,route.page),'/school/sample-academy');
 for(const page of ['about','branches','admissions','jobs','contact']){
  assert.deepEqual(parsePublicSitePath('/school/sample-academy/'+page),{slug:route.slug,page});
  assert.equal(publicSiteHref(route.slug,page),'/school/sample-academy/'+page);
 }
 for(const bad of ['/school-public-site.html','/dawn-science-school.html','/school','/school//home','/school/Sample','/school/abc//','/school/abc/../home','/school/abc/other','/school/%61bc/home','/school/abc/home/extra','/school/abc-','/school/abc--school','/SCHOOL/sample-academy','/school/sample-academy?other=1'])assert.equal(parsePublicSitePath(bad),null,bad);
});
test('accept exact scope and fixed section/preset values; never trust unexpected fields',()=>{
 assert.deepEqual(validatePublicSitePage({...valid,account_id:'private'},route),valid);
 assert.equal(validatePublicSitePage({...valid,slug:'other-school'},route),null);
 assert.equal(validatePublicSitePage({...valid,page:'jobs'},route),null);
 assert.equal(validatePublicSitePage({...valid,preset:'url(https://evil.example)'},route),null);
 assert.equal(validatePublicSitePage({...valid,sections:[{key:'not_approved',text:'bad'}]},route),null);
 assert.equal(validatePublicSitePage({...valid,sections:[valid.sections[0],valid.sections[0]]},route),null);
 assert.equal(validatePublicSitePage({...valid,sections:[]},route).sections.length,0);
 assert.equal(validatePublicSitePage(null,route),null);
});
test('published lookup performs exactly one anonymous scoped request and fails closed',async()=>{
 const seen=[];
 const load=async (url,opts)=>{seen.push([url,opts]);return {ok:true,json:async()=>valid};};
 assert.deepEqual(await fetchPublicSitePage(route,{config,fetchFn:load}),valid);
 assert.equal(seen[0][0],config.url+'/rest/v1/rpc/schools_public_site_page');
 assert.equal(seen[0][1].method,'POST');
 assert.equal(seen[0][1].credentials,'omit');
 assert.equal(seen[0][1].cache,'no-store');
 assert.equal(seen[0][1].headers.apikey,config.key);
 assert.equal(seen[0][1].headers.Authorization,undefined);
 assert.deepEqual(JSON.parse(seen[0][1].body),{p_slug:route.slug,p_page:route.page});
 assert.equal(await fetchPublicSitePage(null,{config,fetchFn:load}),null);
 assert.equal(seen.length,1);
 assert.equal(await fetchPublicSitePage(route,{config,fetchFn:async()=>({ok:true,json:async()=>null})}),null);
 assert.equal(await fetchPublicSitePage(route,{config,fetchFn:async()=>{throw Error('sensitive upstream error');}}),null);
 assert.equal(await fetchPublicSitePage(route,{config:{...config,url:'https://external.example'},fetchFn:load}),null);
 assert.equal(seen.length,1);
});
test('routes are isolated and direct rendered assets are absolute',()=>{
 const redirects=readFileSync(new URL('../_redirects',import.meta.url),'utf8');
 assert.match(redirects,/^\/school\/\*\s+\/school-public-site(?:\.html)?\s+200$/m);
 assert.doesNotMatch(redirects,/^\/\*\s/m);
 const html=readFileSync(new URL('../school-public-site.html',import.meta.url),'utf8');
 assert.match(html,/href="\/school-public-site\.css\?/);
 assert.match(html,/src="\/school-public-site\.mjs\?/);
 assert.match(html,/src="\/school-config\.js"/);
});
test('extended safe design is preserved; intentionally blank detail and heading-only sections are allowed',()=>{
 const photo={jpeg_base64:'/9j/2Q==',alt:'Owned logo'};
 const out=validatePublicSitePage({...valid,design:{eyebrow:'',primary_label:'Explore',primary_page:'about',
  secondary_page:'https://example.test/',artwork:'dawn',artwork_caption:'Illustration',brand_mark:'SA',footer_text:'School footer',
  logo_image:photo,hero_image:{jpeg_base64:'PHN2Zy8+',alt:'unsafe'}},
  branding:{logo_image:photo,footer_text:'Home footer'},
  navigation:{home:'Start',about:'School story',extra:'unpublished'},
  sections:[{key:'welcome',text:'',heading:'Welcome',icon:'book'},{key:'highlights',text:'News',heading:'',icon:''}]},route);
 assert.deepEqual(out.design,{eyebrow:'',primary_label:'Explore',primary_page:'about',artwork:'dawn',artwork_caption:'Illustration',brand_mark:'SA',footer_text:'School footer',logo_image:photo});
 assert.deepEqual(out.branding,{footer_text:'Home footer',logo_image:photo});
 assert.deepEqual(out.navigation,{home:'Start',about:'School story'});
 assert.deepEqual(out.sections,[{key:'welcome',text:'',heading:'Welcome',icon:'book'},{key:'highlights',text:'News',heading:'',icon:''}]);
});
