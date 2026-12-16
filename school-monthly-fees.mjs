import {chargeUnits,currencyDigits,formatBillingMoney} from './school-billing-money.mjs?v=1';
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fmt=(v,c,d)=>formatBillingMoney(v,c,d);
const stepFor=c=>String(10**-currencyDigits(c));
const method=m=>({cash:'Cash',bank_transfer:'Bank transfer',card_external:'Card paid elsewhere',card:'Card'}[m]||m);
const state=s=>({paid:'Paid','part-paid':'Part-paid',unpaid:'Unpaid'}[s]||s);
const each=a=>Array.isArray(a)?a:[];
function localMonth(zone){
 const d=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:zone||'UTC',year:'numeric',month:'2-digit'}).formatToParts(new Date()).map(x=>[x.type,x.value]));
 return d.year+'-'+d.month;
}
function nextMonth(month){const d=new Date(month+'-01T00:00:00Z');d.setUTCMonth(d.getUTCMonth()+1);return d.toISOString().slice(0,7);}
export function moneyMinor(input,allowZero=false,currency='GBP'){
 const n=chargeUnits(input,currency,allowZero);
 return n===null||n>1000000000?null:n;
}
export function classRateMarkup({amountMinor,currency='GBP',notice=''}) {
 const configured=Number.isInteger(amountMinor)&&amountMinor>0;
 return '<div class="class-fee-title"><h2>Monthly class fee</h2><span class="class-fee-state">'+
  (configured?esc(fmt(amountMinor,currency))+' per student / month':'Not set')+'</span></div>'+
  '<form data-rate-form class="class-fee-form"><label for="class-rate-amount">Amount ('+esc(currency)+')</label>'+
  '<div class="class-fee-control"><input id="class-rate-amount" name="amount" type="number" inputmode="decimal" min="0" max="10000000" step="'+stepFor(currency)+'" required placeholder="0"'+
  (Number.isInteger(amountMinor)?' value="'+esc((amountMinor/10**currencyDigits(currency)).toFixed(currencyDigits(currency)))+'"':'')+'>'+
  '<button class="action" type="submit">Save fee</button></div>'+
  '<p class="muted">Applies to new bills from this month. Existing bills stay unchanged. Enter 0 to stop new bills.</p></form>'+
  '<p role="status" data-rate-status'+(notice?'':' hidden')+'>'+esc(notice)+'</p>';
}
export async function mountClassMonthlyFee(root,{active,load,save,errorText}){
 let busy=false;
 async function render(notice=''){
  const info=await load();if(!active())return;
  const m=localMonth(info.zone),currency=info.currency||'GBP';
  const cur=each(info.rates).find(r=>r.starts_month<=m+'-01');
  root.innerHTML=classRateMarkup({amountMinor:cur?.amount_minor==null?null:Number(cur.amount_minor),currency,notice});
  const f=root.querySelector('form'),status=root.querySelector('[data-rate-status]'),b=f.querySelector('button');
  f.addEventListener('submit',async e=>{
   e.preventDefault();if(busy||!active())return;
   const amount=moneyMinor(f.elements.amount.value,true,currency);
   status.hidden=false;
   if(amount===null){status.textContent='Enter a valid amount.';return;}
   busy=true;b.disabled=true;status.textContent='Saving fee…';
   try{const n=await save(amount);if(active())await render(amount===0?'New bills are off for this class.':n?'Fee saved. '+n+' new bills created.':'Monthly fee saved.');}
   catch(e){if(active())status.textContent=errorText(e);}
   finally{busy=false;b.disabled=false;}
  });
 }
 try{await render();}catch(e){if(active())root.textContent=errorText(e);}
}
export function monthlyFeeRows(rows){
 return rows.map(r=>'<tr><td>'+esc(r.billing_month?.slice(0,7))+'</td><td>'+esc(r.student_name||'Student')+(r.class_name?'<br><small>'+esc(r.class_name)+'</small>':'')+
  '</td><td>'+esc(fmt(r.amount_minor,r.currency,r.minor_digits))+(each(r.additions).length?'<details><summary>Fee breakdown</summary><div>Tuition: '+esc(fmt(r.tuition_minor,r.currency,r.minor_digits))+'</div>'+
  each(r.additions).map(x=>'<div>'+esc(x.label)+' ('+esc(x.kind)+'): '+esc(fmt(x.amount_minor,r.currency,r.minor_digits))+'</div>').join('')+'</details>':'')+
  '</td><td>'+esc(state(r.state))+'<br><small>'+esc(fmt(r.outstanding_minor,r.currency,r.minor_digits))+' due</small></td>'+
  '<td>'+(each(r.payments).length?each(r.payments).map(p=>'<div>'+esc(method(p.method))+' · '+esc(fmt(p.amount_minor,r.currency,r.minor_digits))+'<br><small>'+esc(p.date?.slice(0,10))+'</small></div>').join(''):'—')+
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
   '<label>Description<input name="label" maxlength="120" required></label><label>Amount ('+esc(currency||'GBP')+')<input name="amount" type="number" min="'+stepFor(currency)+'" step="'+stepFor(currency)+'" max="10000000" required></label>'+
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
  const fields=Object.fromEntries(new FormData(extra)),n=moneyMinor(fields.amount,false,currency),submit=extra.querySelector('button'),msg=extra.querySelector('[data-extra-status]');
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
