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
function studentFeeMonth(month){
 const value=String(month??'').slice(0,7);
 if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(value))return 'Monthly bill';
 return new Intl.DateTimeFormat('en',{month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(value+'-01T00:00:00Z'));
}
const cents=value=>value!=null&&value!==''&&Number.isSafeInteger(Number(value))?Number(value):null;
const pays=r=>cents(r.paid_minor)??(cents(r.amount_minor)!==null&&cents(r.outstanding_minor)!==null?cents(r.amount_minor)-cents(r.outstanding_minor):null);
const totalFields=r=>[cents(r.amount_minor),pays(r),cents(r.outstanding_minor)];
const feeAmt=(n,c,d)=>n===null?'—':esc(fmt(n,c,d));
const balanceLabels=['Total billed','Net paid','Balance due'];
function feeAmounts(values,c,d){
 return '<dl class="student-fees-amounts">'+values.map((n,i)=>'<div><dt>'+balanceLabels[i]+'</dt><dd>'+feeAmt(n,c,d)+'</dd></div>').join('')+'</dl>';
}
export function studentMonthlyFeeMarkup(rows){
 if(!rows.length)return '<p class="student-fees-empty">No monthly bills match these filters. Check other invoices and receipts below.</p>';
 const currencies=new Map();
 for(const row of rows){
  const key=JSON.stringify([row.currency,row.minor_digits]), values=totalFields(row);
  const current=currencies.get(key)??{currency:row.currency,digits:row.minor_digits,sums:[0,0,0]};
  current.sums=current.sums.map((v,i)=>v===null||values[i]===null||!Number.isSafeInteger(v+values[i])?null:v+values[i]);currencies.set(key,current);
 }
 const totals='<section class="student-fees-summary"><h3>Totals for bills shown</h3>'+[...currencies.values()].map(t=>'<div class="student-fees-currency"><span>'+esc(t.currency)+'</span>'+feeAmounts(t.sums,t.currency,t.digits)+'</div>').join('')+'</section>';
 const cards=rows.map(r=>{
  const kind=['paid','part-paid','unpaid'].includes(r.state)?r.state:'unknown';
  const label=r.label||'Monthly school fee';
  const breakdown=each(r.additions).length?'<details><summary>Fee breakdown</summary><p>Tuition: '+feeAmt(cents(r.tuition_minor),r.currency,r.minor_digits)+'</p><ul>'+each(r.additions).map(x=>'<li>'+esc(x.label)+' ('+esc(x.kind)+'): '+feeAmt(cents(x.amount_minor),r.currency,r.minor_digits)+'</li>').join('')+'</ul></details>':'';
  const payments=each(r.payments).length?'<details><summary>Recorded payments ('+each(r.payments).length+')</summary><ul>'+each(r.payments).map(p=>'<li>'+esc(method(p.method))+' · '+feeAmt(cents(p.amount_minor),r.currency,r.minor_digits)+(p.date?' <time>'+esc(p.date.slice(0,10))+'</time>':'')+'</li>').join('')+'</ul></details>':'';
  return '<article class="student-fees-bill"><header><div><p>'+esc(studentFeeMonth(r.billing_month))+'</p><h3>'+esc(label)+'</h3></div><span class="student-fees-status" data-fee-state="'+kind+'">'+esc(state(r.state)||'Status unavailable')+'</span></header>'+
   feeAmounts(totalFields(r),r.currency,r.minor_digits)+breakdown+payments+
   '<button type="button" class="quiet" data-monthly-invoice="'+esc(r.id)+'">Invoice / payment options</button></article>';
 }).join('');
 return totals+'<div class="student-fees-bills">'+cards+'</div>';
}
function prepareStudentFees(root){
 const doc=root.ownerDocument;
 if(!doc.querySelector('link[data-student-fees-style]')){
  const css=doc.createElement('link');css.rel='stylesheet';css.href='./school-student-fees-style.css?v=1';css.dataset.studentFeesStyle='';doc.head.append(css);
 }
 root.classList.add('student-fees');
 const wrap=root.parentElement;
 const invoiceTable=wrap?.querySelector('button[data-receipts]')?.closest('table'), heading=invoiceTable?.parentElement?.previousElementSibling;
 if(invoiceTable){
  invoiceTable.classList.add('student-fees-existing');
  if(heading?.tagName==='H2')heading.classList.add('student-fees-existing-title');
  invoiceTable.setAttribute('role','table');
  for(const group of invoiceTable.querySelectorAll('thead,tbody'))group.setAttribute('role','rowgroup');
  for(const row of invoiceTable.rows)row.setAttribute('role','row');
  const columns=[...invoiceTable.querySelectorAll('thead th')].map(th=>{th.setAttribute('role','columnheader');return th.textContent;});
  for(const row of invoiceTable.querySelectorAll('tbody tr'))[...row.cells].forEach((cell,i)=>{cell.setAttribute('role','cell');cell.dataset.feeColumn=columns[i]??'';});
 }
}

