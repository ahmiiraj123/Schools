const headers={
 'Access-Control-Allow-Origin':'*','Access-Control-Allow-Methods':'POST, OPTIONS',
 'Access-Control-Allow-Headers':'content-type, apikey, authorization, x-client-info',
 'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store',
 'Referrer-Policy':'no-referrer','X-Content-Type-Options':'nosniff'
};
const response=(value,status=200)=>new Response(JSON.stringify(value),{status,headers});
const error=(message,status)=>response({error:message},status);
const uuid=value=>typeof value==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(value);
const edit=value=>typeof value==='string'?value.trim():'';
const count=value=>[...value].length;
const slug=value=>typeof value==='string'&&value.length<=90&&/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(value);
const email=value=>value.length<=254&&/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);
const unsafe=value=>/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(value);
const MAX_REQUEST=12_288;
async function readJson(request){
 const declared=request.headers.get('content-length');
 if(declared&&(!/^\d+$/.test(declared)||Number(declared)>MAX_REQUEST))throw Error('size');
 const reader=request.body?.getReader();if(!reader)throw Error('json');
 const decoder=new TextDecoder('utf-8',{fatal:true});let total=0,text='';
 try{
  while(true){const {done,value}=await reader.read();if(done)break;
   total+=value.byteLength;if(total>MAX_REQUEST){void reader.cancel().catch(()=>{});throw Error('size');}
   text+=decoder.decode(value,{stream:true});
  }
  return JSON.parse(text+decoder.decode());
 }finally{reader.releaseLock();}
}
function trustedOrigin(value,configured){
 if(!value||typeof configured!=='string')return null;
 try{
  const u=new URL(value);
  return u.protocol==='https:'&&u.origin===value&&configured.split(',').some(item=>item.trim().replace(/\/$/,'')===u.origin)?u:null;
 }catch{return null;}
}
export function careersHandler({env={},database,verify}){
 return async request=>{
  if(request.method==='OPTIONS')return new Response(null,{status:204,headers});
  if(request.method!=='POST')return error('Use POST to access the careers service.',405);
  if(request.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return error('Expected a JSON request.',415);
  let input;
  try{input=await readJson(request);}catch(e){return e.message==='size'?error('The request is too large.',413):error('Invalid request.',400);}
  if(!input||typeof input!=='object'||Array.isArray(input)||!slug(input.school_slug))return error('Invalid careers link.',400);
  const origin=trustedOrigin(request.headers.get('origin'),env.CAREERS_PUBLIC_ORIGINS);
  const secret=edit(env.TURNSTILE_SECRET_KEY),enabled=Boolean(origin&&secret),siteKey=edit(env.CAREERS_TURNSTILE_SITE_KEY);
  if(input.action==='list'){
   try{
    const result=await database(input.school_slug,'list',{});
    return result?response({school_name:result.school_name,vacancies:result.vacancies,applications_enabled:enabled,...(enabled&&siteKey?{site_key:siteKey}:{})}):error('School careers not available.',404);
   }catch{return error('Careers could not load. Try again later.',502);}
  }
  if(input.action!=='apply')return error('Invalid careers action.',400);
  if(!enabled)return error('Applications are not configured.',503);
  const vacancy_id=input.vacancy_id,name=edit(input.name),address=edit(input.email).toLowerCase(),message=edit(input.message),token=edit(input.challenge_token);
  if(!uuid(vacancy_id)||!name||count(name)>120||!email(address)||count(message)>1500||
    unsafe(name)||unsafe(address)||unsafe(message)||/[\r\n\t]/.test(name)||!token||token.length>2048||input.website){
   return error('Check your contact details and complete the verification.',400);
  }
  try{
   const proof=await verify(token,secret);
   if(proof?.success!==true||proof.hostname!==origin.hostname||proof.action!=='schools-careers'){
    return error('Verification expired or could not be confirmed. Please try again.',403);
   }
   const saved=await database(input.school_slug,'apply',{vacancy_id,name,email:address,message});
   if(saved?.ok!==true)return error('This vacancy is not available for applications.',404);
   return response({ok:true});
  }catch(e){return e?.code==='54000'?error('Applications are temporarily at capacity. Try again later.',429):error('Your application could not be submitted. Try again later.',502);}
 };
}
