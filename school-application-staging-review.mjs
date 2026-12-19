const schoolId=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

function stagingOrigin(value){
 if(typeof value!=='string')return false;
 try{
  const origin=new URL(value);
  return origin.origin===value&&origin.protocol==='https:'&&origin.hostname!=='schools-workspace-live.pages.dev';
 }catch{return false;}
}

// Owner/admin checks are repeated by the RPC; this gate prevents exposing an
// unfinished panel in production and pins asynchronous actions to their view.
export function stagedAdmissionReview({config,origin,apiOrigin,school,ownerOrAdmin,branch,current,call}={}){
 if(config?.enabled!==true||config.origin!==origin||!stagingOrigin(origin)||!schoolId.test(school??'')||
  config.apiOrigin!==apiOrigin||!/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(apiOrigin??'')||apiOrigin==='https://rjtqpzdybheyvbobelml.supabase.co'||
  ownerOrAdmin!==true||branch||typeof current!=='function'||!current()||typeof call!=='function')return null;
 return params=>{
  if(!current()||!['list','classes','promote'].includes(params?.p_action))throw Error('Review unavailable');
  return call({...params,p_school_id:school});
 };
}
