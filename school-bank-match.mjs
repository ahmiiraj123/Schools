import {chargeUnits, formatBillingMoney} from './school-billing-money.mjs?v=1';

export function statementRows(source){
 if(typeof source!=='string'||source.length>250000)throw Error('Choose a CSV under 250 KB.');
 const data=source.replace(/^\uFEFF/,'').replace(/\r\n?/g,'\n');
 const lines=[];let row=[], field='', state=0;
 const cell=()=>{row.push(field);field='';state=0;};
 const line=()=>{cell();if(row.some(x=>x.trim()))lines.push(row);row=[];if(lines.length>101)throw Error('Use up to 100 credits per file.');};
 for(let i=0;i<data.length;i++){
  const c=data[i];
  if(state===1){
   if(c==='"'&&data[i+1]==='"'){field+='"';i++;}
   else if(c==='"')state=2;
   else field+=c;
  }else if(c===',')cell();
  else if(c==='\n')line();
  else if(c==='"'&&!field&&!state)state=1;
  else if(c==='"'||state===2)throw Error('Malformed CSV.');
  else field+=c;
 }
 if(state===1)throw Error('Malformed CSV.');
 line();
 const header=lines.shift()?.map(c=>c.trim().toLowerCase())??[];
 const keys=['reference','amount','currency'], cols=keys.map(k=>header.indexOf(k));
 if(cols.includes(-1)||keys.some(k=>header.indexOf(k)!==header.lastIndexOf(k)))throw Error('Required CSV columns: reference, amount, currency.');
 if(!lines.length)throw Error('The CSV contains no credits.');
 return lines.map((row,i)=>{
  if(row.length!==header.length)throw Error('CSV row '+(i+2)+' has the wrong number of columns.');
  const [memo,amount,currency]=cols.map(c=>row[c].trim());
  const refs=[...new Set(memo.toUpperCase().match(/\bSCH\d{15}\b/g)??[])];
  return {row:i+2,reference:refs.length===1?refs[0]:null,ambiguous:refs.length>1,amount:amount.slice(0,24),currency:currency.toUpperCase().slice(0,8)};
 });
}

export function matchStatement(rows,invoices){
 const byRef=new Map(invoices.map(i=>[i.reference,i])), counts=new Map();
 const key=r=>JSON.stringify([r.reference,r.currency,r.amount.replace(/^(?:0+)(?=\d)/,'').replace(/(\.\d*?)0+$/,'$1').replace(/\.$/,'')]);
 for(const r of rows)counts.set(key(r),(counts.get(key(r))??0)+1);
 return rows.map(r=>{
  const i=byRef.get(r.reference);
  const minor=i&&chargeUnits(r.amount,i.currency,false,Number(i.minor_digits));
  const balance=Number(i?.outstanding_minor);
  const status=r.ambiguous?'Multiple references':!r.reference?'No challan reference':!i?'Invoice not found':
   i.currency!==r.currency?'Currency mismatch':minor==null?'Invalid credit amount':
   counts.get(key(r))>1?'Possible duplicate':balance<=0?'No balance due':
   minor>balance?'Exceeds balance':minor===balance?'Full balance':'Part payment';
  return {...r,status,balance:i?formatBillingMoney(balance,i.currency,Number(i.minor_digits)):'—'};
 });
}

export function mountBankConnection(section,{call,current}){
 const el=(p,t,s='')=>{const e=p.ownerDocument.createElement(t);e.textContent=s;p.append(e);return e;};
 const dialog=el(section,'dialog');dialog.setAttribute('aria-label','Connect your bank');
 const open=el(section,'button','Connect your bank');open.type='button';open.addEventListener('click',()=>dialog.showModal());
 el(dialog,'h3','Connect your bank');
 el(dialog,'p','Live bank connection: not available yet. Schools does not ask for your bank login.');
 el(dialog,'h4','Match bank statement credits');
 el(dialog,'p','Export a CSV of credits, with reference, amount and currency columns. Use the challan reference, an amount such as 2500.00, and a currency code such as PKR. Include credits only.');
 el(dialog,'p','This is a preview. Verify credits in your bank before recording payments in Fees & finance. Existing payments are not changed, and bank statements are not stored.');
 const file=el(el(dialog,'label','Bank credits CSV'),'input');file.type='file';file.accept='.csv,text/csv';
 const review=el(dialog,'button','Preview matches');review.type='button';
 const close=el(dialog,'button','Close');close.type='button';close.addEventListener('click',()=>dialog.close());
 const status=el(dialog,'p');status.setAttribute('role','status');const output=el(dialog,'div');let seq=0;
 const clear=()=>{seq++;file.value='';output.replaceChildren();status.textContent='';review.disabled=false;};
 dialog.addEventListener('close',clear);
 file.addEventListener('change',()=>{seq++;output.replaceChildren();status.textContent='';review.disabled=false;});
 review.addEventListener('click',async()=>{
  if(!current()||review.disabled)return;
  const selected=file.files[0];if(!selected||selected.size>250000){status.textContent='Choose a CSV under 250 KB.';return;}
  const run=++seq,active=()=>seq===run&&current()&&dialog.open;
  review.disabled=true;output.replaceChildren();status.textContent='Matching references…';
  try{
   const csv=await selected.text();if(!active())return;
   let rows;try{rows=statementRows(csv);}catch(e){if(active())status.textContent=e.message;return;}
   const refs=[...new Set(rows.map(r=>r.reference).filter(Boolean))];
   const matches=refs.length?await call('schools_preview_bank_statement',{p_references:refs}):[];
   if(!active())return;
   const scroller=el(output,'div');scroller.style.overflowX='auto';
   const table=el(scroller,'table'),head=el(el(table,'thead'),'tr'),body=el(table,'tbody');
   for(const label of ['CSV row','Challan reference','Credit','Balance due','Review']){const th=el(head,'th',label);th.scope='col';}
   for(const r of matchStatement(rows,matches)){
    const tr=el(body,'tr');for(const v of [r.row,r.reference??'—',r.currency+' '+r.amount,r.balance,r.status])el(tr,'td',String(v));
   }
   status.textContent=rows.length+' credits reviewed. No payments were recorded.';
  }catch{if(active())status.textContent='Could not match the credits. Verify your owner login and try again.';}
  finally{if(active())review.disabled=false;}
 });
}
