// Fixed, explicit origin per environment. Never derive receipt links or the
// Turnstile allowlist from a request, forwarded header, or redirect.
export function applicationOrigin(raw){
 if(typeof raw!=='string'||!/^https:\/\/[a-z0-9.-]+\/?$/i.test(raw.trim()))return null;
 try{
  const parsed=new URL(raw.trim());
  if(parsed.protocol!=='https:'||parsed.hostname==='localhost'||!parsed.hostname.includes('.')||
   /^\d+(\.\d+){3}$/.test(parsed.hostname)||parsed.hostname.endsWith('.'))return null;
  return {origin:parsed.origin,hostname:parsed.hostname};
 }catch{return null;}
}
export function isApplicationChallenge(payload,config){
 return !!config&&payload?.success===true&&payload.hostname===config.hostname&&payload.action==='application_portal';
}
