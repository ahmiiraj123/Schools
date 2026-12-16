const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const text=x=>typeof x==='string'?x:'';
const length=x=>Array.from(x).length;
const control=/[\u0000-\u001f\u007f-\u009f]/;
export function validateTeacherProfile(preferred,phone,bio){
 const n=text(preferred).trim(),p=text(phone).trim(),b=text(bio).replaceAll('\r\n','\n').trim();
 if(length(n)>100||control.test(n))return {error:'Enter a preferred name of up to 100 characters, or leave it blank.'};
 if(p&&(length(p)>40||!/^\+?[0-9() .-]+$/.test(p)||!/^\d{5,15}$/.test(p.replace(/[^0-9]/g,''))))
  return {error:'Enter a phone number with 5–15 digits, or leave it blank.'};
 if(length(b)>500||control.test(b.replace(/[\n\t]/g,'')))return {error:'Enter a short bio of up to 500 characters, or leave it blank.'};
 return {p_preferred_name:n||null,p_contact_phone:p||null,p_bio:b||null};
}

export async function mountTeacherMyProfile(root,{schoolId,url,key,token,getToken=()=>token}){
 const doc=root.ownerDocument;
 const el=(tag,label)=>{const n=doc.createElement(tag);if(label!==undefined)n.textContent=label;return n;};
 const section=el('section'),status=el('p','Loading your profile…');
 status.setAttribute('role','status');
 section.append(el('h2','My teacher profile'),status);root.replaceChildren(section);
 const mounted=()=>root.isConnected!==false&&root.contains(section);
 const rpc=async (path,body)=>{
  const live=await getToken();
  if(!live||!mounted())throw Error('No active profile session');
  const response=await fetch(new URL('/rest/v1/rpc/'+path,url),{method:'POST',credentials:'omit',cache:'no-store',
   headers:{apikey:key,Authorization:'Bearer '+live,'Content-Type':'application/json'},
   body:JSON.stringify({p_school_id:schoolId,...body})});
  if(!response.ok)throw Error('Profile unavailable');
  const value=await response.json();
  if(!value||value.role!=='teacher')throw Error('Profile unavailable');
  return value;
 };
 if(!uuid.test(schoolId||'')){status.textContent='Select your school to view this profile.';return;}
 let profile;
 try{profile=await rpc('schools_my_teacher_profile',{});}
 catch{if(mounted())status.textContent='Could not load your teacher profile. Check your school access and try again.';return;}
 if(!mounted())return;
 status.textContent='';
 const facts=el('dl');
 const value=(title,observed)=>facts.append(el('dt',title),el('dd',observed||'Not available'));
 value('Login email',profile.login_email);value('Role','Teacher');
 if(profile.official_display_name)value('School staff name',profile.official_display_name);
 section.append(facts,el('h3','Personal details'),el('p','These optional details do not change your login, school staff record, access, or class assignments.'));
 const form=el('form');form.className='form-grid';
 const field=(label,name,tag,options)=>{
  const parent=el('label',label+' ');
  const input=Object.assign(el(tag),{name},options);
  parent.append(input);form.append(parent);return input;
 };
 const preferred=field('Preferred name','preferred_name','input',{value:text(profile.preferred_name),maxLength:100,autocomplete:'nickname',type:'text'});
 const phone=field('Contact phone','contact_phone','input',{value:text(profile.contact_phone),maxLength:40,autocomplete:'tel',type:'tel'});
 const bio=field('Short bio','bio','textarea',{value:text(profile.bio),maxLength:500,rows:4});
 const save=el('button','Save profile'),feedback=el('p');save.type='submit';feedback.setAttribute('role','status');
 form.append(save,feedback);section.append(form);
 form.addEventListener('submit',async event=>{
  event.preventDefault();if(!mounted()||save.disabled)return;
  const fields=validateTeacherProfile(preferred.value,phone.value,bio.value);
  if(fields.error){feedback.textContent=fields.error;return;}
  save.disabled=preferred.disabled=phone.disabled=bio.disabled=true;feedback.textContent='Saving your profile…';
  try{
   const saved=await rpc('schools_save_my_teacher_profile',fields);
   if(!mounted())return;
   preferred.value=text(saved.preferred_name);phone.value=text(saved.contact_phone);bio.value=text(saved.bio);
   feedback.textContent='Profile saved.';
  }catch{if(mounted())feedback.textContent='Could not save your profile. Check your school access and try again.';}
  finally{if(mounted())save.disabled=preferred.disabled=phone.disabled=bio.disabled=false;}
 });
}
