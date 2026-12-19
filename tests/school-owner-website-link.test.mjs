import {test} from 'node:test';
import assert from 'node:assert/strict';
import {ownerPublicWebsiteDestination} from '../school-public-site-settings.mjs';
test('enabled published schools get only their canonical school link',()=>{
 assert.deepEqual(ownerPublicWebsiteDestination({slug:'north-school',enabled:true,published:{home:{title:'Home'}}}),{href:'/school/north-school',legacy:false});
 for(const slug of ['../dsc','http://example.test','dsc?x=3','/',''])assert.equal(ownerPublicWebsiteDestination({slug,enabled:true,published:{home:{}}}),null);
});
test('unpublished schools are not linked, except the already-live Dawn legacy homepage',()=>{
 assert.equal(ownerPublicWebsiteDestination({slug:'north-school',enabled:false,published:{home:{}}}),null);
 assert.equal(ownerPublicWebsiteDestination({slug:'north-school',enabled:true,published:{about:{}}}),null);
 assert.deepEqual(ownerPublicWebsiteDestination({slug:'dsc',enabled:false,published:{}}),{href:'/dawn-science-school',legacy:true});
 assert.deepEqual(ownerPublicWebsiteDestination({slug:'dsc',enabled:true,published:{home:{}}}),{href:'/school/dsc',legacy:false});
});
