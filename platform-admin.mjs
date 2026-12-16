const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[c]);
const roles=['principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse'];
const label=v=>String(v??'').replace(/[_.]/g,' ').replace(/^./,c=>c.toUpperCase());
const number=v=>v!==undefined&&v!==null&&Number.isFinite(Number(v))?new Intl.NumberFormat('en-GB').format(Number(v)):'—';
const date=v=>{const d=new Date(v);return v&&!isNaN(d)?new Intl.DateTimeFormat('en-GB',{dateStyle:'medium',timeStyle:'short',timeZone:'Europe/London'}).format(d):'—'};
const table=(head,rows)=>'<div class="scroll"><table class="table"><thead><tr>'+head.map(x=>'<th scope="col">'+esc(x)+'</th>').join('')+'</tr></thead><tbody>'+rows.map(x=>'<tr>'+x.map(y=>'<td>'+y+'</td>').join('')+'</tr>').join('')+'</tbody></table></div>';
const no=t=>'<p class="empty">'+esc(t)+'</p>';
const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(v);
const opt=(v,t,selected)=>'<option value="'+esc(v)+'"'+(selected?' selected':'')+'>'+esc(t)+'</option>';
const note=t=>'<p class="note">'+esc(t)+'</p>';
const pager=(offset,count)=>'<div class="row tenant-actions">'+(offset?'<button type="button" class="quiet" data-platform-page="-50">Previous</button>':'')+(count>50?'<button type="button" class="quiet" data-platform-page="50">Next</button>':'')+'</div>';
const events={'school.create':'School created','school.status.pending':'School set to pending','school.status.active':'School activated','school.status.suspended':'School suspended'};
export async function mountPlatformAdmin(element,{view,rpc,school,active,errorText=()=>'The action could not be completed.'}){
 let offset=0,filter='',loading=false,request=0;
 let choices=[];
 const message=document.createElement('div');message.setAttribute('role','status');
 const body=document.createElement('div');element.replaceChildren(message,body);
 const makeFilter=()=>'<form data-platform-edit="filter" class="row"><label>School <select name="school">'+opt('','All schools',!filter)+choices.filter(x=>uuid(x.id)).map(x=>opt(x.id,x.name,filter===x.id)).join('')+'</select></label><button class="quiet">Filter</button></form>';
 const info=async()=>{
  const data=await rpc('schools_super_admin_overview',{});
  const rows=Array.isArray(data?.schools)?data.schools:[], totals=data?.totals??{};
  choices=rows;
  return '<h2>School totals</h2>'+table(['All schools','Active','Pending','Suspended'],[[number(totals.schools),number(totals.active),number(totals.pending),number(totals.suspended)]])+
    '<h2>Latest schools</h2><p class="muted">Showing '+number(data?.returned_count??rows.length)+' of '+number(data?.total_count??totals.schools)+' schools. Counts only; no individual student records.</p>'+
    (rows.length?table(['School','Status','Active staff','Student records'],rows.map(x=>[esc(x.name),esc(label(x.status)),number(x.active_staff),number(x.student_count)])):no('No schools yet.'));
 };
 const activity=async()=>{
  if(!choices.length){const data=await rpc('schools_super_admin_overview',{});choices=Array.isArray(data?.schools)?data.schools:[];}
  const rows=await rpc('schools_super_admin_activity',{p_school_id:filter||null,p_limit:51,p_offset:offset});
  const list=Array.isArray(rows)?rows:[];
  return makeFilter()+'<p class="muted">Platform and school management events only. Times are shown in London time.</p>'+
   (list.length?table(['When','School','Activity'],list.slice(0,50).map(x=>[esc(date(x.occurred_at)),esc(x.school_name??'Platform'),esc(events[x.action]??label(x.action))])):no('No matching activity.'))+pager(offset,list.length);
 };
 const access=async()=>{
  if(!uuid(school?.id))return note('Choose a school in Platform schools, then select School access.')+'<button type="button" class="quiet" data-target="Platform schools">Choose a school</button>';
  const result=await rpc('schools_platform_list_staff_memberships',{p_school_id:school.id,p_limit:51,p_offset:offset});
  const rows=Array.isArray(result)?result:[];
  const locked=school.status==='suspended';
  const ownerForm=!locked&&!offset&&!rows.some(x=>x.role==='owner'&&x.active)?'<form data-platform-edit="owner" class="form-grid"><h2>Assign first owner</h2><label>Existing owner account email<input name="email" type="email" autocomplete="off" maxlength="254" required></label><button class="action">Assign owner</button><p class="span muted">The account must already exist and be confirmed. This sends no invitation and does not replace an owner.</p></form>':'';
  return '<h2>'+esc(school.name)+'</h2>'+(locked?note('This school is suspended. Access changes are disabled.'):ownerForm)+
   (rows.length?table(['School account','Role','Access','Change access'],rows.slice(0,50).map(x=>{
    const action=locked||x.role==='owner'||!roles.includes(x.role)||!uuid(x.user_id)?'—':
     '<form data-platform-edit="staff" class="row"><input type="hidden" name="user" value="'+esc(x.user_id)+'"><input type="hidden" name="role" value="'+esc(x.role)+'"><label>Access <select name="active">'+opt('true','Active',x.active)+opt('false','Inactive',!x.active)+'</select></label><button class="quiet">Save</button></form>';
    return [esc(x.email??'Email unavailable'),esc(label(x.role)),x.active?'Active':'Inactive',action];
   })):no('No staff accounts assigned.'))+pager(offset,rows.length);
 };
 const render=async(status='')=>{
  const id=++request;message.textContent=status||'Loading…';body.replaceChildren();
  try{const html=await (view==='Platform overview'?info():view==='Audit history'?activity():access());if(active()&&id===request){body.innerHTML=html;message.textContent=status;}}
  catch(error){if(active()&&id===request){message.textContent=errorText(error);body.innerHTML='<button type="button" class="quiet" data-platform-retry>Try again</button>';}}
 };
 element.addEventListener('click',e=>{const b=e.target.closest('button');if(!b||!active()||loading)return;
  if(b.hasAttribute('data-platform-retry')){void render();return;}
  if(b.hasAttribute('data-platform-page')){const step=Number(b.dataset.platformPage);if(step!==50&&step!==-50)return;offset=Math.max(0,offset+step);void render();}
 });
 element.addEventListener('submit',async e=>{
  const f=e.target.closest('form[data-platform-edit]');if(!f)return;e.preventDefault();if(!active()||loading)return;
  const d=new FormData(f),kind=f.dataset.platformEdit;
  if(kind==='filter'&&view==='Audit history'){const v=String(d.get('school')??'');if(v&&!choices.some(x=>x.id===v))return;filter=v;offset=0;void render();return;}
  if(view!=='School access'||!uuid(school?.id)||school.status==='suspended')return;
  const button=f.querySelector('button');button.disabled=true;loading=true;message.textContent='Saving access change…';
  try{
   if(kind==='owner')await rpc('schools_platform_assign_first_owner',{p_school_id:school.id,p_owner_email:String(d.get('email')??'').trim()});
   else if(kind==='staff'){
    const user=String(d.get('user')??''),role=String(d.get('role')??''),enabled=d.get('active');
    if(!uuid(user)||!roles.includes(role)||!['true','false'].includes(enabled))return;
    await rpc('schools_platform_set_staff_membership',{p_school_id:school.id,p_user_id:user,p_role:role,p_active:enabled==='true'});
   } else return;
   if(active())await render(kind==='owner'?'First owner assigned.':'Staff access saved.');
  }catch(error){if(active())message.textContent=(error?.status===409||error?.code==='23505'||error?.code==='23514'&&kind==='owner')?'This school already has an active owner, or access changed. Refresh and try again.':error?.code==='P0002'&&kind==='owner'?'No confirmed account matches that email. Create and verify the account first.':errorText(error);}
  finally{loading=false;button.disabled=false;}
 });
 await render();
}
