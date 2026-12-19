import test from 'node:test';import assert from 'node:assert/strict';
import {publicSitePages,publicSitePageInput} from '../school-public-site-settings.mjs';
test('owner page editor sends only safe, fixed section fields',()=>{
 assert.deepEqual(publicSitePages,['home','about','branches','admissions','jobs','contact']);
 const model={title:' About ',content:'First\nsecond',preset:'navy',sections:{values:'Kindness',mission:'Learning',injected:'secret'}};
 assert.deepEqual(publicSitePageInput('about',model),{title:'About',content:'First\nsecond',preset:'navy',sections:[{key:'mission',text:'Learning'},{key:'values',text:'Kindness'}]});
 assert.equal(publicSitePageInput('arbitrary',model),null);
 assert.equal(publicSitePageInput('about',{...model,content:'<img src=x>'}),null);
 assert.equal(publicSitePageInput('about',{...model,preset:'css(foo)'}),null);
});
