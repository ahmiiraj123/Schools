const origin='https://schools-workspace-live.pages.dev';
const project='https://rjtqpzdybheyvbobelml.supabase.co';
const uuid=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
export function handler({url,school,siteKey,secret,service,fetcher=fetch}){
 return async req=>{
  const reply=(body,status=200)=>new Response(body===null?null:JSON.stringify(body),{status,headers:{'content-type':'application/json','cache-control':'no-store','vary':'Origin',...(req.headers.get('origin')===origin?{'access-control-allow-origin':origin,'access-control-allow-methods':'POST, OPTIONS','access-control-allow-headers':'content-type, authorization, apikey'}:{})}});
  if(req.headers.get('origin')!==origin)return reply({error:'Unavailable'},403);
  if(req.method==='OPTIONS')return reply(null,204);
  if(req.method!=='POST'||!req.headers.get('content-type')?.startsWith('application/json'))return reply({error:'Invalid request'},400);
  const enabled=url===project&&uuid.test(school||'')&&Boolean(siteKey&&secret&&service);
  try{
   const reader=req.body?.getReader();if(!reader)return reply({error:'Invalid request'},400);
   const decoder=new TextDecoder();let raw='',length=0;
   while(true){const {done,value}=await reader.read();if(done)break;if((length+=value.length)>6000){await reader.cancel();return reply({error:'Invalid request'},413);}raw+=decoder.decode(value,{stream:true});}
   const body=JSON.parse(raw+decoder.decode());
   const headers={authorization:'Bearer '+service,apikey:service,'content-type':'application/json'};
   const remote=(path,options={})=>fetcher(url+path,{...options,headers,redirect:'error',signal:AbortSignal.timeout(7000)});
   const schedule=async()=>{
    const res=await remote('/rest/v1/rpc/schools_public_admissions_state',{method:'POST',body:JSON.stringify({p_school_id:school})});
    if(!res.ok)return null;
    const item=await res.json();
    if(typeof item?.open!=='boolean'||(item.nextOpeningDate!==null&&(typeof item.nextOpeningDate!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(item.nextOpeningDate))))return null;
    return {open:item.open,nextOpeningDate:item.nextOpeningDate};
   };
   if(body.action==='options'){
    if(!enabled)return reply({enabled:false});
    const check=await remote('/rest/v1/schools?id=eq.'+school+'&status=eq.active&name=eq.Dawn%20Science%20School&select=id');
    if(!check.ok||!(await check.json()).length)return reply({enabled:false});
    const state=await schedule();if(!state)return reply({enabled:false},503);
    if(!state.open)return reply({enabled:true,...state,branches:[]});
    const response=await remote('/rest/v1/school_branches?school_id=eq.'+school+'&select=id,name&order=name.asc&limit=50');
    if(!response.ok)return reply({enabled:false});
    return reply({enabled:true,...state,siteKey,branches:await response.json()});
   }
   if(!enabled)return reply({error:'Unavailable'},503);
   const {branchId,intendedGrade,contactName,contactEmail,captchaToken}=body;
   if(body.action!=='apply'||body.website!==''||body.adultContact!==true||!uuid.test(branchId||'')||![intendedGrade,contactName,contactEmail,captchaToken].every((v,i)=>typeof v==='string'&&v.trim().length>=1&&v.length<=[40,100,254,2048][i]))return reply({error:'Invalid request'},400);
   const state=await schedule();if(!state)return reply({error:'Unavailable'},503);
   if(!state.open)return reply({error:'Public admissions are closed',...state},409);
   const result=await fetcher('https://challenges.cloudflare.com/turnstile/v0/siteverify',{method:'POST',body:new URLSearchParams({secret,response:captchaToken}),redirect:'error',signal:AbortSignal.timeout(7000)});
   if(!result.ok)return reply({error:'Verification unavailable'},503);
   const check=await result.json();
   if(check.success!==true||check.hostname!==new URL(origin).hostname||check.action!=='public_admissions')return reply({error:'Verification failed'},403);
   const submitted=await remote('/rest/v1/rpc/schools_public_admission_write',{method:'POST',body:JSON.stringify({p_school:school,p_branch:branchId,p_grade:intendedGrade,p_name:contactName,p_email:contactEmail})});
   if(!submitted.ok){
    const failure=await submitted.json().catch(()=>null);
    if(failure?.code==='P4090')return reply({error:'Public admissions are closed',open:false},409);
    return reply({error:'Could not accept this request'},422);
   }
   return reply({received:true});
  }catch{return reply({error:'Request unavailable'},400);}
 };
}