// Owner/staff class rollup. A pupil counts once per billed class, not once per invoice.
export function monthlyClassRollup(invoices){
 const classes=new Map();
 for(const row of invoices){
  if(!row.student_id)throw Error('Monthly invoice missing student');
  const due=cents(row.outstanding_minor), received=pays(row), code=String(row.currency??'').toUpperCase(), digits=Number(row.minor_digits);
  if(due===null||received===null||due<0||!(/^[A-Z]{3}$/.test(code))||row.minor_digits==null||!Number.isInteger(digits)||digits<0||digits>6)throw Error('Monthly invoice balance unavailable');
  const key=row.billed_class_id??null, group=classes.get(key)??{id:key,name:row.class_name||(key?'Class name unavailable':'No billed class'),pupils:new Map(),outstanding:new Map()};
  const pupil=group.pupils.get(row.student_id)??{hasDue:false,hasPaid:false};
  pupil.hasDue ||= due>0;
  pupil.hasPaid ||= received>0;
  group.pupils.set(row.student_id,pupil);
  const currencyKey=code+':'+digits, currency=group.outstanding.get(currencyKey)??{code,digits,minor:0};
  if(!Number.isSafeInteger(currency.minor+due))throw Error('Class amount outside safe range');
  currency.minor+=due;group.outstanding.set(currencyKey,currency);classes.set(key,group);
 }
 return [...classes.values()].map(({id,name,pupils,outstanding})=>{
  const counts={paid:0,partPaid:0,unpaid:0};
  for(const p of pupils.values())counts[!p.hasDue?'paid':p.hasPaid?'partPaid':'unpaid']++;
  return {id,name,billed:pupils.size,...counts,outstanding:[...outstanding.values()].sort((a,b)=>a.code.localeCompare(b.code)||a.digits-b.digits)};
 }).sort((a,b)=>a.name.localeCompare(b.name)||String(a.id).localeCompare(String(b.id)));
}

export async function loadMonthlyClassRollup(read,month,current=()=>true,maxPages=100){
 const invoiceIds=new Set(), invoices=[];
 for(let page=0;page<maxPages;page++){
  if(!current())return null;
  const result=await read(month,'all',page*50);
  if(!current())return null;
  if(!Array.isArray(result)||result.length>51)throw Error('Unexpected monthly report response');
  for(const row of result.slice(0,50)){
   if(!row.id||invoiceIds.has(row.id)||row.billing_month!==month)throw Error('Monthly report changed during paging');
   invoiceIds.add(row.id);invoices.push(row);
  }
  if(result.length<=50)return monthlyClassRollup(invoices);
 }
 throw Error('Monthly class overview exceeds the 5,000-invoice limit. Choose a branch to narrow the scope.');
}

function classFeeMarkup(groups){
 if(!groups.length)return '<p>No billed students for this month.</p>';
 return groups.map(g=>'<details class="card"><summary><strong>'+esc(g.name)+'</strong> · '+g.billed+' billed '+(g.billed===1?'student':'students')+'</summary>'+
  '<dl><div><dt>Paid</dt><dd>'+g.paid+'</dd></div><div><dt>Part-paid</dt><dd>'+g.partPaid+'</dd></div><div><dt>Unpaid</dt><dd>'+g.unpaid+'</dd></div></dl>'+
  '<p><strong>Outstanding</strong></p><ul>'+g.outstanding.map(y=>'<li>'+esc(y.code)+' '+esc(fmt(y.minor,y.code,y.digits))+'</li>').join('')+'</ul></details>').join('');
}

