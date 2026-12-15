import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { createHandler } from "../functions/schools-policy-files/handler.mjs";
globalThis.crypto ||= webcrypto;
const SCHOOL="00000000-0000-0000-0000-000000000001", DOC="00000000-0000-0000-0000-000000000002";
const origin="https://schools.example", calls=[];
const pdf=new TextEncoder().encode("%PDF-1.7\n% Synthetic fixture only\n%%EOF\n");
const sha=Buffer.from(await crypto.subtle.digest("SHA-256",pdf)).toString("hex");
let deny=false, forged=false, mutate=false;
const handler=createHandler({supabaseUrl:"https://database.example",anonKey:"public-key",serviceKey:"server-secret",allowedOrigin:origin,fetcher:async (url,ops)=>{
 calls.push({url,headers:ops.headers,method:ops.method});
 if (url.endsWith("/auth/v1/user")) return Response.json({id:SCHOOL});
 if (url.endsWith("/schools_policy_file_access")) {
  if (deny) return new Response(null,{status:403});
  return Response.json([{object_key:(forged ? DOC : SCHOOL)+"/"+DOC+".pdf",file_bytes:pdf.length,sha256:sha}]);
 }
 if (url.endsWith("/schools_finalize_policy_file")) return new Response(null,{status:204});
 if (ops.method==="POST") return new Response(null,{status:200});
 return new Response(mutate ? pdf.slice(0,-1) : pdf);
}});
const download=(domain=origin,doc=DOC)=>new Request(origin+"/functions/schools-policy-files",{
 method:"POST",headers:{origin:domain,authorization:"Bearer user-token","content-type":"application/json"},
 body:JSON.stringify({action:"download",schoolId:SCHOOL,documentId:doc})
});
const upload=()=>{const form=new FormData();
 form.set("action","upload");form.set("schoolId",SCHOOL);form.set("documentId",DOC);
 form.set("file",new Blob([pdf],{type:"application/pdf"}),"file.pdf");
 return new Request(origin+"/functions/schools-policy-files",{method:"POST",headers:{origin,authorization:"Bearer user-token"},body:form});
};
assert.equal((await handler(download("https://bad.example"))).status,403); assert.equal(calls.length,0);
assert.equal((await handler(download(origin,"../../fake"))).status,404); assert.equal(calls.length,1);
calls.length=0;deny=true;assert.equal((await handler(download())).status,403);assert.equal(calls.length,2);
calls.length=0;deny=false;forged=true;assert.equal((await handler(download())).status,403);assert.equal(calls.length,2);
calls.length=0;forged=false;assert.equal((await handler(upload())).status,201);
assert.equal(calls[0].headers.authorization,"Bearer user-token");
assert.equal(calls[1].headers.authorization,"Bearer user-token");
assert.equal(calls[2].headers.authorization,"Bearer server-secret");
assert.equal(calls[2].headers["x-upsert"],"false");
assert.equal(calls[3].headers.authorization,"Bearer server-secret");
const got=await handler(download());
assert.equal(got.status,200);
assert.match(got.headers.get("content-disposition"),/^attachment/);
assert.equal(got.headers.get("cache-control"),"private, no-store");
assert.deepEqual(new Uint8Array(await got.arrayBuffer()),pdf);
mutate=true;assert.equal((await handler(download())).status,409);
console.log("Policy broker mocked auth, CORS, exact key, transfer, hash and attachment checks passed.");
