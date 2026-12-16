const ORIGIN="https://schools-workspace-live.pages.dev";
const BUCKET="schools-admission-result-cards";
const MAX=5*1024*1024;
const UUID=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const HASH=/^[0-9a-f]{64}$/;

async function readBounded(stream,limit){
 if(!stream)throw Error("No body");
 const reader=stream.getReader(),chunks=[];let size=0;
 try{
  for(;;){
   const {done,value}=await reader.read();if(done)break;
   size+=value.byteLength;if(size>limit){void reader.cancel().catch(()=>{});throw new RangeError("Size");}
   chunks.push(value);
  }
 }finally{reader.releaseLock();}
 const bytes=new Uint8Array(size);let at=0;
 for(const chunk of chunks){bytes.set(chunk,at);at+=chunk.byteLength;}
 return bytes;
}
function knownPdf(bytes){
 // Header and terminal markers are a format sanity check, not a parser or a malware scan.
 const decoder=new TextDecoder("latin1");
 return bytes.byteLength>=12&&/^%PDF-(1\.[0-7]|2\.0)(?:\r|\n)/.test(decoder.decode(bytes.slice(0,12)))&&
  decoder.decode(bytes.slice(-1024)).trimEnd().endsWith("%%EOF");
}
async function sha256(bytes){
 return [...new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))]
  .map(x=>x.toString(16).padStart(2,"0")).join("");
}
export function createResultCardHandler({supabaseUrl,anonKey,serviceKey,enabled=false,fetcher=fetch}={}){
 const validProject=/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(supabaseUrl??"");
 const base={"cache-control":"private, no-store","content-security-policy":"sandbox; default-src 'none'",
  "x-content-type-options":"nosniff","x-frame-options":"DENY","referrer-policy":"no-referrer","vary":"Origin"};
 const cors={...base,"access-control-allow-origin":ORIGIN,"access-control-allow-headers":"authorization, apikey, content-type","access-control-allow-methods":"POST, OPTIONS"};
 const json=(data,status=200,headers=cors)=>Response.json(data,{status,headers});
 const restrict=(path,opts)=>fetcher(supabaseUrl+path,{...opts,redirect:"error",cache:"no-store",signal:AbortSignal.timeout(12000)});
 const service={apikey:serviceKey,authorization:"Bearer "+serviceKey};
 async function rpc(name,args,headers){
  const res=await restrict("/rest/v1/rpc/"+name,{method:"POST",headers:{...headers,"content-type":"application/json"},body:JSON.stringify(args)});
  return {ok:res.ok,status:res.status,data:res.ok?await res.json():null};
 }
 return async req=>{
  if(req.headers.get("origin")!==ORIGIN)return json({error:"Origin not permitted"},403,base);
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
  if(req.method!=="POST")return json({error:"Use POST"},405);
  if(!validProject||!anonKey||!serviceKey)return json({error:"Result card service is unavailable"},503);
  const bearer=req.headers.get("authorization")??"";
  if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(bearer)||bearer.length>6000||
      bearer===service.authorization||bearer==="Bearer "+anonKey)return json({error:"Sign-in required"},401);
  let action,schoolId,applicationId,bytes;
  const media=req.headers.get("content-type")??"";
  try{
   if(/^multipart\/form-data\s*;/i.test(media)){
    if(enabled!==true)return json({error:"Result card pilot is off"},503);
    if(Number(req.headers.get("content-length"))>MAX+65536)return json({error:"Use a PDF no larger than 5 MiB"},413);
    const raw=await readBounded(req.body,MAX+65536);
    const fields=await new Response(raw,{headers:{"content-type":media}}).formData();
    if([...fields.keys()].sort().join(",")!=="action,applicationId,file,schoolId")return json({error:"Unexpected upload fields"},400);
    action=fields.get("action");schoolId=fields.get("schoolId");applicationId=fields.get("applicationId");
    const file=fields.get("file");
    if(action!=="upload"||!(file instanceof Blob)||file.type!=="application/pdf")return json({error:"Use a PDF attachment"},400);
    if(file.size>MAX)return json({error:"Use a PDF no larger than 5 MiB"},413);
    bytes=new Uint8Array(await file.arrayBuffer());
    if(!knownPdf(bytes))return json({error:"PDF file not recognised"},400);
   }else if(/^application\/json(?:\s*;|$)/i.test(media)){
    const raw=await readBounded(req.body,4096),p=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(raw));
    if(!p||typeof p!=="object"||Array.isArray(p)||Object.keys(p).sort().join(",")!=="action,applicationId,schoolId")return json({error:"Invalid request"},400);
    ({action,schoolId,applicationId}=p);
    if(action!=="status"&&action!=="download")return json({error:"Invalid request"},400);
    if(action==="download"&&enabled!==true)return json({error:"Result card pilot is off"},503);
   }else return json({error:"Unsupported request type"},415);
  }catch(error){return json({error:error instanceof RangeError?"File exceeds size limit":"Request could not be read"},error instanceof RangeError?413:400);}
  if(typeof schoolId!=="string"||typeof applicationId!=="string"||!UUID.test(schoolId)||!UUID.test(applicationId))return json({error:"Result card unavailable"},403);
  const args={p_school_id:schoolId.toLowerCase(),p_application_id:applicationId.toLowerCase()};
  const user={apikey:anonKey,authorization:bearer};
  try{
    const gate=await rpc("schools_result_card_gate",{...args,p_action:action},user);
    if(!gate.ok)return json({error:gate.status===401?"Sign-in required":"Result card unavailable"},gate.status===401?401:403);
    if(action==="status")return json({enabled:enabled===true&&gate.data?.enabled===true,stored:enabled===true&&gate.data?.enabled===true&&gate.data?.stored===true});
    if(gate.data?.authorized!==true||(!UUID.test(gate.data?.actor_id??"")||!UUID.test(gate.data?.branch_id??"")))return json({error:"Result card unavailable"},403);
    const actor={...args,p_actor_id:gate.data.actor_id};
    if(action==="upload"){
      const hash=await sha256(bytes);
      const hold=await rpc("schools_result_card_reserve",{...actor,p_branch_id:gate.data.branch_id,p_bytes:bytes.byteLength,p_sha256:hash},service);
      if(!hold.ok)return json({error:"Result card unavailable"},403);
      if(hold.data?.code==="exists")return json({error:"A file already exists or is awaiting review; it cannot be replaced"},409);
      if(hold.data?.code!=="reserved"||!UUID.test(hold.data?.object_id??""))return json({error:"File transfer not confirmed"},503);
      const objectId=hold.data.object_id;
      const saved=await restrict("/storage/v1/object/"+BUCKET+"/"+args.p_school_id+"/"+objectId+".pdf",
        {method:"POST",headers:{...service,"content-type":"application/pdf","x-upsert":"false"},body:bytes});
      if(!saved.ok)return json({error:"File storage not confirmed; contact the administrator"},503);
      const done=await rpc("schools_result_card_finish",{...actor,p_object_id:objectId},service);
      if(!done.ok||done.data!==true)return json({error:"File verification not confirmed; contact the administrator"},503);
      return json({stored:true,sizeBytes:bytes.byteLength},201);
    }
    const meta=await rpc("schools_result_card_download_meta",actor,service);
    if(!meta.ok||!meta.data||!UUID.test(meta.data.object_id??"")||!HASH.test(meta.data.sha256??"")||
      !Number.isInteger(meta.data.file_bytes)||meta.data.file_bytes<12||meta.data.file_bytes>MAX)return json({error:"Result card unavailable"},404);
    const object=await restrict("/storage/v1/object/authenticated/"+BUCKET+"/"+args.p_school_id+"/"+meta.data.object_id+".pdf",
      {headers:service});
    if(!object.ok||object.headers.get("content-type")?.split(";")[0]!=="application/pdf")return json({error:"File verification failed"},409);
    const secured=await readBounded(object.body,MAX);
    if(secured.byteLength!==meta.data.file_bytes||await sha256(secured)!==meta.data.sha256)return json({error:"File verification failed"},409);
    // Revalidate session, role and exact current branch after fetching bytes, before returning them.
    const gateAfter=await rpc("schools_result_card_gate",{...args,p_action:"download"},user);
    if(!gateAfter.ok||gateAfter.data?.authorized!==true||gateAfter.data.actor_id!==actor.p_actor_id||gateAfter.data.branch_id!==gate.data.branch_id)return json({error:"Result card unavailable"},403);
    return new Response(secured,{status:200,headers:{...cors,"content-type":"application/pdf",
      "content-disposition":'attachment; filename="previous-result-card.pdf"'}});
  }catch{return json({error:"Result card service is temporarily unavailable"},503);}
 };
}
