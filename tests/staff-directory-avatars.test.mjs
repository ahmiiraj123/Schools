import test from 'node:test';
import assert from 'node:assert/strict';
import {loadStaffDirectoryAvatars} from '../school-staff-directory-avatars.mjs';
const id=n=>'12345678-1234-1234-1234-'+String(n).padStart(12,'0');
const row=n=>({id:id(n),user_id:id(n),active:true,role:'teacher'});
const image=n=>({user_id:id(n),jpeg_base64:'/9j/2Q=='});
const opts={schoolId:id(1),surface:'teachers',rows:[row(2)],active:()=>true};
test('teacher authorization roster ids, strict same-school request and JPEG-only output',async()=>{
 const result=await loadStaffDirectoryAvatars({...opts,rows:[row(2),row(3),{...row(4),active:false}],rpc:async(name,args)=>{
  assert.equal(name,'schools_staff_directory_avatars');
  assert.deepEqual(args,{p_school_id:id(1),p_surface:'teachers',p_limit:8,p_offset:0});
  return {data:[image(2),image(4),image(5),{...image(3),jpeg_base64:'https://example.test/tracking'}]};
 }});
 assert.deepEqual([...result.photos],[[id(2),'data:image/jpeg;base64,/9j/2Q==']]);
});
test('staff access only maps user_id and skips students and parents',async()=>{
 const result=await loadStaffDirectoryAvatars({...opts,surface:'staff_access',rows:[{...row(2),id:id(3)},{...row(4),role:'student'},{...row(5),role:'parent'}],rpc:async()=>({data:[image(2),image(3),image(4),image(5)]})});
 assert.deepEqual([...result.photos.keys()],[id(2)]);
});
test('bounded batches with an explicit continuation',async()=>{
 const offsets=[];
 const rpc=async(_,args)=>{offsets.push(args.p_offset);return {data:args.p_offset===32?[image(2)]:Array.from({length:8},(_,i)=>image(i+3+args.p_offset))};};
 const first=await loadStaffDirectoryAvatars({...opts,rpc});
 assert.deepEqual(offsets,[0,8,16,24]);
 assert.equal(first.nextOffset,32);
 const second=await loadStaffDirectoryAvatars({...opts,rpc,offset:first.nextOffset});
 assert.deepEqual([...second.photos.keys()],[id(2)]);
 assert.equal(second.nextOffset,null);
});
test('ineligible route, absent gate, stale school and RPC denial yield no images',async()=>{
 const forbidden=()=>{throw new Error('RPC must not run');};
 assert.equal((await loadStaffDirectoryAvatars({...opts,active:()=>false,rpc:forbidden})).photos.size,0);
 assert.equal((await loadStaffDirectoryAvatars({...opts,surface:'students',rpc:forbidden})).photos.size,0);
 let open=true;
 assert.equal((await loadStaffDirectoryAvatars({...opts,active:()=>open,rpc:async()=>{open=false;return {data:[image(2)]};}})).photos.size,0);
 assert.equal((await loadStaffDirectoryAvatars({...opts,rpc:async()=>({error:{code:'42501'}})})).photos.size,0);
});
