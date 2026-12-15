'use strict';
(() => {
 const source='https://ahmiiraj123.github.io/Schools/app.html', target='https://ahmiiraj123.github.io/Schools/account.html';
 if(location.origin+location.pathname!==source||(!location.hash&&!location.search))return;
 const hash=location.hash;
 // Queries/fragments are not application routing state. Clean old Auth redirects before loading the app.
 try{history.replaceState(null,'',source)}catch{return}
 if(hash.length>12000)return;
 const fields=new URLSearchParams(hash.slice(1)), kind=fields.get('type');
 const passwordKind=kind==='invite'||kind==='recovery';
 if(passwordKind&&(fields.has('access_token')||fields.has('token_hash'))){
  const clean=new URLSearchParams();
  for(const name of ['type','access_token','token_hash','expires_at']){
   const values=fields.getAll(name);
   if(values.length>1)return;
   if(values.length===1)clean.set(name,values[0]);
  }
  location.replace(target+'#'+clean);
 }else if(fields.has('error')||fields.has('error_code'))location.replace(target+'#link_unavailable');
})();