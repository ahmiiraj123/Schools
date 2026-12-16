'use strict';
// A dedicated origin is required; storage is never read on shared GitHub Pages.
function schoolsTabSession(win, configuredOrigin, authOrigin, now=()=>Date.now()){
 const maxMs=3600000;
 let storage=null, key='';
 try{
  const u=new URL(configuredOrigin);
  if(u.protocol==='https:'&&u.origin===configuredOrigin&&u.origin===win.location.origin
     &&u.hostname.includes('.')&&!/(^|\.)(github\.io|githubusercontent\.com|supabase\.co)$/.test(u.hostname)
     &&win.top===win&&typeof authOrigin==='string'&&authOrigin.startsWith('https://')){
   storage=win.sessionStorage;key='schools-tab-session-v1:'+authOrigin;
  }
 }catch{}
 const clear=()=>{try{storage?.removeItem(key)}catch{}};
 const isToken=t=>typeof t==='string'&&t.length<=8192&&/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(t);
 return {
  clear,
  save(session){
   if(!storage)return;
   const start=now(), seconds=Number(session?.expires_in);
   if(!Number.isFinite(seconds)||seconds<1||!isToken(session?.access_token)){clear();return}
   const server = Number(session?.expires_at)*1000;
   const end = Math.min(start+seconds*1000,start+maxMs,Number.isFinite(server)&&server>0?server:Infinity);
   if(end<=start){clear();return}
   try{storage.setItem(key,JSON.stringify({access_token:session.access_token,expiresAt:end}))}catch{clear()}
  },
  restore(){
   if(!storage)return null;
   try{
    if(win.performance.getEntriesByType('navigation')[0]?.type!=='reload'){clear();return null}
    const saved=JSON.parse(storage.getItem(key)??'null');
    const remaining=Number(saved?.expiresAt)-now();
    if(!isToken(saved?.access_token)||!Number.isFinite(remaining)||remaining<1000||remaining>maxMs){clear();return null}
    return {access_token:saved.access_token,expires_at:saved.expiresAt/1000,expires_in:Math.floor(remaining/1000)};
   }catch{clear();return null}
  }
 };
}
