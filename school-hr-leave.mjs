export async function mountSchoolHr(root, {url,key,token,schoolId,userId,roles=[]}) {
 const elt=(tag,text)=>{const n=document.createElement(tag); if(text!==undefined)n.textContent=text; return n;};
 const container=elt('section'), status=elt('p','Loading staff and leave…');
 status.setAttribute('role','status');
 container.append(elt('h2','Staff and leave'),status); root.replaceChildren(container);
 const hr=roles.some(r=>['owner','administrator','hr_manager'].includes(r));
 const staffRoles=['owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse'];
 const query='school_id=eq.'+encodeURIComponent(schoolId);
 const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
 if(!uuid.test(schoolId||'') || !uuid.test(userId||'') || !token){status.textContent='Sign in and select a school.';return;}
 const read=async(path,method='GET',body)=>{
   const response=await fetch(new URL('/rest/v1/'+path,url),{method,credentials:'omit',cache:'no-store',
     headers:{apikey:key,Authorization:'Bearer '+token,'Content-Type':'application/json',Prefer:'return=representation'},
     ...(body?{body:JSON.stringify(body)}:{})});
   const data=await response.json().catch(()=>null);
   if(!response.ok)throw Object.assign(new Error('Request failed'),{code:data?.code});return data;
 };
 const controls=elt('div'); container.append(controls);
 const field=(form,title,tag,opts={})=>{const l=elt('label',title+' '), x=Object.assign(elt(tag),opts);l.append(x);form.append(l);return x;};
 const choices=(form,title,values)=>{const x=field(form,title,'select'); for(const r of values)x.add(new Option(r.replaceAll('_',' '),r));return x;};
 function submit(form,label,cb){const b=elt('button',label);b.type='submit';form.append(b);form.onsubmit=async e=>{e.preventDefault();b.disabled=true;
  try{await cb();}catch(err){status.textContent=err.code==='23505'?'This record already exists. Reload to see the current state.':'Could not save. Check the information and your access.';}finally{b.disabled=false;}};}
 try{
   const [directory,leaves]=await Promise.all([
    read('school_staff_directory?'+query+'&select=user_id,staff_role,display_name,department&order=display_name&limit=100'),
    read('school_leave_requests?'+query+'&select=id,employee_id,starts_on,ends_on,category&order=requested_at.desc&limit=50')
   ]);
   const decisions=leaves.length?await read('school_leave_decisions?'+query+'&select=request_id,decision&request_id=in.('+leaves.map(x=>x.id).join(',')+')'):[];
   const byId = new Map(decisions.map(x=>[x.request_id,x]));
   status.textContent=hr?'Up to 100 staff records and 50 recent leave requests.':'Your staff record and recent leave requests.';
   const feedback=elt('p');feedback.setAttribute('role','status');container.append(feedback);
   const refresh=async(msg)=>{await mountSchoolHr(root,{url,key,token,schoolId,userId,roles});const s=root.querySelector('[role=status]');if(s)s.textContent=msg+' '+s.textContent;};
   if(hr){
     const form=elt('form');form.append(elt('h3','Add an existing staff member'));
     const member=field(form,'Account ID','input',{required:true,maxLength:36}), role=choices(form,'Existing member role',staffRoles),
       name=field(form,'Display name','input',{required:true,maxLength:120}), department=field(form,'Department','input',{maxLength:120});
     submit(form,'Add staff',async()=>{if(!uuid.test(member.value.trim()))throw new Error('Invalid ID');
       await read('school_staff_directory','POST',{school_id:schoolId,user_id:member.value.trim(),staff_role:role.value,display_name:name.value.trim(),department:department.value.trim()||null});await refresh('Staff added.');});
     controls.append(form);
   }
   if(directory.some(x=>x.user_id===userId)||hr){
     const form=elt('form');form.append(elt('h3','Request leave for yourself'));
     const from=field(form,'Start date','input',{required:true,type:'date'}), to=field(form,'End date','input',{required:true,type:'date'}), category=choices(form,'Category',['annual','personal','other']);
     submit(form,'Request leave',async()=>{if(to.value<from.value)throw new Error('Incorrect date order');await read('school_leave_requests','POST',{school_id:schoolId,starts_on:from.value,ends_on:to.value,category:category.value});await refresh('Leave requested.');});
     controls.append(form);
   }
   const ds=elt('section'); ds.append(elt('h3','Staff directory'));container.append(ds);
   if(!directory.length)ds.append(elt('p','No staff records available.'));
   for(const row of directory){
     const item=elt('article');item.append(elt('strong',row.display_name),elt('p',row.staff_role.replaceAll('_',' ')+(row.department?' · '+row.department:'')));
     if(hr){
       const edit=elt('form'), name=field(edit,'Name','input',{required:true,maxLength:120,value:row.display_name}), dept=field(edit,'Department','input',{maxLength:120,value:row.department||''});
       submit(edit,'Save staff details',async()=>{const written=await read('school_staff_directory?'+query+'&user_id=eq.'+encodeURIComponent(row.user_id),'PATCH',{display_name:name.value.trim(),department:dept.value.trim()||null});if(written?.length!==1)throw new Error();await refresh('Saved.');});item.append(edit);
     }ds.append(item);
   }
   const ls=elt('section');ls.append(elt('h3','Leave requests'));container.append(ls);
   if(!leaves.length)ls.append(elt('p','No leave requests available.'));
   for(const row of leaves){
     const who=directory.find(x=>x.user_id===row.employee_id)?.display_name;
     const item=elt('article'), state=byId.get(row.id)?.decision;
     item.append(elt('strong',who||'Staff member'),elt('p',row.starts_on+' to '+row.ends_on+' · '+row.category+' · '+(state||'pending')));
     if(hr && !state && row.employee_id!==userId){
       const form=elt('form'), decision=choices(form,'Decision',['approved','rejected']);
       submit(form,'Save decision',async()=>{await read('school_leave_decisions','POST',{school_id:schoolId,request_id:row.id,decision:decision.value});await refresh('Decision saved.');});item.append(form);
     }
     ls.append(item);
   }
 }catch{status.textContent='Staff or leave could not be loaded for this school.';}
}
