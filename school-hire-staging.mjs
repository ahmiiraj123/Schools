const id=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const project=/^https:\/\/[a-z0-9]+\.supabase\.co$/;
function stageAction({config,origin,apiOrigin,school,current,call}={},makePayload){
 let validOrigin=false;
 try{
  const site=new URL(origin);
  validOrigin=site.origin===origin&&site.protocol==='https:'&&site.hostname.endsWith('.test');
 }catch{}
 if(!validOrigin||config?.enabled!==true||config.origin!==origin||config.apiOrigin!==apiOrigin||
  !project.test(apiOrigin??'')||apiOrigin==='https://rjtqpzdybheyvbobelml.supabase.co'||!id.test(school??'')||
  typeof current!=='function'||typeof call!=='function'||!current())return null;
 return input=>{
  if(!current()||!id.test(input?.application_id??''))throw Error('Recruitment action unavailable');
  return call(makePayload(school,input.application_id));
 };
}
export function stagedHireAction(options){
 return stageAction(options,(school,application)=>({kind:'hire',school_id:school,application_id:application}));
}
export function stagedCvAction(options){
 return stageAction(options,(school,application)=>({p_school_id:school,p_action:'download_cv',p_input:{id:application}}));
}
