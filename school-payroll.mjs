export async function mountPayroll(root,{api,rpc,schoolId,canPrepare=false,canApprove=false}) {
 const el=(tag,text)=>{const v=document.createElement(tag);if(text!==undefined)v.textContent=text;return v};
 const heading=el('h2',canPrepare?'Payroll preparation':'My payslips'),state=el('p','Loading payroll…'),view=el('section');
 state.setAttribute('role','status');
 root.replaceChildren(heading,el('p','Internal records only. Approving a payroll does not pay staff or calculate taxes.'),state,view);
 const encode=encodeURIComponent, base='/rest/v1/', scope='school_id=eq.'+encode(schoolId);
 const money=(x,c)=>{const f=new Intl.NumberFormat(undefined,{style:'currency',currency:c});return f.format(Number(x)/10**f.resolvedOptions().maximumFractionDigits)};
 const renderWait=async fn=>{state.textContent='Saving…';try{await fn();await refresh();state.textContent='Saved.';}catch{state.textContent='Could not save. Check the entries and your permissions.'}};
 function form(fields,caption,fn){
  const f=el('form');for(const [name,title,type,options,preset] of fields){
   const l=el('label',title+' '),i=el(options?'select':'input');i.name=name;i.required=true;
   if(options){for(const [key,label] of options){const o=el('option',label);o.value=key;i.append(o);}}
   else{i.type=type;if(type==='number'){i.min='0';i.max='1000000000000';i.step='1';}if(preset!==undefined)i.value=preset;}
   l.append(i);f.append(l);
  }
  const b=el('button',caption);b.type='submit';f.append(b);
  f.addEventListener('submit',e=>{e.preventDefault();const v=Object.fromEntries(new FormData(f));b.disabled=true;void renderWait(()=>fn(v)).finally(()=>b.disabled=false);});
  return f;
 }
 async function refresh(){
  const runs=await api(base+'school_payroll_runs?'+scope+'&order=starts_on.desc&limit=30');
  const list=el('section');
  if(canPrepare)list.append(form([['start','Period start','date'],['end','Period end (inclusive)','date'],['currency','Currency code','text',null,'GBP']],
   'Open payroll period',v=>rpc('schools_open_payroll',{p_school_id:schoolId,p_starts_on:v.start,p_ends_on:v.end,p_currency:v.currency.trim().toUpperCase()})));
  if(!runs.length)list.append(el('p',canPrepare?'No payroll periods.':'No approved payslips.'));
  for(const r of runs){
   const panel=el('details'),summary=el('summary',r.starts_on+' to '+r.ends_on+' · '+r.status),detail=el('div');
   panel.append(summary,detail);list.append(panel);
   panel.addEventListener('toggle',async()=>{
    if(!panel.open)return;
    detail.replaceChildren(el('p','Loading…'));
    try{
     const rows=await api(base+'school_payroll_lines?'+scope+'&run_id=eq.'+encode(r.id)+'&order=employee_name.asc&limit=100');
     detail.replaceChildren();
     if(!rows.length)detail.append(el('p','No payroll lines.'));
     for(const row of rows)detail.append(el('p',row.employee_name+' · Gross '+money(row.gross_minor,r.currency)+' · Deductions '+money(row.deductions_minor,r.currency)+' · Net '+money(row.net_minor,r.currency)));
     if(r.status==='draft'&&canPrepare){
      const options=await rpc('schools_payroll_staff_options',{p_school_id:schoolId,p_query:''});
      if(options.length)detail.append(form([['employee','Employee',null,options.map(x=>[x.user_id,x.display_name])],['gross','Gross in minor units','number'],['deductions','Deductions in minor units','number']],
      'Save payroll line',v=>rpc('schools_save_payroll_line',{p_school_id:schoolId,p_run_id:r.id,p_employee_id:v.employee,p_gross_minor:Number(v.gross),p_deductions_minor:Number(v.deductions)})));
      else detail.append(el('p','Add staff to the HR directory before preparing payroll.'));
     }
     if(r.status==='draft'&&canApprove&&rows.length){
      detail.append(form([['confirm','Type APPROVE to freeze the period','text']],'Approve and freeze payroll',v=>{
       if(v.confirm!=='APPROVE')throw Error('Confirmation required');
       return rpc('schools_approve_payroll',{p_school_id:schoolId,p_run_id:r.id});
      }));
     }
    }catch{detail.replaceChildren(el('p','Could not load this payroll period.'));}
   });
  }
  view.replaceChildren(list);
 }
 try{await refresh();state.textContent='';}
 catch{state.textContent='Could not load payroll for this school.';}
}
