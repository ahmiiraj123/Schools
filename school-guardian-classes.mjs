const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
const safe=(value,max=160)=>typeof value==='string'?value.trim().slice(0,max):'';
export function guardianClassSelection(rows,requested=null){
 const seen=new Set(),classes=[];
 for(const r of Array.isArray(rows)?rows:[]){
  const name=safe(r?.name);
  if(!uuid(r?.id)||seen.has(r.id)||!name||!Array.isArray(r.children))continue;
  const children=r.children.map(x=>({name:safe(x?.name)})).filter(x=>x.name);
  if(!children.length)continue;
  const subjects=(Array.isArray(r.subjects)?r.subjects:[]).map(x=>safe(x)).filter(Boolean);
  classes.push({id:r.id,name,branch:safe(r.branch),academicYear:safe(r.academic_year,40),children,subjects});
  seen.add(r.id);
 }
 return {classes,selected:requested?classes.find(x=>x.id===requested)??null:classes.length===1?classes[0]:null};
}
export async function mountGuardianClasses(root,{current,read,initial=null}){
 const doc=root.ownerDocument,el=(tag,t,p=root)=>{const n=doc.createElement(tag);if(t!==undefined)n.textContent=t;p.append(n);return n;};
 root.replaceChildren();const status=el('p','Loading your linked classes…');status.setAttribute('role','status');
 try{
  const result=await read();if(!current())return;
  if(!Array.isArray(result))throw Error('No response');
  let {classes,selected}=guardianClassSelection(result,initial);
  if(!selected&&classes.length===1)selected=classes[0];
  root.replaceChildren();
  if(!classes.length){el('p','No classes have been linked to your account yet.');return;}
  const details=doc.createElement('div');details.className='stack guardian-class-detail';
  if(classes.length>1){
   const label=el('label','Choose your child’s class'),select=el('select',undefined,label);
   if(!selected)el('option','Select a linked class',select).value='';
   for(const row of classes){const labelText=row.name+(row.branch?' · '+row.branch:'');el('option',labelText,select).value=row.id;}
   select.value=selected?.id??'';
   select.onchange=()=>{if(current())paint(classes.find(x=>x.id===select.value));};
  }
  root.append(details);paint(selected);
  function paint(item){
   if(!current())return;
   details.replaceChildren();
   if(!item){el('p','Select a linked class to see its details.',details);return;}
   const hero=el('section',undefined,details);hero.className='card';
   el('h2',item.name,hero);
   if(item.branch||item.academicYear)el('p',[item.branch,item.academicYear].filter(Boolean).join(' · '),hero);
   const children=el('section',undefined,details);children.className='card';
   el('h3','Your children in this class',children);const pupils=el('ul',undefined,children);
   for(const child of item.children)el('li',child.name,pupils);
   const subjects=el('section',undefined,details);subjects.className='card';
   el('h3','Class subjects',subjects);
   if(item.subjects.length){const list=el('ul',undefined,subjects);for(const name of item.subjects)el('li',name,list);}
   else el('p','No subjects have been listed for this class.',subjects);
  }
 }catch{if(current())status.textContent='Could not load your linked classes. Try refreshing the page.';}
}
