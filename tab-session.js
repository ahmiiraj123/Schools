'use strict';
// A dedicated origin is required; storage is never read on shared GitHub Pages.
function schoolsTabSession(win, configuredOrigin, authOrigin, now=()=>Date.now()){
 const idleMs=24*60*60*1000;
 let storage=null, key='';
 try{
  const u=new URL(configuredOrigin);
  if(u.protocol==='https:'&&u.origin===configuredOrigin&&u.origin===win.location.origin
     &&u.hostname.includes('.')&&!/(^|\.)(github\.io|githubusercontent\.com|supabase\.co)$/.test(u.hostname)
     &&win.top===win&&typeof authOrigin==='string'&&/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(authOrigin)){
   storage=win.sessionStorage;key='schools-tab-session-v2:'+authOrigin;
  }
 }catch{}
 const clear=()=>{try{storage?.removeItem(key);storage?.removeItem('schools-tab-session-v1:'+authOrigin)}catch{}};
 const isToken=t=>typeof t==='string'&&t.length<=8192&&/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(t);
 const isRefresh=t=>typeof t==='string'&&t.length>0&&t.length<=4096&&/^[A-Za-z0-9._~-]+$/.test(t);
 return {
  clear,
  save(session){
   if(!storage)return;
   const expiresAt=session?.expiresAt,lastOnline=session?.lastOnline,current=now();
   if(!isToken(session?.access_token)||!isRefresh(session?.refresh_token)||!Number.isFinite(expiresAt)
    ||!Number.isFinite(lastOnline)||lastOnline>current||current-lastOnline>=idleMs){clear();return;}
   try{storage.setItem(key,JSON.stringify({access_token:session.access_token,refresh_token:session.refresh_token,expiresAt,lastOnline}));
    storage.removeItem('schools-tab-session-v1:'+authOrigin);}catch{clear()}
  },
  restore(){
   if(!storage)return null;
   try{
    const navigation=win.performance.getEntriesByType('navigation')[0]?.type;
    if(navigation!=='reload'&&navigation!=='back_forward'){clear();return null}
    const saved=JSON.parse(storage.getItem(key)??'null'),current=now();
    if(!isToken(saved?.access_token)||!isRefresh(saved?.refresh_token)||!Number.isFinite(saved?.expiresAt)
     ||!Number.isFinite(saved?.lastOnline)||saved.lastOnline>current||current-saved.lastOnline>=idleMs){clear();return null;}
    return saved;
   }catch{clear();return null}
  }
 };
}
