export const SCHOOLS_ORIGIN='https://schools-workspace-live.pages.dev';
const roles=new Set(['principal','vice_principal','administrator','receptionist','accountant','hr_manager',
 'teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse']);
const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const maxBody=4096;
async function body(request){
 if(!request.body)throw Error('Missing body');
 if(Number(request.headers.get('content-length'))>maxBody)throw Error('Body too large');
 const stream=request.body.getReader();let total=0,text='';const utf8=new TextDecoder('utf-8',{fatal:true});
 try{
   for(;;){const item=await stream.read();if(item.done)break;
     total+=item.value.byteLength;if(total>maxBody){await stream.cancel();throw Error('Body too large');}
     text+=utf8.decode(item.value,{stream:true});
   }
   return JSON.parse(text+utf8.decode());
 }finally{stream.releaseLock();}
}

export function createStaffInviteHandler({enabled=false,authBootstrapReady=false,
 authorizeOwner,prepareInvite,sendApprovedInvite,revokeInvite}={}){
 return async function handler(request){
   const origin=request.headers.get('origin');
   const cors=origin===SCHOOLS_ORIGIN?{'Access-Control-Allow-Origin':SCHOOLS_ORIGIN,
     'Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'Authorization, Content-Type'}:{};
   const headers={...cors,'Cache-Control':'no-store','Vary':'Origin','Referrer-Policy':'no-referrer'};
   const respond=(status,message)=>Response.json(message,{status,headers});
   if(origin!==SCHOOLS_ORIGIN)return respond(403,{error:'Origin not allowed'});
   if(request.method==='OPTIONS')return new Response(null,{status:204,headers});
   if(request.method!=='POST')return respond(405,{error:'Method not allowed'});
   if(enabled!==true||authBootstrapReady!==true||[authorizeOwner,prepareInvite,sendApprovedInvite,revokeInvite].some(fn=>typeof fn!=='function'))
     return respond(503,{error:'Staff invitations are disabled'});
   const bearer=request.headers.get('authorization')??'';
   if(!/^Bearer [A-Za-z0-9_.-]{30,4096}$/.test(bearer))return respond(401,{error:'Sign in required'});
   if(!/^application\/json(?:\s*;|$)/i.test(request.headers.get('content-type')??'')){
     return respond(415,{error:'Send JSON'});
   }
   let fields;
   try{fields=await body(request);}catch{return respond(400,{error:'Invalid request'});}
   if(!fields||typeof fields!=='object'||Array.isArray(fields)||
      Object.keys(fields).sort().join(',')!=='email,role,school_id'||
      !uuid.test(fields.school_id??'')||!roles.has(fields.role)||typeof fields.email!=='string'){
     return respond(400,{error:'Choose a school and staff role'});
   }
   const schoolId=fields.school_id, destination=fields.email.trim().toLowerCase();
   if(destination.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(destination)||/[\x00-\x1f\x7f]/.test(destination)){
     return respond(400,{error:'Enter a staff email address'});
   }
   let actor;
   try{actor=await authorizeOwner(bearer.slice(7),schoolId);}
   catch{return respond(403,{error:'School owner verification required'});}
   if(!uuid.test(actor??''))return respond(403,{error:'School owner verification required'});
   let invite;
   try{invite=await prepareInvite({actor,schoolId,email:destination,role:fields.role});}
   catch{return respond(409,{error:'Could not prepare an invitation. Check pending invitations and try again.'});}
   if(!invite||!uuid.test(invite.invite_id??'')||!/^([0-9a-f]{64})$/.test(invite.token??'')||
      !Number.isFinite(Date.parse(invite.expires_at))){
     return respond(502,{error:'Invitation unavailable'});
   }
   const url=new URL('/account',SCHOOLS_ORIGIN);
   url.hash='staff-invite='+invite.token;
   try{
     const accepted=await sendApprovedInvite({email:destination,schoolId,role:fields.role,
       acceptanceUrl:url.href,inviteId:invite.invite_id,expiresAt:invite.expires_at});
     if(accepted!==true)throw Error('Delivery not accepted');
   }catch{
     try{if(await revokeInvite(bearer.slice(7),schoolId,invite.invite_id)!==true)throw Error('Cancellation unconfirmed');}
     catch{return respond(502,{error:'Could not confirm delivery or cancellation. Review pending invitations before retrying.'});}
     return respond(502,{error:'Could not submit the invitation for delivery.'});
   }
   return respond(201,{invite_id:invite.invite_id,expires_at:invite.expires_at,status:'submitted_for_delivery'});
 };
}

/** Connect the staged handler to distinct Supabase auth contexts; do not pass service RPC into userRpc. */
export function inviteRpcDependencies({userRpc,serviceRpc}){
 const unpack=({data,error})=>{if(error)throw Error('Invite request rejected');return data;};
 return {
   async authorizeOwner(jwt,schoolId){
     return unpack(await userRpc(jwt,'schools_assert_staff_inviter',{p_school_id:schoolId}));
   },
   async prepareInvite({actor,schoolId,email,role}){
     return unpack(await serviceRpc('schools_prepare_staff_invite',{
       p_actor:actor,p_school_id:schoolId,p_email:email,p_role:role,
     }));
   },
   async revokeInvite(jwt,schoolId,inviteId){
     return unpack(await userRpc(jwt,'schools_revoke_staff_invite',{p_school_id:schoolId,p_invite_id:inviteId}));
   },
 };
}
