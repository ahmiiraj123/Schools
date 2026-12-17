export function payrollRuleGross(rateMinor,completedUnits,max=1000000000000) {
 const raw=String(completedUnits??'').trim();
 if(!/^\d{1,8}$/.test(raw)||!Number.isSafeInteger(Number(rateMinor))||Number(rateMinor)<=0)return null;
 const total=Number(rateMinor)*Number(raw);
 return Number.isSafeInteger(total)&&total<=max?total:null;
}
export async function mountPayroll(root,{api,rpc,schoolId,canPrepare=false,canApprove=false,mountPayRules=null}) {
 const el=(tag,text)=>{const v=document.createElement(tag);if(text!==undefined)v.textContent=text;return v};
 const state=el('p','Loading payroll…'),view=el('section'),runsPanel=el('section');
 state.setAttribute('role','status');
 runsPanel.append(el('h2',canPrepare?'Pay runs':'My payslips'),el('p','Internal records only. Approving a payroll does not pay staff or calculate taxes.'),state,view);
 let selected='runs',generation=0,runsLoaded=false;
 const hasCatalog=canPrepare&&typeof mountPayRules==='function';
 const rulesPane=el('section'),nav=el('div'),rulesBtn=el('button','Pay rules'),runsBtn=el('button','Pay runs');
 if(hasCatalog){
  nav.className='row';nav.setAttribute('role','group');nav.setAttribute('aria-label','Payroll sections');
  for(const b of [rulesBtn,runsBtn]){b.type='button';b.className='quiet';}
  nav.append(rulesBtn,runsBtn);
  rulesBtn.addEventListener('click',()=>{if(selected!=='rules')void switchView('rules');});
  runsBtn.addEventListener('click',()=>{if(selected!=='runs')void switchView('runs');});
  root.replaceChildren(nav,rulesPane,runsPanel);
 }else root.replaceChildren(runsPanel);
 async function switchView(next){
  const n=++generation;selected=next;
  rulesBtn.setAttribute('aria-pressed',String(next==='rules'));runsBtn.setAttribute('aria-pressed',String(next==='runs'));
  rulesPane.hidden=next!=='rules';runsPanel.hidden=next!=='runs';
  if(next==='rules'){
   const current=()=>n===generation&&selected==='rules'&&root.isConnected&&rulesPane.isConnected;
   rulesPane.textContent='Loading pay rules…';
   try{await mountPayRules(rulesPane,current);}catch{if(current())rulesPane.textContent='Could not load pay rules. Reopen this panel to retry.';}
  }else{
   rulesPane.replaceChildren();
   if(!runsLoaded)await loadRuns();
  }
 }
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
 function payRuleCalculator(editor,run){
  const employee=editor.querySelector('[name=employee]'),gross=editor.querySelector('[name=gross]');
  if(!employee||!gross)return;
  const region=el('section'),note=el('p'),controls=el('div');note.setAttribute('role','status');
  region.append(note,controls);editor.insertBefore(region,editor.querySelector('[type=submit]'));
  let generation=0,currentRule=null;
  async function check(){
   const id=employee.value,n=++generation;currentRule=null;controls.replaceChildren();note.textContent='';
   if(!id)return;
   try{
    const rule=await rpc('schools_teacher_pay_rule',{p_school_id:schoolId,p_teacher_id:id});
    if(!editor.isConnected||n!==generation)return;
    if(rule?.configured!==true||!['per_day','per_period'].includes(rule.basis))return;
    if(rule.currency!==run.currency){note.textContent='This teacher’s rate uses '+rule.currency+'. Open payroll in that currency to use it.';return;}
    currentRule=rule;
    const unit=rule.basis==='per_day'?'day':'period',digits=Number(rule.minor_digits);
    const amount=new Intl.NumberFormat(undefined,{style:'currency',currency:rule.currency,
     minimumFractionDigits:digits,maximumFractionDigits:digits}).format(Number(rule.rate_minor)/10**digits);
    note.textContent='Configured rate: '+amount+' per '+unit+'. Enter the approved number of payable '+unit+'s.';
    const label=el('label','Payable '+unit+'s'),units=el('input'),use=el('button','Use calculated gross');
    units.type='number';units.min='0';units.step='1';units.inputMode='numeric';use.type='button';use.className='quiet';label.append(units);controls.append(label,use);
    use.addEventListener('click',()=>{
     if(!editor.isConnected||n!==generation||currentRule!==rule||employee.value!==id)return;
     const computed=payrollRuleGross(rule.rate_minor,units.value);
     if(computed===null){note.textContent='Enter a valid whole number of payable '+unit+'s.';return;}
     gross.value=String(computed);note.textContent='Gross amount filled in. Review the payroll line before saving.';
    });
   }catch{if(editor.isConnected&&n===generation)note.textContent='No accessible teacher pay rule. You can enter gross pay manually.';}
  }
  employee.addEventListener('change',()=>{gross.value='';void check();});void check();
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
      if(options.length){
       const editor=form([['employee','Employee',null,options.map(x=>[x.user_id,x.display_name])],['gross','Gross in minor units','number'],['deductions','Deductions in minor units','number']],
        'Save payroll line',v=>rpc('schools_save_payroll_line',{p_school_id:schoolId,p_run_id:r.id,p_employee_id:v.employee,p_gross_minor:Number(v.gross),p_deductions_minor:Number(v.deductions)}));
       detail.append(editor);
       if(mountPayRules)payRuleCalculator(editor,r);
      }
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
 async function loadRuns(){
  try{await refresh();runsLoaded=true;state.textContent='';}
  catch{state.textContent='Could not load payroll for this school.';}
 }
 if(hasCatalog)await switchView('rules');else await loadRuns();
}
