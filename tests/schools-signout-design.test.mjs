import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';

test('sign-out remains a hidden-until-login native button with an accessible name', async()=>{
 const html=await readFile(new URL('../app.html',import.meta.url),'utf8');
 const code=await readFile(new URL('../workspace.js',import.meta.url),'utf8');
 assert.equal(html.match(/id="signout"/g)?.length,1);
 assert.match(html,/<button class="school-signout" type="button" id="signout" aria-label="Sign out" hidden>/);
 assert.match(html,/<svg[^>]*focusable="false"/);
 assert.match(code,/resetSession\('You signed out\.'\);void revoke\(token\);/);
});

test('expanding sign-out shows the label without hover on touch and respects reduced motion',async()=>{
 const css=await readFile(new URL('../workspace.css',import.meta.url),'utf8');
 assert.match(css,/width:44px;height:44px/);
 assert.match(css,/\.school-signout:is\(:hover,:focus-visible\)/);
 assert.match(css,/@media \(hover:none\),\(pointer:coarse\)[^]*?\.school-signout__label\{opacity:1/);
 assert.match(css,/@media \(prefers-reduced-motion:no-preference\)\{\s*\.school-signout\{transition:/);
});