export async function mountMonthlyFeeReport(root,{active,staff,student=false,students,zone,currency,remember,read,add,openInvoice,errorText}){
 let page=0,seq=0,rows=[],busy=false,request=null;
 const currentMonth=localMonth(zone);
 const studentView=student===true&&!staff;
 if(studentView)prepareStudentFees(root);
 const heading=studentView?'<header class="student-fees-hero"><div><p>Your finances</p><h2>Monthly fees</h2><p>See what has been billed, what you have paid, and what is still due. Open an invoice for payment options, or find receipts below.</p></div></header>':'<h2>Monthly fees</h2>';
 root.innerHTML=heading+'<form data-fee-filters class="row"><label>Month<input type="month" name="month"></label>'+
  '<label>Status<select name="status"><option value="all">All statuses</option><option value="paid">Paid</option><option value="part-paid">Part-paid</option><option value="unpaid">Unpaid</option></select></label>'+
  '<button type="submit" class="quiet">Apply filters</button><button type="button" class="quiet" data-all-months>All months</button></form>'+
  (staff?'<details data-class-fees-overview><summary>Monthly fees by class</summary><p class="muted">Billed students only. Totals cover all payment statuses for the selected month and branch scope, regardless of the invoice status filter.</p><div data-class-fees-results aria-live="polite"></div></details>':'')+
  '<div data-fee-results></div><p role="status" data-monthly-status></p>'+
  (staff&&students.length?'<details><summary>Add a fine or expense to the next bill</summary><form data-add-to-fee>'+
   '<label>Student<select name="student" required><option value="">Choose a student</option>'+students.map(s=>'<option value="'+esc(s.id)+'">'+esc(s.display_name)+'</option>').join('')+'</select></label>'+
   '<label>Type<select name="kind"><option value="fine">Fine</option><option value="expense">Other expense</option></select></label>'+
   '<label>Description<input name="label" maxlength="120" required></label><label>Amount ('+esc(currency||'GBP')+')<input name="amount" type="number" min="'+stepFor(currency)+'" step="'+stepFor(currency)+'" max="10000000" required></label>'+
   '<p class="muted">This is added to the next unissued monthly bill at or after '+esc(nextMonth(currentMonth))+'. It does not change an existing invoice.</p>'+
   '<label><input type="checkbox" required> Apply this extra charge to the next bill</label><button class="action" type="submit">Queue charge</button><p role="status" data-extra-status></p></form></details>':'');
 const f=root.querySelector('[data-fee-filters]'),box=root.querySelector('[data-fee-results]'),status=root.querySelector('[data-monthly-status]');
 f.elements.month.value=remember?.month??(staff?currentMonth:'');f.elements.status.value=remember?.status??'all';
 const overview=root.querySelector('[data-class-fees-overview]'), classBox=root.querySelector('[data-class-fees-results]');
 let classSeq=0, shownMonth=undefined, appliedMonth=f.elements.month.value||null;
 async function renderClass(reset=false){
  if(!overview)return;
  const month=appliedMonth;
  if(reset){shownMonth=undefined;++classSeq;classBox.replaceChildren();}
  if(!overview.open||shownMonth===month)return;
  const n=++classSeq, current=()=>active()&&n===classSeq;
  shownMonth=month;
  if(!month){classBox.textContent='Select one month and apply filters to see class totals.';return;}
  classBox.textContent='Loading complete class totals…';
  try{
   const groups=await loadMonthlyClassRollup(read,month+'-01',current);
   if(current()&&groups)classBox.innerHTML=classFeeMarkup(groups);
  }catch(e){if(current()){
   const bounded=e?.message?.includes('5,000-invoice limit');
   classBox.textContent=bounded?e.message:'Could not load complete class totals. No partial totals are shown. Close and reopen to retry.';
   shownMonth=undefined;
  }}
 }
 overview?.addEventListener('toggle',()=>{if(overview.open)void renderClass();});
 async function render(){
  const n=++seq,month=f.elements.month.value||null;status.textContent='Loading monthly bills…';box.replaceChildren();
  if(appliedMonth!==month){appliedMonth=month;void renderClass(true);}
  try{
   if(remember){remember.month=month??'';remember.status=f.elements.status.value;}
   const result=await read(month?month+'-01':null,f.elements.status.value,page*50);
   if(!active()||n!==seq)return;
   rows=each(result).slice(0,50);
   status.textContent='';
   box.innerHTML=(studentView?studentMonthlyFeeMarkup(rows):rows.length?'<div class="scroll"><table class="table"><thead><tr><th>Month</th><th>Student</th><th>Billed</th><th>Status</th><th>Payments</th><th></th></tr></thead><tbody>'+monthlyFeeRows(rows)+'</tbody></table></div>':'<p>No monthly bills match this view. Existing manual invoices are below.</p>')+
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
