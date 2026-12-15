// Mount with the authenticated workspace API; caller remounts on user/school changes.
export async function mountMembershipPlans(root,{api,rpc,platform=false,schoolId=null}) {
 const make=(tag,text)=>{const element=document.createElement(tag);if(text!==undefined)element.textContent=text;return element};
 const title=make('h2',platform?'Membership plans':'School membership');
 const info=make('p','Membership records only. This section does not charge or collect payments.');
 const feedback=make('p','Loading…'),content=make('section');feedback.setAttribute('role','status');
 root.replaceChildren(title,info,feedback,content);
 const describe=p=>{
   const fmt=new Intl.NumberFormat(undefined,{style:'currency',currency:p.currency});
   const major=Number(p.price_minor)/10**fmt.resolvedOptions().maximumFractionDigits;
   return fmt.format(major)+' '+p.billing_interval;
 };
 const addAction=(parent,text,act)=>{
   const b=make('button',text);b.type='button';parent.append(b);
   b.addEventListener('click',async()=>{
     b.disabled=true;feedback.textContent='Saving…';
     try{await act();await refresh();feedback.textContent='Saved.';}
     catch{feedback.textContent='Could not save. Check the details and your permissions.';}
     finally{b.disabled=false;}
   });
 };
 const form=(fields,label,submit)=>{
   const f=make('form');
   for(const def of fields){
     const [name,text,type,opts,value]=def,l=make('label',text+' '),i=make(opts?'select':'input');
     i.name=name;i.required=type!=='checkbox';
     if(!opts)i.type=type;if(type==='number'){i.min='0';i.max='1000000000000';i.step='1';}
     if(opts)for(const [id,label] of opts){const o=make('option',label);o.value=id;i.append(o);}
     if(value!==undefined)i.value=value;
     l.append(i);f.append(l);
   }
   const b=make('button',label);b.type='submit';f.append(b);
   f.addEventListener('submit',async e=>{
    e.preventDefault();b.disabled=true;feedback.textContent='Saving…';
    try{await submit(Object.fromEntries(new FormData(f)));await refresh();feedback.textContent='Saved.';}
    catch{feedback.textContent='Could not save. Check dates, permissions, and existing assignments.';}
    finally{b.disabled=false;}
   });
   return f;
 };
 const planForm=p=>form([
   ['name','Name','text',null,p?.name],
   ['interval','Billing interval',null,[['monthly','Monthly'],['yearly','Yearly']],p?.billing_interval],
   ['price','Price in minor units','number',null,p?.price_minor],
   ['currency','Currency code','text',null,p?.currency??'GBP'],
   ['features','Included features, separated by semicolons','text',null,p?.features?.join('; ')]
  ],p?'Save draft':'Create draft',v=>rpc('schools_save_plan',{p_name:v.name,p_billing_interval:v.interval,p_price_minor:Number(v.price),
   p_currency:v.currency.trim().toUpperCase(),p_features:v.features.split(';').map(x=>x.trim()).filter(Boolean),p_plan_id:p?.id??null}));
 function showAssignments(items){
   if(!items.length)return make('p','No plan assignments.');
   const list=make('ul');
   for(const a of items){list.append(make('li',a.plan_name+' · '+describe(a)+' · '+a.starts_on+' to '+a.ends_on+' (end date excluded)'+(a.trial?' · Trial':'')));}
   return list;
 }
 async function refresh(){
   const pane=make('div');
   if(!platform){
     if(!schoolId)throw Error('Missing school');
     const items=await api('/rest/v1/school_plan_assignments?school_id=eq.'+encodeURIComponent(schoolId)+'&order=starts_on.desc&limit=100');
     const current=await rpc('schools_current_plan',{p_school_id:schoolId});
     pane.append(make('h3','Current entitlement'),showAssignments(current),make('h3','Assignment history'),showAssignments(items));
   } else{
     const plans=await rpc('schools_list_plans',{});
     pane.append(make('h3','Catalog'),planForm(null));
     for(const p of plans){
      const card=make('article');card.append(make('h4',p.name),make('p',p.status+' · '+describe(p)),
      make('p',(p.features??[]).join(' · ')));
      if(p.status==='draft'){card.append(planForm(p));addAction(card,'Activate '+p.name,()=>rpc('schools_set_plan_status',{p_plan_id:p.id,p_status:'active'}));}
      if(p.status!=='archived')addAction(card,'Archive '+p.name,()=>rpc('schools_set_plan_status',{p_plan_id:p.id,p_status:'archived'}));
      pane.append(card);
     }
     if(schoolId){
      const active=plans.filter(p=>p.status==='active').map(p=>[p.id,p.name]), items=await rpc('schools_list_plan_assignments',{p_school_id:schoolId});
      pane.append(make('h3','Selected school assignments'),showAssignments(items));
      if(active.length)pane.append(form([['plan','Active plan',null,active],['start','Start date','date'],['end','End date (excluded)','date'],['trial','Trial entitlement','checkbox']],
       'Assign plan',v=>rpc('schools_assign_plan',{p_school_id:schoolId,p_plan_id:v.plan,p_starts_on:v.start,p_ends_on:v.end,p_trial:v.trial==='on'})));
     }else{pane.append(make('p','Select a school in the platform controls to assign a plan.'));}
   }
   content.replaceChildren(pane);
 }
 try{await refresh();feedback.textContent='';}
 catch{feedback.textContent='Unable to load membership information for this account.';}
}
