// No network client, HTTP route, provider dependency, scheduler, environment
// lookup or logging. Call only with disposable staging bindings and a fixture sink.
const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const recipient=/^[a-z0-9][a-z0-9._+-]{0,60}@example\.invalid$/;
const outcomes=new Set(['accepted','retryable_rejection','permanent_rejection']);
function fixtureOrigin(value){
 try{
  const parsed=new URL(value);
  return parsed.origin===value&&parsed.protocol==='https:'&&parsed.hostname.endsWith('.test')?parsed.origin:null;
 }catch{return null;}
}
function fixtureMessage(row,origin){
 if(!recipient.test(row?.to??'')||!/^[a-f0-9]{64}$/.test(row?.token??''))return null;
 const pattern=row.kind==='admission'?/^ADM-[A-F0-9]{16}$/:row.kind==='job'?/^JOB-[A-F0-9]{16}$/:null;
 if(!pattern?.test(row.reference??''))return null;
 return {to:row.to,kind:row.kind,reference:row.reference,url:origin+'/application-status.html#access='+row.token};
}
export async function runSyntheticReceipt({config,claim,prepare,sendFixture,finish}={}){
 const origin=fixtureOrigin(config?.origin);
 if(config?.enabled!==true||config.mode!=='synthetic'||!origin||!uuid.test(config.schoolId??'')||
  [claim,prepare,sendFixture,finish].some(fn=>typeof fn!=='function'))return {status:'disabled'};
 try{
  const lease=await claim(config.schoolId);
  if(!lease)return {status:'idle'};
  if(!uuid.test(lease.portalId??'')||!uuid.test(lease.leaseId??'')||
   !Number.isInteger(lease.attempt)||lease.attempt<1||lease.attempt>5)return {status:'unknown'};
  const context={schoolId:config.schoolId,portalId:lease.portalId,leaseId:lease.leaseId,attempt:lease.attempt};
  let outcome='unknown';
  try{
   const message=fixtureMessage(await prepare(context),origin);
   if(!message)outcome='permanent_rejection';
   else{
    const result=await sendFixture(message);
    if(outcomes.has(result))outcome=result;
   }
  }catch{/* An ambiguous outcome cannot be retried automatically. */}
  return {status:await finish(context,outcome)===true?outcome:'unknown'};
 }catch{return {status:'unknown'};}
}
