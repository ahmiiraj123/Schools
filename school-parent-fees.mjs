import {formatBillingMoney} from './school-billing-money.mjs?v=1';
const size=12;
const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(v);
const fmt=(row,key)=>{
 const raw=row[key],n=Number(raw),d=Number(row.minor_digits);
 return raw!=null&&raw!==''&&Number.isSafeInteger(n)&&row.minor_digits!=null&&Number.isInteger(d)&&d>=0&&d<=4&&/^[A-Z]{3}$/.test(row.currency)
  ?formatBillingMoney(n,row.currency,d):'—';
};
const date=(value,month=false)=>{
 const parts=String(value??'').split('-').map(Number);
 if(parts.length!==3||parts.some(n=>!Number.isInteger(n))||parts[0]<1000||parts[0]>9999||parts[1]<1||parts[1]>12||parts[2]<1||parts[2]>31)return '—';
 const d=new Date(Date.UTC(parts[0],parts[1]-1,parts[2]));
 if(d.getUTCMonth()!==parts[1]-1||d.getUTCDate()!==parts[2])return '—';
 return new Intl.DateTimeFormat('en',{timeZone:'UTC',month:'long',year:'numeric',...(month?{}:{day:'numeric'})}).format(d);
};
export function parentFeeStatus(row){
 const due=Number(row.outstanding_minor),paid=Number(row.paid_minor);
 if(row.outstanding_minor==null||row.paid_minor==null||!Number.isSafeInteger(due)||!Number.isSafeInteger(paid))return ['unknown','Status unavailable'];
 return due<=0?['paid','Paid']:paid>0?['part-paid','Part-paid']:['unpaid','Unpaid'];
}
export async function mountParentFees(root,{active,read}){
 if(!active())return;
 const doc=root.ownerDocument;
 const el=(tag,text='',className='')=>{
  const node=doc.createElement(tag);if(text)node.textContent=text;if(className)node.className=className;return node;
 };
 const button=(label,fn)=>{
  const node=el('button',label,'quiet');node.type='button';node.addEventListener('click',fn);return node;
 };
 const status=el('p','','muted');status.setAttribute('role','status');
 const main=el('div','','student-fees');
 if(!doc.querySelector('link[data-student-fees-style]')){
  const css=doc.createElement('link');css.rel='stylesheet';css.href='./school-student-fees-style.css?v=2';css.dataset.studentFeesStyle='';doc.head.append(css);
 }
 root.replaceChildren(el('h2','Fees & Finance'),status,main);
 const head=el('div'), totals=el('section','','student-fees-summary'), list=el('div','','student-fees-bills'), paging=el('div');
 main.append(head,totals,el('h3','Monthly Billing'),list,paging);
 const select=el('select');const label=el('label','Linked student ');label.append(select);
 const amountList=(row,fields)=>{
  const dl=el('dl','','student-fees-amounts');
  for(const [name,key] of fields){const pair=el('div');pair.append(el('dt',name),el('dd',fmt(row,key)));dl.append(pair);}
  return dl;
 };
 function paintBill(row){
  const [state,label]=parentFeeStatus(row), card=el('article','','student-fees-bill'), header=el('header'), title=el('div');
  title.append(el('p',date(row.billing_month,true)),el('h4',row.label||'Monthly school fee'));
  const badge=el('span',label,'student-fees-status');badge.dataset.feeState=state;
  header.append(title,badge);
  card.append(header,amountList(row,[['Total billed','amount_minor'],['Net paid','paid_minor'],['Balance due','outstanding_minor']]),el('p','Due date: '+date(row.due_date),'muted'));
  return card;
 }
 let run=0;
 async function load(offset=0){
  const id=select.value, key=++run;
  const current=()=>active()&&key===run&&select.value===id;
  if(!current()||!uuid(id))return;
  if(offset===0){totals.replaceChildren();list.replaceChildren();}
  paging.replaceChildren();status.textContent='Loading fees…';
  try{
   const data=await read(id,offset);if(!current())return;
   if(!Array.isArray(data?.bills)||!Array.isArray(data?.totals)||typeof data.has_more!=='boolean')throw Error();
   if(offset===0){
    if(data.totals.some(row=>!Number.isSafeInteger(Number(row.outstanding_minor))||row.outstanding_minor==null||Number(row.outstanding_minor)<0||fmt(row,'outstanding_minor')==='—'))throw Error();
    const totalRows=data.totals.filter(row=>Number(row.outstanding_minor)>0);
    totals.append(el('h3','Total Due'),...(totalRows.length?totalRows.map(row=>amountList(row,[[row.currency,'outstanding_minor']])):[el('p','No outstanding fees.')]));
    if(!data.bills.length)list.append(el('p','No monthly bills yet.','muted'));
   }
   for(const row of data.bills)list.append(paintBill(row));
   if(data.has_more)paging.append(button('Load older bills',()=>void load(offset+size)));
   status.textContent='';
  }catch{
   if(!current())return;
   status.textContent='Fees could not be loaded.';
   paging.append(button('Try again',()=>void load(offset)));
  }
 }
 async function setup(){
  if(!active())return;
  head.replaceChildren();status.textContent='Loading linked students…';
  try{
   const data=await read(null,0);if(!active())return;
   if(!Array.isArray(data?.children))throw Error();
   const children=data.children.filter(x=>uuid(x?.student_id));
   if(!children.length){status.textContent='No verified linked students are available.';main.hidden=true;return;}
   main.hidden=false;
   for(const child of children){
    const option=el('option',child.display_name||'Linked student');option.value=child.student_id;select.append(option);
   }
   head.append(label);await load();
  }catch{
   if(active()){status.textContent='Linked students could not be loaded.';head.append(button('Try again',()=>void setup()));}
  }
 }
 select.addEventListener('change',()=>void load());
 await setup();
}
