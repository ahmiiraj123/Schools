const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fmt=(v,c)=>new Intl.NumberFormat(undefined,{style:'currency',currency:c||'GBP'}).format(Number(v)/100);
const method=m=>({cash:'Cash',bank_transfer:'Bank transfer',card_external:'Card paid elsewhere',card:'Card'}[m]||m);
const state=s=>({paid:'Paid','part-paid':'Part-paid',unpaid:'Unpaid'}[s]||s);
const each=a=>Array.isArray(a)?a:[];
function localMonth(zone){
 const d=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:zone||'UTC',year:'numeric',month:'2-digit'}).formatToParts(new Date()).map(x=>[x.type,x.value]));
 return d.year+'-'+d.month;
}
function nextMonth(month){const d=new Date(month+'-01T00:00:00Z');d.setUTCMonth(d.getUTCMonth()+1);return d.toISOString().slice(0,7);}
export function moneyMinor(input,allowZero=false){
 const v=String(input??'').trim();if(!/^\d{1,8}(\.\d{1,2})?$/.test(v))return null;
 const [whole,frac='']=v.split('.');const n=Number(whole)*100+Number(frac.padEnd(2,'0'));
 return n>1000000000||(!allowZero&&n===0)?null:n;
}
export async function mountClassMonthlyFee(root,{active,load,save,errorText}){
 let busy=false;
 async function render(notice=''){
  const info=await load();if(!active())return;
  const m=localMonth(info.zone),currency=info.currency||'GBP';
  const rates=each(info.rates),cur=rates.find(r=>r.starts_month<=m+'-01');
  root.innerHTML='<h2>Monthly class fee</h2><p>'+ (cur?.amount_minor>0?'Current rate: '+esc(fmt(cur.amount_minor,cur.currency))+' per student.':'No automatic fee is active for this class.')+'</p>'+
   '<form data-rate-form><label>Monthly fee ('+esc(currency)+')<input name="amount" type="number" min="0" max="10000000" step="0.01" required value="'+esc(cur?(cur.amount_minor/100).toFixed(2):'')+'"></label>'+
   '<label>Start month<input name="month" type="month" min="'+esc(m)+'" value="'+esc(nextMonth(m))+'" required></label>'+
   '<p class="muted">A student joining mid-month is billed the full fee. Start in a future month to avoid duplicating manually issued tuition. Zero switches off new automatic bills from the selected month. Existing invoices do not change.</p>'+
   '<label><input type="checkbox" required> Save this billing rate and generate bills when it takes effect</label><button class="action" type="submit">Save monthly rate</button></form>'+
   (rates.some(r=>r.starts_month>m+'-01')?'<details><summary>Scheduled rates</summary><ul>'+rates.filter(r=>r.starts_month>m+'-01').map(r=>'<li>'+esc(r.starts_month.slice(0,7))+' · '+esc(fmt(r.amount_minor,r.currency))+'</li>').join('')+'</ul></details>':'')+
   '<p role="status" data-rate-status>'+esc(notice)+'</p>';
  const f=root.querySelector('form'),status=root.querySelector('[data-rate-status]'),b=f.querySelector('button');
  f.addEventListener('submit',async e=>{
   e.preventDefault();if(busy||!active())return;
   const amount=moneyMinor(f.elements.amount.value,true);if(amount===null){status.textContent='Enter a valid amount.';return;}
   busy=true;b.disabled=true;status.textContent='Saving monthly fee…';
   try{const n=await save(f.elements.month.value+'-01',amount);if(active())await render(n?'Rate saved. '+n+' current-month bills created.':'Monthly fee saved.');}
   catch(e){if(active())status.textContent=errorText(e);}
   finally{busy=false;b.disabled=false;}
  });
 }
 try{await render();}catch(e){if(active())root.textContent=errorText(e);}
}
export function monthlyFeeRows(rows){
 return rows.map(r=>'<tr><td>'+esc(r.billing_month?.slice(0,7))+'</td><td>'+esc(r.student_name||'Student')+(r.class_name?'<br><small>'+esc(r.class_name)+'</small>':'')+
  '</td><td>'+esc(fmt(r.amount_minor,r.currency))+(each(r.additions).length?'<details><summary>Fee breakdown</summary><div>Tuition: '+esc(fmt(r.tuition_minor,r.currency))+'</div>'+
  each(r.additions).map(x=>'<div>'+esc(x.label)+' ('+esc(x.kind)+'): '+esc(fmt(x.amount_minor,r.currency))+'</div>').join('')+'</details>':'')+
  '</td><td>'+esc(state(r.state))+'<br><small>'+esc(fmt(r.outstanding_minor,r.currency))+' due</small></td>'+
  '<td>'+(each(r.payments).length?each(r.payments).map(p=>'<div>'+esc(method(p.method))+' · '+esc(fmt(p.amount_minor,r.currency))+'<br><small>'+esc(p.date?.slice(0,10))+'</small></div>').join(''):'—')+
  '</td><td><button type="button" class="quiet" data-monthly-invoice="'+esc(r.id)+'">Receipts / payment</button></td></tr>').join('');
}
export async function mountMonthlyFeeReport(root,{active,staff,students,zone,currency,remember,read,add,openInvoice,errorText}){
 let page=0,seq=0,rows=[],busy=false,request=null;
 const currentMonth=localMonth(zone);
 root.innerHTML='<h2>Monthly fees</h2><form data-fee-filters class="row"><label>Month<input type="month" name="month"></label>'+
  '<label>Status<select name="status"><option value="all">All statuses</option><option value="paid">Paid</option><option value="part-paid">Part-paid</option><option value="unpaid">Unpaid</option></select></label>'+
  '<button type="submit" class="quiet">Apply filters</button><button type="button" class="quiet" data-all-months>All months</button></form>'+
  '<div data-fee-results></div><p role="status" data-monthly-status></p>'+
  (staff&&students.length?'<details><summary>Add a fine or expense to the next bill</summary><form data-add-to-fee>'+
   '<label>Student<select name="student" required><option value="">Choose a student</option>'+students.map(s=>'<option value="'+esc(s.id)+'">'+esc(s.display_name)+'</option>').join('')+'</select></label>'+
   '<label>Type<select name="kind"><option value="fine">Fine</option><option value="expense">Other expense</option></select></label>'+
   '<label>Description<input name="label" maxlength="120" required></label><label>Amount ('+esc(currency||'GBP')+')<input name="amount" type="number" min="0.01" step="0.01" max="10000000" required></label>'+
   '<p class="muted">This is added to the next unissued monthly bill at or after '+esc(nextMonth(currentMonth))+'. It does not change an existing invoice.</p>'+
   '<label><input type="checkbox" required> Apply this extra charge to the next bill</label><button class="action" type="submit">Queue charge</button><p role="status" data-extra-status></p></form></details>':'');
 const f=root.querySelector('[data-fee-filters]'),box=root.querySelector('[data-fee-results]'),status=root.querySelector('[data-monthly-status]');
 f.elements.month.value=remember?.month??(staff?currentMonth:'');f.elements.status.value=remember?.status??'all';
 async function render(){
  const n=++seq,month=f.elements.month.value||null;status.textContent='Loading monthly bills…';box.replaceChildren();
  try{
   if(remember){remember.month=month??'';remember.status=f.elements.status.value;}
   const result=await read(month?month+'-01':null,f.elements.status.value,page*50);
   if(!active()||n!==seq)return;
   rows=each(result).slice(0,50);
   status.textContent='';
   box.innerHTML=(rows.length?'<div class="scroll"><table class="table"><thead><tr><th>Month</th><th>Student</th><th>Billed</th><th>Status</th><th>Payments</th><th></th></tr></thead><tbody>'+monthlyFeeRows(rows)+'</tbody></table></div>':'<p>No monthly bills match this view. Existing manual invoices are below.</p>')+
    '<div class="row">'+(page?'<button type="button" class="quiet" data-prev-monthly>Previous</button>':'')+(each(result).length>50?'<button type="button" class="quiet" data-next-monthly>Next</button>':'')+'</div>';
  }catch(e){if(active()&&n===seq)status.textContent=errorText(e);}
 }
 f.addEventListener('submit',e=>{e.preventDefault();page=0;void render();});
 f.querySelector('[data-all-months]').addEventListener('click',()=>{f.elements.month.value='';page=0;void render();});
 box.addEventListener('click',e=>{
  const b=e.target.closest('button');if(!active()||!b)return;
  if(b.hasAttribute('data-prev-monthly')){page=Math.max(0,page-1);void render();}
  if(b.hasAttribute('data-next-monthly')){page++;void render();}
  if(b.dataset.monthlyInvoice){const row=rows.find(x=>x.id===b.dataset.monthlyInvoice);if(row)openInvoice(row);}
 });
 const extra=root.querySelector('[data-add-to-fee]');
 extra?.addEventListener('submit',async e=>{
  e.preventDefault();if(!active()||busy)return;
  const fields=Object.fromEntries(new FormData(extra)),n=moneyMinor(fields.amount),submit=extra.querySelector('button'),msg=extra.querySelector('[data-extra-status]');
  if(!n){msg.textContent='Enter a positive amount.';return;}
  const data={p_student_id:fields.student,p_kind:fields.kind,p_label:fields.label,p_amount_minor:n},key=JSON.stringify(data);
  if(request?.key!==key)request={key,id:crypto.randomUUID()};
  busy=true;submit.disabled=true;
  try{await add({...data,p_request_id:request.id});if(active()){extra.reset();request=null;msg.textContent='Queued for the next monthly bill.';}}
  catch(e){if(active())msg.textContent=errorText(e);}
  finally{busy=false;submit.disabled=false;}
 });
 await render();
}
