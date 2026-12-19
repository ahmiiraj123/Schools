const credential=/^[a-f0-9]{64}$/;
const targetPattern=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const numberPattern=/^(?:ADM|JOB)-[A-F0-9]{16}$/;
const stages={admission:new Set(['submitted','interview','accepted','declined']),job:new Set(['received','reviewing','interview','closed','declined'])};
const kinds=new Set(Object.keys(stages));
const emailPattern=/^[^\s@\x00-\x1f\x7f]+@[^\s@\x00-\x1f\x7f]+$/u;
const normalizeEmail=email=>typeof email==='string'?email.trim().toLowerCase():'';
const statusOutput=data=>data&&kinds.has(data.kind)&&numberPattern.test(data.applicationNumber??'')&&stages[data.kind].has(data.stage)
 ?{kind:data.kind,applicationNumber:data.applicationNumber,stage:data.stage}:null;
const correctKind=(kind,num)=>!num||(kind==='job'?num.startsWith('JOB-'):num.startsWith('ADM-'));
export function createPortalHandler({origin,enabled=false,rpc,verifyChallenge,sendMail}){
 return async req=>{
  const requestOrigin=req.headers.get('origin');
  const headers={'content-type':'application/json','cache-control':'no-store','referrer-policy':'no-referrer',
   'access-control-allow-origin':origin,'access-control-allow-methods':'POST, OPTIONS','access-control-allow-headers':'content-type, apikey','vary':'Origin'};
  const reply=(status,body)=>new Response(status===204?null:JSON.stringify(body),{status,headers});
  if(requestOrigin!==origin)return reply(403,{error:'not_allowed'});
  if(req.method==='OPTIONS')return reply(204,null);
  if(req.method!=='POST')return reply(405,{error:'not_allowed'});
  if(!enabled||typeof rpc!=='function'||typeof sendMail!=='function'||typeof verifyChallenge!=='function')
   return reply(503,{error:'unavailable'});
  if(!/^application\/json(?:\s*;|$)/i.test(req.headers.get('content-type')??''))return reply(415,{error:'invalid_request'});
  try{
   const reader=req.body?.getReader();let size=0;const parts=[];
   if(!reader)return reply(400,{error:'invalid_request'});
   for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>2_808_000){await reader.cancel();return reply(413,{error:'invalid_request'});}parts.push(value);}
   let data;
   try{data=JSON.parse(await new Blob(parts).text());}catch{return reply(400,{error:'invalid_request'});}
   if(!data||Object.getPrototypeOf(data)!==Object.prototype)return reply(400,{error:'invalid_request'});
   if(size>8192&&data.action!=='job-submit')return reply(413,{error:'invalid_request'});
   if(data.action==='options'){
    if(!kinds.has(data.kind))return reply(400,{error:'invalid_request'});
    const targets=await rpc('options',{kind:data.kind});
    if(!Array.isArray(targets))return reply(503,{error:'unavailable'});
    return reply(200,{targets:targets.filter(x=>typeof x?.id==='string'&&targetPattern.test(x.id)&&
     typeof x.label==='string'&&x.label.trim().length>0&&x.label.length<=120).slice(0,100).map(x=>({id:x.id,label:x.label}))});
   }
   if(['intake','admission-draft','admission-submit','job-submit'].includes(data.action)){
    if(!credential.test(data.session??''))return reply(400,{error:'invalid_request'});
    const input=data.input??{};
    if(Object.getPrototypeOf(input)!==Object.prototype)return reply(400,{error:'invalid_request'});
    const result=await rpc(data.action,{session:data.session,input,step:data.step});
    if(!result)return reply(401,{error:'invalid_or_expired'});
    if(data.action==='intake'||data.action==='admission-draft')return reply(200,result);
    const kind=data.action==='job-submit'?'job':'admission';
    if(!numberPattern.test(result.applicationNumber??'')||!correctKind(kind,result.applicationNumber))return reply(503,{error:'unavailable'});
    // Finalization atomically queued one receipt. Never send inline or echo a token.
    return reply(200,{kind,applicationNumber:result.applicationNumber,stage:result.stage,
     receiptQueued:result.receiptQueued===true,emailSent:result.emailSent===true,
     application_id:result.application_id,status:'submitted',reference:result.reference});
   }
   if(data.action==='request-link'||data.action==='begin'){
    const begin=data.action==='begin',email=normalizeEmail(data.email),kind=data.kind,num=data.applicationNumber??'';
    if(!kinds.has(kind)||!emailPattern.test(email)||email.length>254||
     (begin?num!=='':(!numberPattern.test(num)||!correctKind(kind,num)))||
     typeof data.challenge!=='string'||data.challenge.length<1||data.challenge.length>2048||
     (begin&&!['self','guardian'].includes(data.contactType))||(kind==='job'&&begin&&data.contactType!=='self')||
     (begin&&typeof data.target!=='string')||(begin&&!targetPattern.test(data.target)))
     return reply(400,{error:'invalid_request'});
    if(!await verifyChallenge(data.challenge))return reply(400,{error:'invalid_request'});
    const result=await rpc(begin?'begin':'request-link',{kind,email,applicationNumber:num,contactType:data.contactType,target:data.target});
    if(credential.test(result?.token??'')){
     await sendMail({to:email,kind,applicationNumber:num,url:origin+'/application-status.html#access='+result.token}).catch(()=>{});
    }
    return reply(202,{accepted:true});
   }
   if(data.action==='exchange'){
    if(!credential.test(data.token??''))return reply(400,{error:'invalid_request'});
    const session=await rpc('exchange',{token:data.token});
    return credential.test(session??'')?reply(200,{session}):reply(401,{error:'invalid_or_expired'});
   }
   if(data.action==='status'){
    if(!credential.test(data.session??''))return reply(400,{error:'invalid_request'});
    const current=statusOutput(await rpc('status',{session:data.session}));
    return current?reply(200,current):reply(401,{error:'invalid_or_expired'});
   }
   return reply(400,{error:'invalid_request'});
  }catch{return reply(503,{error:'unavailable'});}
 };
}
