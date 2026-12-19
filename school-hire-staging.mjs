const id=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const project=/^https:\/\/[a-z0-9]+\.supabase\.co$/;
export function stagedHireAction({config,origin,apiOrigin,school,current,call}={}){
 let validOrigin=false;
 try{
  const site=new URL(origin);
  validOrigin=site.origin===origin&&site.protocol==='https:'&&site.hostname.endsWith('.test');
 }catch{}
 if(!validOrigin||config?.enabled!==true||config.origin!==origin||config.apiOrigin!==apiOrigin||
  !project.test(apiOrigin??'')||apiOrigin==='https://rjtqpzdybheyvbobelml.supabase.co'||!id.test(school??'')||
  typeof current!=='function'||typeof call!=='function'||!current())return null;
 return input=>{
  if(!current()||!id.test(input?.application_id??''))throw Error('Hiring unavailable');
  return call({kind:'hire',school_id:school,application_id:input.application_id});
 };
}
