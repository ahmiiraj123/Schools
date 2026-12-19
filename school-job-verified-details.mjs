const MAX_PDF=2*1024*1024;
const isUuid=s=>typeof s==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(s);

export async function jobPdfBase64(file){
 if(!file||file.size===0)return null;
 if(!Number.isSafeInteger(file.size)||file.size<12||file.size>MAX_PDF||(file.type&&file.type!=='application/pdf'))throw Error('Choose a PDF no larger than 2 MiB.');
 const bytes=new Uint8Array(await file.arrayBuffer());
 const preview=new TextDecoder();
 if(bytes.length!==file.size||preview.decode(bytes.subarray(0,5))!=='%PDF-'||!preview.decode(bytes.subarray(-1024)).includes('%%EOF'))throw Error('Choose a valid PDF.');
 let binary='';
 for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
 return btoa(binary);
}

// This form is mounted by the shared portal only after successful email verification.
// The callback supplies trusted school/session context; never send a user-provided email here.
export function mountVerifiedJobDetails(container,{vacancies=[],vacancyId,submit,current=()=>true,completed=()=>{}}={}){
 const doc=container.ownerDocument,el=(tag,txt)=>{const n=doc.createElement(tag);if(txt!==undefined)n.textContent=txt;return n;};
 const heading=el('h2','Complete your job application'), form=el('form'), status=el('p','');
 form.className='stack';status.setAttribute('role','status');
 const choices=el('select');choices.required=true;
 choices.append(new Option('Choose a published vacancy',''));
 const jobs=vacancies.filter(v=>isUuid(v?.id)&&typeof v.title==='string');
 for(const v of jobs)choices.append(new Option(v.title,v.id));
 if(jobs.some(v=>v.id===vacancyId))choices.value=vacancyId;
 const name=el('input');name.type='text';name.required=true;name.maxLength=120;name.autocomplete='name';
 const message=el('textarea');message.maxLength=1500;
 const cv=el('input');cv.type='file';cv.accept='application/pdf,.pdf';
 const submitButton=el('button','Submit application');submitButton.type='submit';submitButton.className='action';
 const labelled=(txt,input)=>{const label=el('label',txt);label.append(input);return label;};
 form.append(labelled('Vacancy',choices),labelled('Full name',name),labelled('Supporting statement (optional)',message),labelled('CV (optional PDF, up to 2 MiB)',cv),el('p','Your application and CV will only be shared with authorized school recruitment staff.'),submitButton,status);
 container.replaceChildren(heading,form);let busy=false;
 form.addEventListener('submit',async e=>{
  e.preventDefault();if(busy||!current()||!form.reportValidity())return;
  if(!jobs.some(v=>v.id===choices.value)||!name.value.trim()){status.textContent='Choose a vacancy and enter your name.';return;}
  busy=true;submitButton.disabled=true;status.textContent='Preparing application…';
  let finished=false;
  try{
   let pdf_base64;
   try{pdf_base64=await jobPdfBase64(cv.files?.[0]);}catch(err){if(current())status.textContent=err.message||'Could not read that PDF.';return;}
   if(!current())return;
   status.textContent='Submitting application…';
   const result=await submit({vacancy_id:choices.value,name:name.value.trim(),message:message.value.trim(),pdf_base64});
   if(!current())return;
   if(!isUuid(result?.application_id))throw Error();
   finished=true;form.reset();
   status.textContent='Application submitted.';
   completed(result);
  }catch{if(current())status.textContent='Your application could not be confirmed. You can try again.';}
  finally{busy=false;if(!finished&&current())submitButton.disabled=false;}
 });
}
