import * as refreshBranchScope from '../school-branch-scope.mjs';
import { readFileSync } from 'node:fs';
// Public website owner-only routing fixture.
import assert from 'node:assert/strict';
import {assignmentGradingRule} from '../school-assignment-gradebook.mjs';
import {renderSchoolAdminOverview} from '../school-admin-overview.mjs';
const html=readFileSync(new URL('../app.html',import.meta.url),'utf8');
assert.match(html,/<span class="school-account-actions"><button[^>]+id="my-profile"[^>]+aria-label="My profile"[^>]+hidden[^]*?<span class="school-signout-slot"><button[^>]+id="signout"/);
const app=readFileSync(new URL('../workspace.js',import.meta.url),'utf8');
const el=()=>({events:{},textContent:'',innerHTML:'',value:'',open:false,isConnected:true,
  addEventListener(n,f){this.events[n]=f},setAttribute(){},removeAttribute(){},focus(){},reset(){},
  replaceChildren(...children){this.innerHTML='';this.children=children},showModal(){this.open=true},close(){this.open=false;this.events.close?.({})},append(...children){(this.children??=[]).push(...children)},style:{},
  querySelectorAll(){return []},querySelector(s){if(s==='form[data-family=meetingRequest]'&&!this.innerHTML.includes('data-family="meetingRequest"'))return null;return (this.lookup??={})[s]??=el()},classList:{toggle(){},contains(){return false}},
  scrollIntoView(){},
});
const nodes={},$=id=>nodes[id]??=el(),document={events:{},addEventListener(n,f){this.events[n]=f},removeEventListener(n,f){if(this.events[n]===f)delete this.events[n];},getElementById:$,createElement:()=>el()};
const origin='https://fixture.supabase.co';
const window={SCHOOLS_PILOT:{url:origin,key:'sb_publishable_fixture'}};
window.branchResumeMock=async()=>refreshBranchScope;
let lessonFeedbackMount,schoolPerformanceMount,teacherPerformanceMount,classDashboardFixture,examMount,studentFeeMount,photoMount;
window.schoolProfilePhotoMock=async()=>({paintProfileButton:()=>{},mountSchoolProfilePhoto:async(_p,opts)=>{photoMount=opts;}});
window.studentFeeMock=async()=>({mountMonthlyFeeReport:async(_pane,opts)=>{studentFeeMount=opts;}});
window.schoolExamsMock=async()=>({mountSchoolExams:async(_pane,opts)=>{examMount=opts;}});
window.classDashboardMock=async()=>({mountMyClass:async(_root,options)=>{
 classDashboardFixture={assigned:options.assigned,details:await options.loadDetails(),
  classmates:await options.loadParticipants(0),homework:await options.loadHomework(),timetable:await options.loadTimetable(),exams:await options.loadExams()};
}});
window.teacherPerformanceMock=async()=>({mountTeacherPerformance:async(_pane,opts)=>{teacherPerformanceMount=opts;}});
window.lessonFeedbackMock=async()=>({
 mountLessonFeedback:async(_pane,opts)=>{lessonFeedbackMount=opts;},
 mountSchoolPerformance:async(_pane,opts)=>{schoolPerformanceMount=opts;}
});
let teacherActionFixture=[];
const teacherPanels=['classes','students','attendance','timetable','learning','exams','academic_settings','academic_reports','staff_time','library','calendar_progression','canteen','transport','payroll','family_services','staff_leave'];
let teacherPanelOverride=null,teacherOverviewMount=null,teacherProfileMount=null;
const teacherProfileMock=async()=>({mountTeacherMyProfile:async(_el,opts)=>{teacherProfileMount=opts;}});
const teacherOverviewMock=async()=>({mountTeacherOverview:async(_el,opts)=>{teacherOverviewMount=opts;}});
let todayTimetableMount;
const todayTimetableMock=async()=>({mountTodayTimetable:(_el,options)=>{todayTimetableMount=options;return ()=>{};}});
let parentActionInboxMount;
window.parentActionInboxMock=async()=>({mountParentActionInbox:async(_pane,options)=>{parentActionInboxMount=options;}});
const requests=[];
const learningClass='00000000-0000-4000-8000-000000000504',otherLearningClass='00000000-0000-4000-8000-000000000505';
const learningSubject='00000000-0000-4000-8000-000000000506',otherLearningSubject='00000000-0000-4000-8000-000000000507';
const createdAssignments=[];let quizResult=null;
const quizId='00000000-0000-4000-8000-000000000510', physicalId='00000000-0000-4000-8000-000000000511';
let timedNoAttempt=false;const noAttempt={status:'not_attempted',score:null,total:2};
const timedId='00000000-0000-4000-8000-000000000512';
let timedStarted=false,timedExpired=false,timedAnswers=[null,null],timedSaveHold=null,timedSaveFail=true,timedTick,timedRemaining=900000;
const timedQuestions=[{prompt:'Timed question alpha',options:['Alpha','Beta']},{prompt:'Timed question gamma',options:['Gamma','Delta']}];
const timedDetail=()=>({duration_minutes:15,server_now:new Date().toISOString(),started_at:timedStarted?'2026-01-01T00:00:00Z':null,expires_at:timedStarted?new Date(Date.now()+timedRemaining).toISOString():null,can_start:!timedStarted,can_submit:timedStarted&&!timedExpired,answers:timedStarted?timedAnswers:[],questions:timedStarted?timedQuestions:[],result:timedExpired?{score:1,total:2,status:'fail',passing_marks:2}:null});
const quizChoices=[{prompt:'What is <2+2>?',options:['<4>','5']}];

let classCountMode=false,scienceLinked=false,teacherClassMode=false,teacherClassAssigned=true;const countedClass='00000000-0000-4000-8000-000000000125';
let features={library:true,transport:true,inventory:true,visitors:true,canteen:true,hostel:true};
const selectorA={id:'9b94e29b-a0e5-4c57-98af-d9ac2c845651',name:'Alpha School',slug:'alpha',status:'active'};
const selectorB={id:'8eeb671a-bece-46a7-a655-09aa2ee4c8cb',name:'Beta School',slug:'beta',status:'pending'};
let releasePickerA,holdPickerA=false,adminMount;
let studentMount,reviewMount,admissionsMount,loginReviewMount,performanceMount;
const performanceMock=async()=>({mountStudentPerformance:async (_el,opts)=>{performanceMount=opts;}});
let gateState='active', gateMount, badgeResult={total:2,membership:2},badgeStatus=200;
let role='owner', memberships=true, expire=false, useMfa=false, emptyDirectory=false, holdTeacher=null, failTeacher=false, failRefund=false, timeOpen=false, otherOpen=true, timetableConflict=false, isPlatform=false, hasResponse=false, hasFeedback=false;
const jsonResponse=(status,data)=>new Response(JSON.stringify(data),{status});

let deferredOverview=null;
const mockOverview=branch=>({
 scope:branch?'branch':'all',branch_name:branch?'Barnala & Co.':null,time_zone:'Asia/Karachi',date:'2026-12-16',
 totals:{students:branch?3:5,classes:branch?1:2,branches:branch?1:2},
 today:{present:1,late:0,absent:1,excused:0,unmarked:branch?1:3,marked:2},
 week:[{day:'2026-12-16',present:1,late:0,absent:1,excused:0,unmarked:branch?1:3,marked:2}],
 admissions:{open:2,inquiry:1,applied:1},branches:branch?[]:[{name:'Barnala & Co.',students:3},{name:'Bhimber',students:2}],
 absent:[{display_name:'<Synthetic pupil>',class_name:'Grade 8',branch_name:'Barnala & Co.'}],
 upcoming:[{subject:'Physics',class_name:'Grade 8',branch_name:'Barnala & Co.',room:'R-8',begins_at:'2026-12-16T12:00:00Z'}]
});
let heldTimetableDraft=null, workbenchMount, generatorMount, publishedMount;
let sessionRotationFixture=null,refreshCalls=0,rotationMode='success',completeRotation=null;
const fixtureJwt=(aal,jti)=>'fixture.'+Buffer.from(JSON.stringify({aal,sub:'account',session_id:'same-fixture-session',jti,exp:Math.ceil(Date.now()/1000)+3600})).toString('base64url')+'.signature';
let rememberFamily=false,familyRecord=null;
const familyStore={
 save(){},clear(){},restore(){return null;},
 familyAvailable:()=>rememberFamily,readFamily:()=>familyRecord,
 saveFamily(session,expected=null){
  if(expected!==null&&familyRecord?.refresh_token!==expected)return false;
  familyRecord={...session,family:true};return true;
 },
 clearFamily(id){if(!id||familyRecord?.familyId===id)familyRecord=null;},
 familyLock:async callback=>callback()
};
const fetch=async (url,options)=>{
  const path=url.slice(origin.length);requests.push({path,...options});
  if(path.includes('grant_type=refresh_token')){
   refreshCalls++;
   if(rotationMode==='offline')throw TypeError('offline');
   if(rotationMode==='held')await new Promise(resolve=>{completeRotation=resolve;});
   return jsonResponse(200,{access_token:fixtureJwt('aal2',refreshCalls),refresh_token:'fixture-rotated-'+refreshCalls,expires_in:3600});
  }
  if(path.includes('grant_type=password')&&sessionRotationFixture)return jsonResponse(200,sessionRotationFixture);
  if(path.includes('grant_type=password'))return jsonResponse(200,{access_token:'aal1',expires_in:10,user:{factors:useMfa?[{id:'factor',status:'verified',factor_type:'totp'}]:[]}});
  if(path.endsWith('/schools_can_remember_family_session'))return jsonResponse(200,rememberFamily);
  if(path==='/auth/v1/user')return jsonResponse(200,{id:'account',factors:useMfa?[{status:'verified',factor_type:'totp'}]:[]});
  if(path.endsWith('/challenge'))return jsonResponse(200,{id:'challenge'});
  if(path.endsWith('/verify'))return jsonResponse(200,{access_token:'aal2',expires_in:10});
  if(path.endsWith('/factors')&&options.method==='POST')return jsonResponse(200,{id:'setup',totp:{secret:'TEMP_FIXTURE'}});
  if(path.startsWith('/rest/v1/schools?'))return jsonResponse(200,memberships?[{id:'tenant-a',name:'Authorised school'},{id:'tenant-b',name:'Extra school'}]:[]);
  if(path.includes('school_memberships?'))return jsonResponse(200,memberships?[{school_id:'tenant-a',role,active:true}]:[]);
  if(path.includes('/schools_student_followup_'))return jsonResponse(200,{});
  if(path.includes('/schools_grade_trend_'))return jsonResponse(200,{});
  if(path.endsWith('/schools_my_teacher_actions'))return jsonResponse(200,teacherActionFixture);
  if(path.endsWith('/schools_teacher_paper_context'))return jsonResponse(200,{school_name:'Authorised school',time_zone:'UTC',subjects:[{id:'teacher-subject',name:'Fixture science'}],class_names:['Fixture link'],class_subjects:[{class_name:'Fixture link',subject_ids:['teacher-subject']}],letterhead:{logo:''}});
  if(path.endsWith('/schools_paper_drafts'))return jsonResponse(200,[]);
  if(path.endsWith('/schools_paper_letterhead'))return jsonResponse(200,{logo:'',address:'',phone:'',email:'',updated_at:null});
  if(path.endsWith('/schools_timetable_today'))return jsonResponse(200,{today:'2026-12-16',time_zone:'UTC',server_now:'2026-12-16T12:00:00Z',rolling_active:true,periods:[]});
  if(path.endsWith('/schools_my_timetable'))return jsonResponse(200,{time_zone:'UTC',server_now:'2026-12-16T12:00:00Z',rolling_active:true,lessons:[]});
  if(path.endsWith('/schools_teacher_panel_access'))return jsonResponse(200,{panels:teacherPanelOverride??teacherPanels,can_mark_attendance:true});
  if(path.endsWith('/schools_teacher_class_subjects'))return jsonResponse(200,[{subject_id:'00000000-0000-4000-8000-000000000099',is_mine:true},{subject_id:'00000000-0000-4000-8000-000000000098',is_mine:false}]);
  if(path.endsWith('/schools_teacher_student_directory'))return jsonResponse(200,[{id:'00000000-0000-4000-8000-000000000901',class_id:countedClass,class_name:'Linked Grade 8A',display_name:'Linked pupil',student_number:'ST-LINKED'}]);
  if(path.endsWith('/schools_membership_gate'))return jsonResponse(200,memberships?[{school_id:'tenant-a',school_name:'Authorised school',role,access_allowed:gateState==='active',state:gateState,can_request:gateState==='none'}]:[]);
  if(path.endsWith('schools_admin_request_counts'))return jsonResponse(badgeStatus,badgeResult);
  if(path.endsWith('schools_platform_school_picker')){
    const request=JSON.parse(options.body);
    if(request.p_query==='alpha'&&holdPickerA)await new Promise(resolve=>{releasePickerA=resolve});
    return jsonResponse(200,request.p_query==='alpha'?[selectorA]:request.p_query==='beta'?[selectorB]:[selectorA,selectorB]);
  }
  if(path.includes('schools_platform_schools'))return isPlatform?jsonResponse(200,[{id:'tenant-a',name:'Platform fixture',slug:'fixture',status:'active'}]):jsonResponse(403,{code:'42501'});
  if(expire)return jsonResponse(401,{code:'mock'});
  if(path.endsWith('schools_admin_overview')){
    const {p_branch_id}=JSON.parse(options.body);
    if(deferredOverview&&p_branch_id===null)await new Promise(resolve=>{deferredOverview.resume=resolve});
    return jsonResponse(200,mockOverview(p_branch_id));
  }
  if(path.includes('schools_feature_flags'))return jsonResponse(200,features);
  if(path.endsWith('schools_assignment_choices'))return jsonResponse(200,[
   {class_id:learningClass,class_name:'Linked class',subject_id:learningSubject,subject_name:'Linked science'},
   {class_id:otherLearningClass,class_name:'Other linked class',subject_id:otherLearningSubject,subject_name:'Other linked maths'}]);
  if(path.endsWith('schools_post_timed_quiz')||path.endsWith('schools_post_quiz_with_rules')){
   const a=JSON.parse(options.body),item={id:a.p_duration_minutes?timedId:'00000000-0000-4000-8000-000000000515',submission_type:'quiz',class_id:a.p_class_id,subject_id:a.p_subject_id,title:a.p_title,due_at:a.p_due_at,published:!a.p_schedule_at,scheduled_for:a.p_schedule_at,duration_minutes:a.p_duration_minutes,passing_marks:a.p_passing_marks};
   createdAssignments.push(item);return jsonResponse(200,item);
  }
  if(path.endsWith('schools_start_assignment_quiz')){timedStarted=true;return jsonResponse(200,timedDetail());}
  if(path.endsWith('schools_save_assignment_quiz_answer')){
   const {p_question_index:i,p_option_index:n}=JSON.parse(options.body);
   if(timedSaveFail){timedSaveFail=false;return jsonResponse(422,{});}
   if(timedSaveHold)await new Promise(resolve=>{timedSaveHold=resolve;});
   timedAnswers[i]=n;return jsonResponse(200,timedDetail());
  }
  if(path.endsWith('schools_assignment_quiz')&&JSON.parse(options.body).p_assignment_id===timedId)return jsonResponse(200,timedNoAttempt?{...timedDetail(),questions:[],result:noAttempt}:timedDetail());
  if(path.endsWith('schools_post_assignment')||path.endsWith('schools_post_marked_assignment')){
   const a=JSON.parse(options.body),item={id:a.p_submission_type==='quiz'?quizId:a.p_submission_type==='physical'?physicalId:'00000000-0000-4000-8000-000000000508',submission_type:a.p_submission_type,class_id:a.p_class_id,subject_id:a.p_subject_id,title:a.p_title,due_at:a.p_due_at,published:!a.p_schedule_at,scheduled_for:a.p_schedule_at,assignment_total_marks:a.p_total_marks,assignment_pass_marks:a.p_pass_marks};
   createdAssignments.push(item);return jsonResponse(200,item);
  }
  if(path.endsWith('schools_assignment_quiz_review'))return jsonResponse(200,{questions:quizChoices.map(q=>({...q,correct_option:0})),results:[{student_name:'Missed student',...noAttempt},{student_name:'Passed student',status:'pass',score:1,total:1,passing_marks:1},...(quizResult?[{student_name:'Student example',...quizResult}]:[])]});
  if(path.endsWith('schools_assignment_quiz'))return jsonResponse(200,{questions:quizChoices,result:quizResult,can_submit:!quizResult});
  if(path.endsWith('schools_submit_assignment_quiz')){quizResult={score:1,total:1};return jsonResponse(200,quizResult);}
  if(path.includes('school_assignments')){
   const params=new URLSearchParams(path.split('?')[1]),quizzes=params.get('submission_type')==='eq.quiz';
   const rows=[{id:'assignment',class_id:'one',title:'Fictional activity',published:true,due_at:'2099-01-02T14:00:00Z'},...createdAssignments.filter(r=>r.published||['teacher','owner'].includes(role))];
   return jsonResponse(200,rows.filter(r=>(r.submission_type==='quiz')===quizzes));
  }
  if(path.includes('school_assignment_submissions')){
    if(options.method==='POST')hasResponse=true;
    return jsonResponse(200,hasResponse?[{student_id:'00000000-0000-4000-8000-000000000001',response:'<Sample student response>'}]:[]);
  }
  if(path.includes('school_assignment_feedback')){
    if(options.method==='POST')hasFeedback=true;
    return jsonResponse(200,hasFeedback?[{student_id:'00000000-0000-4000-8000-000000000001',feedback:'<Private teacher note>'}]:[]);
  }
  if(path.includes('school_admissions?'))return jsonResponse(200,[{id:'admission-fixture',applicant_name:'Approved applicant',branch_id:'first',stage:'approved'}]);
  if(path.endsWith('schools_enrol_student'))return jsonResponse(200,{id:'00000000-0000-4000-8000-000000000004',student_number:'ST-000004'});
  if(role==='student'&&path.startsWith('/rest/v1/school_students?')&&path.includes('select=class_id')&&path.includes('user_id=eq.account'))return jsonResponse(200,[{class_id:learningClass}]);
  if(role==='student'&&path.startsWith('/rest/v1/school_students?')&&path.includes('select=id%2Cclass_id')&&path.includes('user_id=eq.account'))
   return jsonResponse(200,[{id:'00000000-0000-4000-8000-000000000001',class_id:learningClass}]);
  if(path.includes('school_students'))return jsonResponse(200,[{id:'00000000-0000-4000-8000-000000000001',user_id:'account',display_name:'Fictional student',student_number:'ST-1',class_id:'one'},{id:'00000000-0000-4000-8000-000000000003',display_name:'Second fictional student',student_number:'ST-2',class_id:'one'}]);
  if(path.includes('schools_directory_choices'))return jsonResponse(200,emptyDirectory?[]:[{id:'student',display_name:'Fictional student'}]);
  if(path.includes('schools_list_documents'))return jsonResponse(200,[{id:'policy-example',title:'Sample policy',kind:'policy',extension:'pdf',state:'draft_metadata',created_at:'2026-01-01T00:00:00Z'}]);
  if(path.includes('schools_membership_audit'))return jsonResponse(200,[{occurred_at:'2026-01-01T00:00:00Z',actor_id:'owner-test',target_id:'member-test',action:'assigned'}]);
  if(path.includes('school_staff_directory'))return jsonResponse(200,[{user_id:'account',display_name:'Example employee'}]);
  if(path.includes('school_staff_time_entries')){
    const self=timeOpen?[{id:'shift-example',employee_id:'account',employee_name:'Example employee',clocked_in_at:'2025-01-01T10:00:00Z',clocked_out_at:null}]:[];
    const other={id:'other-shift',employee_id:'other-account',employee_name:'Other staff member',clocked_in_at:'2025-01-01T10:00:00Z',clocked_out_at:otherOpen?null:'2025-01-01T11:00:00Z'};
    return jsonResponse(200,path.includes('clocked_out_at=is.null')?self:['owner','hr_manager','administrator'].includes(role)?[...self,other]:self);
  }
  if(path.includes('schools_hr_close_staff_time')){otherOpen=false;return jsonResponse(200,'other-shift');}
  if(path.includes('schools_staff_clock_in')){timeOpen=true;return jsonResponse(200,'shift-example');}
  if(path.includes('schools_staff_clock_out')){timeOpen=false;return jsonResponse(200,'shift-example');}
  if(path.endsWith('schools_manage_subject')){
    const subject=JSON.parse(options.body);
    if(subject.p_action==='delete')return jsonResponse(400,{code:'P0013'});
    return jsonResponse(200,true);
  }
  if(path.endsWith('/schools_my_class_details')){
   const input=JSON.parse(options.body);
   return input.p_school_id==='tenant-a'&&input.p_expected_class_id===learningClass?jsonResponse(200,{subjects:[{name:'Mathematics',teacher_names:['Teacher fixture']}],attendance:{present:1,absent:0,late:0,excused:0,unmarked:2}}):jsonResponse(403,{code:'42501'});
  }
  if(path.endsWith('/schools_my_class_participants')){
   const input=JSON.parse(options.body);
   return input.p_school_id==='tenant-a'&&input.p_expected_class_id===learningClass?jsonResponse(200,{enabled:true,names:['Classmate fixture'],has_more:false}):jsonResponse(403,{code:'42501'});
  }
  if(path.endsWith('/schools_class_timetable_periods')){
   if(JSON.parse(options.body).p_class_id!==countedClass)return jsonResponse(200,[]);
   return jsonResponse(200,['Lab 2','Room 4','Lab 2'].map((room,i)=>({id:'fixture-period-'+i,subject_id:'00000000-0000-4000-8000-000000000099',room,begins_at:'2099-02-01T10:00:00Z',ends_at:'2099-02-01T11:00:00Z',school_subjects:{name:'Mathematics'}})));
  }
  if(path.startsWith('/rest/v1/school_class_subjects?')){
   const rows=[{subject_id:'00000000-0000-4000-8000-000000000099',school_subjects:{name:'Mathematics'}},{subject_id:'00000000-0000-4000-8000-000000000098',school_subjects:{name:'Science'}}];
   const opts=new URLSearchParams(path.split('?')[1]),filter=opts.get('subject_id');
   if(opts.get('order')==='subject_id.asc'&&opts.get('class_id')==='eq.branch-two-class')return jsonResponse(200,[rows[1]]);
   return jsonResponse(200,filter?rows.filter(r=>'eq.'+r.subject_id===filter):rows);
  }
  if(path.includes('school_timetable_rooms'))return jsonResponse(200,[
   {room_key:'b-12',label:'B-12',available:true,branch_id:'first'},
   {room_key:'offline',label:'Unavailable Lab',available:false,branch_id:'first'},
   {room_key:'other-room',label:'Other Branch Room',available:true,branch_id:'second'}
  ]);
  if(path.includes('school_teacher_subjects')){
   const q=new URLSearchParams(path.split('?')[1]),filter=q.get('subject_id');
   const maths={class_id:'one',subject_id:'00000000-0000-4000-8000-000000000099',teacher_user_id:'00000000-0000-4000-8000-000000000002'};
   const science={...maths,class_id:countedClass,subject_id:'00000000-0000-4000-8000-000000000098'};
   const rows=scienceLinked&&q.get('class_id')==='eq.'+countedClass?[maths,science]:[maths];
   return jsonResponse(200,filter?rows.filter(r=>'eq.'+r.subject_id===filter):rows);
  }
  if(path.endsWith('schools_set_class_teacher_subject')){
   const body=JSON.parse(options.body);
   if(body.p_class_id===countedClass&&body.p_subject_id.endsWith('098'))scienceLinked=body.p_active;
   return jsonResponse(200,true);
  }
  if(path.includes('school_subjects'))return jsonResponse(200,[{id:'00000000-0000-4000-8000-000000000099',name:'Mathematics'},...(classCountMode?[{id:'00000000-0000-4000-8000-000000000098',name:'Science'}]:[])]);
  if(path.includes('schools_current_class_year'))return jsonResponse(200,'2026–27');
  if(path.endsWith('schools_save_period_teacher'))return jsonResponse(200,'00000000-0000-4000-8000-000000000777');
  if(path.includes('schools_timetable_teachers'))return jsonResponse(200,[
   {user_id:'00000000-0000-4000-8000-000000000002',display_name:'Alex Teacher',email:'alex@example.test',membership_active:true,assigned:true},
   {user_id:'00000000-0000-4000-8000-000000000006',display_name:'Inactive Teacher',membership_active:false,assigned:true},
   {user_id:'00000000-0000-4000-8000-000000000007',display_name:'Cover Teacher',membership_active:true,assigned:false}
  ]);
  if(path.endsWith('schools_timetable_draft_checkout')){
    const args=JSON.parse(options.body);
    if(args.p_action==='generate')heldTimetableDraft={revision:1,draft_id:'fixture',mode:'weekly',start:'2099-01-05',draft:{slots:[]}};
    return jsonResponse(200,heldTimetableDraft);
  }
  if(path.endsWith('schools_timetable_active_view'))return jsonResponse(200,{from:'2099-01-05',through:'2099-01-11',time_zone:'UTC',rolling_active:true,slots:[]});
  if(path.includes('schools_draft_timetable'))return jsonResponse(200,[{begins_at:'2099-01-05T10:00:00Z',ends_at:'2099-01-05T11:00:00Z'}]);
  if(path.includes('schools_save_timetable_batch'))return timetableConflict?jsonResponse(409,{code:'23P01'}):jsonResponse(200,1);
  if(path.includes('schools_welfare_context'))return jsonResponse(200,{enabled:false,roster:[]});
  if(path.includes('school_fee_balances'))return jsonResponse(200,[{id:'invoice',label:'Example tuition',currency:'GBP',amount_minor:1500,paid_minor:650,refunded_minor:350,outstanding_minor:850}]);
  if(path.includes('school_fee_payments'))return jsonResponse(200,[{id:'original-payment',receipt_reference:'RCPT-1',amount_minor:1000,method:'cash',recorded_at:'2026-01-01T12:00:00Z'}]);
  if(path.includes('school_fee_refunds'))return jsonResponse(200,[{id:'refund-history',payment_id:'original-payment',amount_minor:350,reason:'<Refund receipt note>',recorded_at:'2026-01-02T12:00:00Z'}]);
  if(path.includes('schools_record_fee_refund'))return failRefund?jsonResponse(503,{code:'unavailable'}):jsonResponse(200,'mock-refund');
  if(path.includes('school_settings'))return jsonResponse(200,[{timezone:'Europe/London',currency:'GBP',language:'en',brand_name:'Synthetic brand',website_url:''}]);
  if(path.includes('school_academic_years'))return jsonResponse(200,[{id:'year-one',name:'Year 2026',starts_on:'2026-09-01',ends_on:'2027-07-01'}]);
  if(path.includes('school_terms'))return jsonResponse(200,[{id:'term-one',year_id:'year-one',name:'Autumn term',starts_on:'2026-09-01',ends_on:'2026-12-20'}]);
  if(path.includes('schools_family_teacher_options')){
    const input=JSON.parse(options.body);
    if(failTeacher)return jsonResponse(403,{code:'42501'});
    if(input.p_student_id==='00000000-0000-4000-8000-000000000001'){
     if(holdTeacher)await holdTeacher;
     return jsonResponse(200,[{user_id:'00000000-0000-4000-8000-000000000002',display_name:'Example <teacher>'}]);
    }
    return jsonResponse(200,[]);
  }
  if(path.includes('school_support_tickets')||path.includes('school_family_appointments'))return jsonResponse(200,[]);
  if(path.includes('school_library_titles'))return jsonResponse(200,[{id:'title',title:'Fictional book',author:'Sample',archived:false}]);
  if(path.includes('school_library_copies'))return jsonResponse(200,[{id:'copy',title_id:'title',barcode:'BOOK-1',status:'available'}]);
  if(path.includes('school_transport_routes'))return jsonResponse(200,[{id:'route',name:'Demo route',vehicle_label:'School minibus',capacity:12}]);
  if(path.includes('school_transport_stops'))return jsonResponse(200,[{id:'stop',name:'First stop',route_id:'route',stop_order:1}]);
  if(role==='student'&&path.startsWith('/rest/v1/school_classes?')&&path.includes('id=eq.'+learningClass))return jsonResponse(200,[{id:learningClass,name:'Grade 8 A',academic_year:'2026–27',school_branches:{name:'Main branch'}}]);
  if(path.includes('school_classes')&&path.includes('order=name.asc%2Cacademic_year.desc%2Cid.asc')&&path.includes('limit=250'))return jsonResponse(200,[{id:'00000000-0000-4000-8000-000000000088',name:'Year 8 A',branch_id:'first',academic_year:'2026'}]);
  if(path.endsWith('schools_create_subject_with_classes'))return jsonResponse(200,'00000000-0000-4000-8000-000000000099');
  if(path.endsWith('schools_class_roster_counts'))return jsonResponse(200,[{class_id:countedClass,student_count:125}]);
  if(teacherClassMode&&role==='teacher'&&path.startsWith('/rest/v1/school_classes?')){
   const idFilter=new URLSearchParams(path.split('?')[1]).get('id');
   return jsonResponse(200,teacherClassAssigned&&(!idFilter||idFilter==='eq.'+countedClass)?[{id:countedClass,name:'Linked Grade 8A',branch_id:'first',room_number:'B-12',academic_year:'2026–27'}]:[]);
  }
  if(classCountMode&&path.includes('school_classes'))return jsonResponse(200,[{id:countedClass,name:'Grade 8 A',branch_id:'first',room_number:'B-12',academic_year:'2026–27'}]);
  if(path.includes('school_classes')){
   const opts=new URLSearchParams(path.split('?')[1]);
   return jsonResponse(200,opts.get('select')==='id,branch_id,name,academic_year'&&opts.get('branch_id')==='eq.second'?
    [{id:'branch-two-class',name:'Second branch class',branch_id:'second',academic_year:'2026'}]:[{id:'one',name:'Year 8',branch_id:'first',academic_year:'2026'}]);
  }
  if(path.includes('/rest/v1/school_branches')&&path.includes('id=eq.00000000-0000-4000-8000-000000009991'))return jsonResponse(200,[{id:'00000000-0000-4000-8000-000000009991',name:'Fixture resume branch'}]);
  if(path.includes('school_branches'))return jsonResponse(200,[{id:'first',name:'Main branch'},...(path.includes('order=name.asc%2Cid.asc')?[{id:'second',name:'Second branch'}]:[])]);
  return jsonResponse(200,[]);
};
let membershipMount,payrollMount,inventoryMount,reportsMount,calendarMount,campusMount,reportCleanup=0;
const payrollMock=async()=>({mountMonthlyPayroll:async (_el,options)=>{payrollMount=options}});
const inventoryMock=async()=>({mountSchoolInventoryVisitors:async (_el,options)=>{inventoryMount=options}});
const campusMock=async()=>({mountSchoolCampusServices:async (_el,options)=>{campusMount=options}});
const calendarMock=async()=>{window.mountSchoolsCalendarProgression=(_el,options)=>{calendarMount=options;return ()=>reportCleanup++}};
const reportsMock=async()=>{window.mountSchoolsAcademicReports=(_el,options)=>{reportsMount=options;return ()=>reportCleanup++}};

const mountPlanMock=async()=>({mountMembershipGate:(_el,options)=>{gateMount=options},mountMembershipPlans:async (el,options)=>{membershipMount=options}});
const platformMock=async()=>({mountPlatformAdmin:async (_el,options)=>{adminMount=options},schoolFeatureChecklist:()=>''});
const studentMock=async()=>({mountStudentProfile:async (_el,opts)=>{studentMount=opts},mountStudentProfileRequests:async (_el,opts)=>{reviewMount=opts}});
let attendanceMount, ownAttendanceMount, attendanceRateMount, studentOverviewMount;
const studentOverviewMock=async()=>({mountStudentOverview:async (_el,opts)=>{studentOverviewMount=opts}});
const ownAttendanceMock=async()=>({mountStudentAttendanceCalendar:async (_el,opts)=>{ownAttendanceMount=opts}});
const attendanceRateMock=async()=>({mountStudentAttendanceRate:async (_el,opts)=>{attendanceRateMount=opts}});
const attendanceMock=async()=>({mountSchoolsAttendance:async (_el,opts)=>{attendanceMount=opts}});
const admissionsMock=async()=>({mountAdmissions:(_el,opts)=>{admissionsMount=opts;return ()=>reportCleanup++}});
const loginReviewMock=async()=>({mountStudentLoginReview:async (_el,opts)=>{loginReviewMount=opts}});
const assignmentGradebookMock=async()=>({assignmentGradingRule,mountAssignmentGradebook:async()=>{}});
let teacherClassTimetableMount;
let paperMount;
const paperMock=async()=>({mountPaperBuilder:async (_root,opts)=>{paperMount=opts;}});
let statsMount;window.websiteStatsMock=async()=>({mountOwnerWebsiteInsights:async(_root,opts)=>{statsMount=opts;}});
let publicSiteSettingsMount;window.publicSiteSettingsMock=async()=>({mountPublicSiteSettings:async(_root,opts)=>{publicSiteSettingsMount=opts;}});
let guardianClassesMount,guardianAttendanceMount;
window.guardianClassesMock=async()=>({mountGuardianClasses:async(_root,opts)=>{guardianClassesMount=opts;}});
window.guardianAttendanceMock=async()=>({mountGuardianAttendanceCalendar:async(_root,opts)=>{guardianAttendanceMount=opts;}});
let parentFeesMount,parentTimetableMount,parentOverviewMount;
window.parentFeesMock=async()=>({mountParentFees:async(_root,opts)=>{parentFeesMount=opts;}});
window.parentTimetableMock=async()=>({mountGuardianTimetable:async(_root,opts)=>{parentTimetableMount=opts;return ()=>{};}});
window.parentOverviewMock=async()=>({mountParentOverview:async(_root,opts)=>{parentOverviewMount=opts;}});
let parentLeaveMount;
window.parentLeaveMock=async()=>({mountGuardianLeave:async(_root,opts)=>{parentLeaveMount=opts;}});
let employeeAttendanceMount;
window.employeeAttendanceMock=async()=>({mountEmployeeAttendance:async(_root,opts)=>{employeeAttendanceMount=opts;}});
let teacherAppointmentsMount;
window.teacherAppointmentsMock=async()=>({mountTeacherAppointments:async(_root,opts)=>{teacherAppointmentsMount=opts;}});
let liveNavOptions;
window.liveNavMock=async()=>({createWorkspaceFreshness:opts=>{
 liveNavOptions=opts;return {start(){},syncScope(){},stop(){},requestRefresh(){}};
}});
window.pendingBadgeMock=async()=>({paintPendingNavigation(){}});
let schoolSecurityMount;
window.schoolSecurityMock=async()=>({mountSchoolSecurity:async(_root,opts)=>{schoolSecurityMount=opts;}});
let guardianExamsMount;
window.guardianExamsMock=async()=>({mountGuardianExams:async(_root,opts)=>{guardianExamsMount=opts;}});
let gradeTrendMount;
window.gradeTrendMock=async()=>({mountCertifiedGradeTrends:async (_root,opts)=>{gradeTrendMount=opts;}});
let studentFollowupsMount;
window.studentFollowupsMock=async()=>({mountStudentFollowups:async(_root,opts)=>{studentFollowupsMount=opts;}});
let guardianPerformanceMount;
window.guardianPerformanceMock=async()=>({mountGuardianPerformance:async(_root,opts)=>{guardianPerformanceMount=opts;}});
window.familyUiMock=async()=>import('../school-family-services.mjs');
let platformSchoolControlsMount;
window.platformSchoolControlsMock=async()=>({mountPlatformSchoolControls:async(_root,opts)=>{platformSchoolControlsMount=opts;}});
const ctx=new Function('document','window','fetch','clearTimeout','setTimeout','FormData','mountPlanMock','payrollMock','inventoryMock','reportsMock','campusMock','calendarMock','platformMock','studentMock','admissionsMock','attendanceMock','overviewModule','reviewModule','createModule','loginReviewMock','teacherOverviewMock','teacherProfileMock','assignmentGradebookMock','todayTimetableMock','schoolsTabSession','performanceMock','ownAttendanceMock','attendanceRateMock','studentOverviewMock','paperMock',
  app.replaceAll("import('./school-certified-grade-trends.mjs?v=1')","window.gradeTrendMock()").replaceAll("import('./school-student-followups.mjs?v=1')","window.studentFollowupsMock()").replaceAll("import('./school-parent-action-inbox.mjs?v=1')","window.parentActionInboxMock()").replaceAll("import('./school-platform-school-controls.mjs?v=1')","window.platformSchoolControlsMock()").replaceAll("import('./school-guardian-performance.mjs?v=1')","window.guardianPerformanceMock()").replaceAll("import('./school-family-services.mjs?v=1')","window.familyUiMock()").replaceAll("import('./school-guardian-exams.mjs?v=1')","window.guardianExamsMock()").replaceAll("import('./school-security.mjs?v=2')","window.schoolSecurityMock()").replaceAll("import('./school-live-freshness.mjs?v=1')","window.liveNavMock()").replaceAll("import('./school-pending-badges.mjs?v=1')","window.pendingBadgeMock()").replaceAll("import('./school-teacher-appointments.mjs?v=live-refresh-1')","window.teacherAppointmentsMock()").replaceAll("import('./school-employee-attendance.mjs?v=status-and-deductions-1')","window.employeeAttendanceMock()").replaceAll("import('./school-guardian-leave.mjs?v=batch-1')","window.parentLeaveMock()").replaceAll("import('./school-parent-fees.mjs?v=guardian-documents-1')","window.parentFeesMock()").replaceAll("import('./school-guardian-timetable.mjs?v=live-refresh-1')","window.parentTimetableMock()").replaceAll("import('./school-parent-overview.mjs?v=family-1')","window.parentOverviewMock()").replaceAll("import('./school-guardian-classes.mjs?v=2')","window.guardianClassesMock()").replaceAll("import('./school-guardian-attendance.mjs?v=1')","window.guardianAttendanceMock()").replaceAll("import('./school-branch-scope.mjs?v=5')","window.branchResumeMock()").replaceAll("import('./school-public-site-insights.mjs?v=owner-layout-2')","window.websiteStatsMock()").replaceAll("import('./school-public-site-settings.mjs?v=1')","window.publicSiteSettingsMock()").replaceAll("import('./school-profile-photo.mjs?v=avatar-spacing-1')","window.schoolProfilePhotoMock()").replaceAll("import('./school-monthly-fees.mjs?v=monthly-fee-dialogs-1')","window.studentFeeMock()").replaceAll("import('./school-exams.mjs?v=shareable-result-1')","window.schoolExamsMock()").replaceAll("import('./school-my-class-dashboard.mjs?v=1')","window.classDashboardMock()").replaceAll("import('./school-teacher-performance.mjs?v=1')","window.teacherPerformanceMock()").replaceAll("import('./school-lesson-feedback.mjs?v=1')","window.lessonFeedbackMock()").replaceAll("import('./school-paper-builder.mjs?v=teacher-paper-1')","paperMock()").replaceAll("import('./school-teacher-timetable.mjs?v=1')","reviewModule()").replaceAll("import('./school-student-overview.mjs?v=calendar-preview-1')","studentOverviewMock()").replaceAll("import('./school-student-attendance-calendar.mjs?v=lesson-colors-1')","ownAttendanceMock()").replaceAll("import('./school-student-attendance-rate.mjs?v=2')","attendanceRateMock()").replaceAll("import('./school-student-performance.mjs?v=unified-1')","performanceMock()").replaceAll("import('./school-timetable-today.mjs?v=1')","todayTimetableMock()").replaceAll("import('./school-teacher-overview.mjs?v=charts-1')","teacherOverviewMock()").replaceAll("import('./school-teacher-my-profile.mjs?v=own-avatar-1')","teacherProfileMock()").replaceAll("import('./school-assignment-gradebook.mjs?v=1')","assignmentGradebookMock()").replaceAll("import('./school-student-login-requests.mjs?v=1')","loginReviewMock()").replaceAll("import('./school-timetable-review.mjs?v=exact-start-1')","reviewModule()").replaceAll("import('./school-timetable-planner.mjs?v=exact-start-1')","createModule()").replaceAll("import('./school-admin-overview.mjs?v=charts-1')","overviewModule()").replaceAll("import('./school-attendance.mjs?v=teacher-locked-actions-1')","attendanceMock()").replaceAll("import('./school-admissions.mjs?v=simpler-result-details-1')","admissionsMock()").replaceAll("import('./school-student-profile.mjs?v=own-avatar-1')","studentMock()").replaceAll("import('./platform-admin.mjs?v=overview-charts-1')","platformMock()").replaceAll("import('./school-memberships.mjs?v=membership-approval-4')","mountPlanMock()").replace("import('./school-monthly-payroll.mjs?v=live-payroll-credit-1')","payrollMock()").replace("import('./school-inventory-visitors.mjs')","inventoryMock()").replace("import('./academic-reports.js?v=student-records-1')","reportsMock()").replace("import('./school-campus-services.mjs')","campusMock()").replace("import('./school-calendar-progression.js?v=event-export-1')","calendarMock()")+'\nreturn {state,submitLogin,submitMfa,openPage,submitRecord,resetSession,refreshPlatformRequests,libraryDetails,routeDetails,homeworkDetails,switchTenant,recordLinks,details,openSchoolPicker,loadSchoolPicker,selectSchoolFromPicker,refreshWorkspaceSession,sessionTokenProvider,sessionOf:()=>authSession,restoreSessionFixture:session=>startSession(session,++requestEpoch,true)};'
)(document,window,fetch,()=>{},(cb,delay)=>{if(delay===250)timedTick=cb;return 0;},class Stub{constructor(form){this.data=form.data}[Symbol.iterator](){return Object.entries(this.data)[Symbol.iterator]()};getAll(key){return this.data[key]===undefined?[]:[this.data[key]].flat()}},mountPlanMock,payrollMock,inventoryMock,reportsMock,campusMock,calendarMock,platformMock,studentMock,admissionsMock,attendanceMock,async()=>({renderSchoolAdminOverview}),async()=>({
 mountDraftWorkbench:(_root,opts)=>{workbenchMount=opts;return ()=>{};},
 mountTeacherTimetable:(_root,opts)=>{teacherClassTimetableMount=opts;return ()=>{};},
 mountPublishedTimetable:(_root,opts)=>{publishedMount=opts;return ()=>{};}
}),async()=>({mountTimetablePlanner:(_root,opts)=>{generatorMount=opts;return ()=>{};}}),loginReviewMock,teacherOverviewMock,teacherProfileMock,assignmentGradebookMock,todayTimetableMock,()=>familyStore,performanceMock,ownAttendanceMock,attendanceRateMock,studentOverviewMock,paperMock);
const signin=async()=>{$('email').value='fixture@example.test';$('password').value='fixture';await ctx.submitLogin({preventDefault(){}});await new Promise(resolve=>setImmediate(resolve))};
await signin();
assert.match($('nav').innerHTML,/School Performance/);
assert.doesNotMatch($('nav').innerHTML,/Lesson Feedback/);
await ctx.openPage('School Performance');assert.equal(schoolPerformanceMount.current(),true);
await ctx.openPage('Overview');assert.equal(schoolPerformanceMount.current(),false);
await assert.rejects(async()=>schoolPerformanceMount.call('schools_school_feedback_summary',{}));
await ctx.openPage('Attendance');
assert.equal(ctx.state.schools.length,1);
assert.equal(ctx.state.school.id,'tenant-a');
assert.ok(attendanceMount.live());
await attendanceMount.records('school_students','id,display_name');
assert(requests.filter(r=>r.path.includes('school_students')).every(r=>r.path.includes('school_id=eq.tenant-a')));
assert(requests.some(r=>r.path.endsWith('/schools_membership_gate')&&r.headers.Authorization==='Bearer aal1'));
assert.equal($('password').value,'');
const form=el();form.dataset={form:'attendance'};form.data={id:'student',status:'present'};
await attendanceMount.rpc('schools_set_attendance',{p_school_id:'tenant-a',p_student_id:'student',p_status:'present'});
assert(requests.some(r=>r.path.includes('schools_set_attendance')&&JSON.parse(r.body).p_school_id==='tenant-a'));
await ctx.openPage('Library');await ctx.libraryDetails('title');
assert.match($('circulation').innerHTML,/BOOK-1/);assert.match($('circulation').innerHTML,/Check out a copy/);
await ctx.openPage('Transport');await ctx.routeDetails('route');
assert.match($('route-detail').innerHTML,/First stop/);assert.match($('route-detail').innerHTML,/Allocate a student/);
const routeRequest=requests.find(r=>r.path.includes('school_transport_routes'));
assert.match(decodeURIComponent(routeRequest.path),/select=id,name,vehicle_label,capacity,driver_user_id/);
assert(requests.some(r=>r.path.includes('schools_directory_choices')&&JSON.parse(r.body).p_purpose==='library'));
assert(requests.some(r=>r.path.includes('schools_directory_choices')&&JSON.parse(r.body).p_purpose==='transport'));
ctx.resetSession();features={library:false,transport:false,inventory:false,visitors:false,canteen:false,hostel:false};await signin();
assert.doesNotMatch($('nav').innerHTML,/data-target="(Library|Transport|Inventory|Visitors|Canteen|Hostel)"/);
const disabledStart=requests.length;await ctx.openPage('Library');await ctx.openPage('Transport');
assert(!requests.slice(disabledStart).some(r=>/school_library|school_transport/.test(r.path)));
ctx.resetSession();features={library:true,transport:true,inventory:true,visitors:true,canteen:true,hostel:true};role='accountant';await signin();let financeStart=requests.length;await ctx.openPage('Fees & finance');
assert.match($('screen').innerHTML,/Issue invoice/);
assert(requests.slice(financeStart).some(r=>r.path.includes('schools_directory_choices')&&JSON.parse(r.body).p_purpose==='finance'));
assert(!requests.slice(financeStart).some(r=>r.path.includes('/school_students?')));
emptyDirectory=true;await ctx.openPage('Fees & finance');assert.match($('screen').innerHTML,/No eligible students/);assert.doesNotMatch($('screen').innerHTML,/Issue invoice/);emptyDirectory=false;
ctx.resetSession();role='student';await signin();
assert.match($('nav').innerHTML,/Lesson Feedback/);
assert.doesNotMatch($('nav').innerHTML,/School Performance/);
await ctx.openPage('Lesson Feedback');assert.equal(lessonFeedbackMount.current(),true);
await ctx.openPage('School Performance');assert.equal(ctx.state.screen,'Lesson Feedback');
await ctx.openPage('Attendance');assert.equal(lessonFeedbackMount.current(),false);

assert.doesNotMatch($('screen').innerHTML,/data-form="attendance"/);
assert.match($('nav').innerHTML,/data-target="My performance"/);
assert.ok(ownAttendanceMount.current());assert.ok(!attendanceMount.live());
await ownAttendanceMount.rpc('schools_my_attendance_summary',{p_anchor:'2026-06-01',p_student_id:'wrong',p_period:'year'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_period:'month',p_anchor:'2026-06-01'});
await ownAttendanceMount.rpc('schools_my_attendance_day',{p_day:'2026-06-01',p_school_id:'wrong',p_student_id:'wrong'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_day:'2026-06-01'});
assert.throws(()=>ownAttendanceMount.rpc('schools_my_attendance_day',{p_day:'not-a-date'}));

await ctx.openPage('My performance');
assert.ok(!ownAttendanceMount.current());assert.ok(attendanceRateMount.current());assert.equal(performanceMount.studentId,null);
await attendanceRateMount.call('schools_my_attendance_summary',{p_period:'year',p_anchor:'2026-06-01',p_school_id:'other'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_period:'year',p_anchor:'2026-06-01'});
assert.doesNotMatch($('screen').innerHTML,/calendar and dates/);
await ctx.openPage('Library');await ctx.libraryDetails('title');assert.doesNotMatch($('circulation').innerHTML,/Check out a copy/);let previous=requests.length;await ctx.submitRecord(form);assert.equal(requests.length,previous);
await ctx.openPage('Learning');await ctx.homeworkDetails('assignment');
assert.match($('homework-details').innerHTML,/Submit your response/);
const homework=el();homework.dataset={form:'homeworkResponse'};homework.data={assignment:'assignment',student:'00000000-0000-4000-8000-000000000001',answer:'<Sample student response>'};
await ctx.submitRecord(homework);await ctx.homeworkDetails('assignment');
assert.match($('homework-details').innerHTML,/&lt;Sample student response&gt;/);assert.doesNotMatch($('homework-details').innerHTML,/Submit your response/);
ctx.resetSession();role='teacher';await signin();await ctx.openPage('Learning');await ctx.homeworkDetails('assignment');assert.match($('homework-details').innerHTML,/Give private feedback/);
assert.match($('screen').innerHTML,/Post now/);assert.match($('screen').innerHTML,/Schedule/);
const assignmentForm=$('screen').querySelector('form[data-form="teacherAssignment"]');
const lessonClassChoice=assignmentForm.querySelector('[name=class]'),lessonSubjectChoice=assignmentForm.querySelector('[name=subject]'),postingMode=assignmentForm.querySelector('[name=mode]');
lessonClassChoice.value=learningClass;lessonClassChoice.events.change();
assert.match(lessonSubjectChoice.innerHTML,/Linked science/);assert.doesNotMatch(lessonSubjectChoice.innerHTML,/Other linked maths/);
postingMode.value='schedule';postingMode.events.change();
assert.equal(assignmentForm.querySelector('[name=schedule_at]').required,true);
assert.equal(assignmentForm.querySelector('[data-assignment-schedule]').hidden,false);
assert.match($('screen').innerHTML, /Assignment title.*name="title"/);
assert.match($('screen').innerHTML,/data-open-learning-create[^>]*>Add assignment/);
assert.match($('screen').innerHTML,/<dialog id="learning-create-dialog"/);
const learningCreateClick=attr=>document.events.click({target:{closest:()=>({dataset:{},hasAttribute:n=>n===attr})}});
learningCreateClick('data-open-learning-create');assert.equal($('learning-create-dialog').open,true);
learningCreateClick('data-close-learning-create');assert.equal($('learning-create-dialog').open,false);

assert.match($('screen').innerHTML, /<textarea name="instructions" rows="7" maxlength="6000"/);
assert.match($('screen').innerHTML,/Total marks.*name="total_marks"/);
assert.match($('screen').innerHTML,/Passing marks.*name="pass_marks"/);
assert.doesNotMatch(readFileSync(new URL('../app.html',import.meta.url),'utf8'), /Design preview/);
const teacherAssignment=el();teacherAssignment.dataset={form:'teacherAssignment'};
teacherAssignment.data={class:learningClass,subject:otherLearningSubject,title:'Scheduled worksheet',instructions:'Practice',total_marks:'20',pass_marks:'10',due:'2099-02-02T10:00',mode:'schedule',schedule_at:'2099-02-01T10:00'};
const postedRows=()=>requests.filter(r=>r.path.endsWith('schools_post_assignment')||r.path.endsWith('schools_post_marked_assignment'));
await ctx.submitRecord(teacherAssignment);assert.equal(postedRows().length,0);
teacherAssignment.data.subject=learningSubject;teacherAssignment.data.schedule_at='';
await ctx.submitRecord(teacherAssignment);assert.equal(postedRows().length,0);
teacherAssignment.data.schedule_at='2099-02-01T10:00';teacherAssignment.data.pass_marks='21';await ctx.submitRecord(teacherAssignment);assert.equal(postedRows().length,0);
teacherAssignment.data.pass_marks='10';await ctx.submitRecord(teacherAssignment);
assert.deepEqual(JSON.parse(postedRows().at(-1).body),{p_school_id:'tenant-a',p_class_id:learningClass,p_subject_id:learningSubject,p_title:'Scheduled worksheet',p_instructions:'Practice',p_due_at:new Date('2099-02-02T10:00').toISOString(),p_schedule_at:new Date('2099-02-01T10:00').toISOString(),p_submission_type:'online',p_total_marks:20,p_pass_marks:10});
assert.match($('screen').innerHTML,/Assignment scheduled/);assert.doesNotMatch($('screen').innerHTML,/Publish draft/);
teacherAssignment.data={...teacherAssignment.data,mode:'now',title:'Immediate worksheet'};
await ctx.submitRecord(teacherAssignment);
assert.equal(JSON.parse(postedRows().at(-1).body).p_schedule_at,null);
assert.match($('screen').innerHTML,/Assignment posted/);
await ctx.homeworkDetails('assignment');
homework.dataset.form='homeworkFeedback';homework.data.answer='<Private teacher note>';await ctx.submitRecord(homework);await ctx.homeworkDetails('assignment');
assert.match($('homework-details').innerHTML,/&lt;Private teacher note&gt;/);assert.doesNotMatch($('homework-details').innerHTML,/Give private feedback/);
const learningTab=async name=>{document.events.click({target:{closest:selector=>selector==='button'?{dataset:{learningView:name},hasAttribute:()=>false}:null}});await new Promise(resolve=>setImmediate(resolve));};
assert.match($('screen').innerHTML,/Physical submission/);assert.doesNotMatch($('screen').innerHTML,/Create quiz/);
teacherAssignment.data={...teacherAssignment.data,submission_type:'physical',title:'Physical worksheet'};
await ctx.submitRecord(teacherAssignment);
assert.equal(JSON.parse(postedRows().at(-1).body).p_submission_type,'physical');
await ctx.homeworkDetails(physicalId);assert.match($('homework-details').innerHTML,/Hand in your work/);assert.doesNotMatch($('homework-details').innerHTML,/Submit your response/);
await learningTab('quizzes');
assert.match($('screen').innerHTML,/data-open-learning-create[^>]*>Create quiz/);assert.doesNotMatch($('screen').innerHTML,/Physical worksheet|Physical submission|Online submission|name="total_marks"/);
const quizDraft={...teacherAssignment.data,submission_type:'quiz',title:'Quiz example',quiz_count:'1',quiz_0_prompt:'What is <2+2>?',quiz_0_count:'2',quiz_0_option_0:'<4>',quiz_0_option_1:'5',quiz_0_correct:''};
teacherAssignment.data=quizDraft;const postedBeforeQuiz=postedRows().length;
const deadlineMarkup=$('screen').innerHTML;
assert.match(deadlineMarkup,/Quiz deadline \(your local time\)[\s\S]*?name="due"[\s\S]*?required[\s\S]*?data-quiz-composer/);
const focusDue=teacherAssignment.querySelector('[name=due]');let focused=false;focusDue.focus=()=>{focused=true;};
teacherAssignment.data={...quizDraft,due:''};await ctx.submitRecord(teacherAssignment);
assert.equal(postedRows().length,postedBeforeQuiz);assert(focused);
assert.match(teacherAssignment.querySelector('[role=status]').textContent,/Enter a date and time in Quiz deadline/);
teacherAssignment.data={...quizDraft,mode:'schedule',due:'2098-01-01T10:00',schedule_at:'2099-01-01T10:00'};
await ctx.submitRecord(teacherAssignment);
assert.equal(postedRows().length,postedBeforeQuiz);assert.match(teacherAssignment.querySelector('[role=status]').textContent,/Quiz deadline must be later than Post at/);
teacherAssignment.data=quizDraft;
await ctx.submitRecord(teacherAssignment);assert.equal(postedRows().length,postedBeforeQuiz);
teacherAssignment.data.quiz_0_correct='0';await ctx.submitRecord(teacherAssignment);
assert.deepEqual(JSON.parse(postedRows().at(-1).body).p_questions,[{...quizChoices[0],correct_option:0}]);
assert.match($('screen').innerHTML,/Quiz posted/);assert.equal(ctx.state.learningView,'quizzes');
await ctx.homeworkDetails(quizId);assert.match($('homework-details').innerHTML,/Correct answer: &lt;4&gt;/);assert.match($('homework-details').innerHTML,/Missed student[\s\S]*?Fail · Not attempted/);
assert.match($('homework-details').innerHTML,/Passed student[\s\S]*?Pass/);
assert.match($('screen').innerHTML,/Passing marks \(optional\)/);
const rulesPosts=()=>requests.filter(r=>r.path.endsWith('schools_post_quiz_with_rules'));
teacherAssignment.data={...teacherAssignment.data,title:'Quiz with passing marks',passing_marks:'2'};
await ctx.submitRecord(teacherAssignment);
assert.equal(rulesPosts().length,0);assert.match(teacherAssignment.querySelector('[role=status]').textContent,/whole number/);
teacherAssignment.data.passing_marks='1';await ctx.submitRecord(teacherAssignment);
assert.equal(JSON.parse(rulesPosts().at(-1).body).p_duration_minutes,null);
assert.equal(JSON.parse(rulesPosts().at(-1).body).p_passing_marks,1);
teacherAssignment.data={...teacherAssignment.data,title:'Timed quiz example',duration_minutes:'15',passing_marks:'2',quiz_count:'2',quiz_1_prompt:'Question 2',quiz_1_count:'2',quiz_1_option_0:'A',quiz_1_option_1:'B',quiz_1_correct:'1'};
await ctx.submitRecord(teacherAssignment);
assert.equal(JSON.parse(rulesPosts().at(-1).body).p_duration_minutes,15);
assert.equal(JSON.parse(rulesPosts().at(-1).body).p_passing_marks,2);
ctx.resetSession();role='student';await signin();await ctx.openPage('Learning');await learningTab('quizzes');
assert.doesNotMatch($('screen').innerHTML,/Create quiz/);
await ctx.homeworkDetails(quizId);
assert.match($('homework-details').innerHTML,/What is &lt;2\+2&gt;/);assert.match($('homework-details').innerHTML,/Submit quiz/);
assert.doesNotMatch($('homework-details').innerHTML,/Correct answer|correct_option/);
const quizForm=el();quizForm.dataset={form:'submitQuiz'};quizForm.data={assignment:quizId};
const quizSubmits=()=>requests.filter(r=>r.path.endsWith('schools_submit_assignment_quiz'));
await ctx.submitRecord(quizForm);assert.equal(quizSubmits().length,0);
quizForm.data.quiz_answer_0='0';await ctx.submitRecord(quizForm);
assert.deepEqual(JSON.parse(quizSubmits().at(-1).body),{p_school_id:'tenant-a',p_assignment_id:quizId,p_answers:[0]});
assert.match($('homework-details').innerHTML,/Score: 1 \/ 1/);assert.doesNotMatch($('homework-details').innerHTML,/Submit quiz/);
await ctx.submitRecord(quizForm);assert.equal(quizSubmits().length,1);
await ctx.homeworkDetails(quizId);assert.match($('homework-details').innerHTML,/Score: 1 \/ 1/);
const timedPanel=$('homework-details');
await ctx.homeworkDetails(timedId);
assert.match(timedPanel.innerHTML,/Start quiz/);
assert.doesNotMatch(timedPanel.innerHTML,/Timed question alpha/);
assert.equal(timedStarted,false);
await timedPanel.querySelector('[data-timed-start]').events.click();
assert.match(timedPanel.innerHTML,/Timed question alpha/);
const timedForm=timedPanel.querySelector('[data-timed-form]');
const choice=(i,n)=>timedForm.events.change({target:{name:'quiz_answer_'+i,value:String(n)}});
const micro=()=>new Promise(resolve=>setImmediate(resolve));
choice(0,1);await micro();
assert.match(timedForm.querySelector('[role=status]').textContent,/Only saved choices count/);
timedSaveHold=true;
timedPanel.querySelector('[data-timed-retry]').events.click();await micro();
choice(1,0);choice(0,0);
const resolveSave=timedSaveHold;timedSaveHold=null;resolveSave();await micro();
assert.deepEqual(timedAnswers,[0,0]);
timedRemaining=100;
await ctx.homeworkDetails(timedId);
assert.match(timedPanel.innerHTML,/name="quiz_answer_0" value="0" checked/);
assert.match(timedPanel.innerHTML,/name="quiz_answer_1" value="0" checked/);
timedExpired=true;
await new Promise(resolve=>setTimeout(resolve,120));timedTick();await micro();
assert.match(timedPanel.innerHTML,/<strong>Fail\.<\/strong> Score: 1 \/ 2/);
timedNoAttempt=true;await ctx.homeworkDetails(timedId);assert.match(timedPanel.innerHTML,/Fail · Not attempted/);assert.doesNotMatch(timedPanel.innerHTML,/Score:|Start quiz|Timed question alpha/);
ctx.resetSession();role='parent';await signin();await ctx.openPage('Learning');await ctx.homeworkDetails('assignment');assert.match($('homework-details').innerHTML,/Private feedback/);assert.doesNotMatch($('homework-details').innerHTML,/Give private feedback|Submit your response/);
assert(!($('nav').innerHTML.includes('School membership')));
ctx.resetSession();role='owner';await signin();await ctx.openPage('Learning');assert.match($('screen').innerHTML,/data-form="assignment"/);assert.doesNotMatch($('screen').innerHTML,/data-form="teacherAssignment"/);await learningTab('quizzes');assert.match($('screen').innerHTML,/Create quiz/);await ctx.openPage('School membership');assert.equal(membershipMount.schoolId,'tenant-a');assert.equal(membershipMount.platform,false);
await ctx.openPage('Fees & finance');await ctx.details('receipts','invoice');
assert.match($('fee-receipts').innerHTML,/External refund/);
assert.match($('fee-receipts').innerHTML,/max="650"/);
assert.match($('fee-receipts').innerHTML,/&lt;Refund receipt note&gt;/);
const refund=el();refund.dataset={form:'refund'};refund.data={id:'invoice',payment:'original-payment',amount:'300',reason:'Returned cash'};
let trialRefundStart=requests.length;await ctx.submitRecord(refund);assert(!requests.slice(trialRefundStart).some(r=>r.path.includes('schools_record_fee_refund')));
refund.data.confirm='yes';refund.data.reason=' ';trialRefundStart=requests.length;await ctx.submitRecord(refund);assert(!requests.slice(trialRefundStart).some(r=>r.path.includes('schools_record_fee_refund')));refund.data.reason='Returned cash';refund.data.amount='651';trialRefundStart=requests.length;await ctx.submitRecord(refund);assert(!requests.slice(trialRefundStart).some(r=>r.path.includes('schools_record_fee_refund')));
refund.data.amount='300';failRefund=true;trialRefundStart=requests.length;await ctx.submitRecord(refund);
failRefund=false;await ctx.submitRecord(refund);
const refundRequests=requests.slice(trialRefundStart).filter(r=>r.path.includes('schools_record_fee_refund')).map(r=>JSON.parse(r.body));
assert.equal(refundRequests.length,2);assert.equal(refundRequests[0].p_request_id,refundRequests[1].p_request_id);assert.equal(refundRequests[1].p_payment_id,'original-payment');
await ctx.openPage('School membership');
const oldMount=membershipMount;await ctx.openPage('Attendance');await assert.rejects(async()=>oldMount.rpc('schools_current_plan',{p_school_id:'tenant-a'}));
ctx.resetSession();isPlatform=true;await signin();ctx.switchTenant('_platform');await ctx.openPage('Membership plans');
assert.equal(membershipMount.platform,true);assert.equal(membershipMount.schoolId,null);isPlatform=false;
ctx.resetSession();role='owner';await signin();await ctx.openPage('Academic settings');
assert.match($('screen').innerHTML,/Synthetic brand/);assert.match($('screen').innerHTML,/Create branch/);assert.match($('screen').innerHTML,/Autumn term/);
const settingsForm=el();settingsForm.dataset={form:'saveYear'};settingsForm.data={name:'Example academic year',start:'2030-09-01',end:'2031-06-30'};
await ctx.submitRecord(settingsForm);
assert(requests.some(r=>r.path.includes('schools_save_academic_year')&&JSON.parse(r.body).p_school_id==='tenant-a'));
await ctx.openPage('Students');
assert.doesNotMatch($('nav').innerHTML,/Academic reports/);
assert.match($('screen').innerHTML,/<button[^>]+data-student-records>Student records<\/button>/);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{},hasAttribute:n=>n==='data-student-records'}:null}});
await new Promise(resolve=>setImmediate(resolve));
assert.equal($('student-records-dialog').open,true);
assert.deepEqual(reportsMount.roles,['owner']);assert.equal(reportsMount.recordsPopup,true);
assert.equal(ctx.state.screen,'Students');
$('student-records-dialog').close();assert.equal($('student-records-dialog').open,false);
await ctx.openPage('Inventory');assert.equal(inventoryMount.mode,'inventory');assert.equal(reportCleanup,1);
await ctx.openPage('Visitors');assert.equal(inventoryMount.mode,'visitors');
await ctx.openPage('Hostel');assert.equal(campusMount.mode,'hostel');assert.deepEqual(campusMount.roles,['owner']);
await ctx.openPage('Canteen');assert.equal(campusMount.mode,'canteen');
await ctx.openPage('Calendar');assert.equal(calendarMount.schoolId,'tenant-a');
await ctx.openPage('Documents');assert.match($('screen').innerHTML,/Sample policy/);assert.match($('screen').innerHTML,/Recent membership audit/);assert.equal(reportCleanup,2);
const docForm=el();docForm.dataset={form:'documentRegister'};docForm.data={title:'Sample form',kind:'form',extension:'pdf'};
await ctx.submitRecord(docForm);assert(requests.some(r=>r.path.includes('schools_register_document')&&JSON.parse(r.body).p_title==='Sample form'));
await ctx.openPage('Staff time');assert.match($('screen').innerHTML,/Clock in/);
const workForm=el();workForm.dataset={form:'staffIn'};workForm.data={};await ctx.submitRecord(workForm);
assert.match($('screen').innerHTML,/Clock out/);
workForm.dataset.form='staffOut';workForm.data={entry:'wrong-shift'};let clockStart=requests.length;await ctx.submitRecord(workForm);
assert(!requests.slice(clockStart).some(r=>r.path.includes('schools_staff_clock_out')));
workForm.data.entry='shift-example';await ctx.submitRecord(workForm);assert.match($('screen').innerHTML,/Clock in/);
assert(requests.some(r=>r.path.includes('schools_staff_clock_out')&&JSON.parse(r.body).p_entry_id==='shift-example'));
assert.match($('screen').innerHTML,/Verified clock-out \(UTC\)/);
assert.match($('screen').innerHTML,/Other staff member/);
const correction=el();correction.dataset={form:'staffCorrect'};correction.data={entry:'other-shift',verified:'2025-01-01T09:59',reason:'Verified staff exit'};
let correctionMark=requests.length;await ctx.submitRecord(correction);assert(!requests.slice(correctionMark).some(r=>r.path.includes('schools_hr_close_staff_time')));
correction.data.verified='2025-01-01T11:00';await ctx.submitRecord(correction);
const sentCorrection=requests.slice(correctionMark).find(r=>r.path.includes('schools_hr_close_staff_time'));
assert.deepEqual(JSON.parse(sentCorrection.body),{p_school_id:'tenant-a',p_entry_id:'other-shift',p_clocked_out_at:'2025-01-01T11:00:00.000Z',p_reason:'Verified staff exit'});
assert.doesNotMatch($('screen').innerHTML,/Save audited clock-out|Verified staff exit/);
correctionMark=requests.length;await ctx.submitRecord(correction);assert(!requests.slice(correctionMark).some(r=>r.path.includes('schools_hr_close_staff_time')));
timeOpen=true;await ctx.openPage('Staff time');assert.doesNotMatch($('screen').innerHTML,/Save audited clock-out/);
correction.data.entry='shift-example';await ctx.submitRecord(correction);assert(!requests.slice(correctionMark).some(r=>r.path.includes('schools_hr_close_staff_time')));timeOpen=false;
ctx.resetSession();role='teacher';await signin();await ctx.openPage('Staff time');assert.doesNotMatch($('screen').innerHTML,/Manager action|Save audited clock-out/);
correctionMark=requests.length;await ctx.submitRecord(correction);assert.equal(requests.length,correctionMark);
ctx.resetSession();role='owner';await signin();
await ctx.openPage('Subjects');
assert.doesNotMatch($('screen').innerHTML,/data-form="subjectRename"/);
assert.match($('screen').innerHTML,/data-subject-profile=/);
assert.doesNotMatch($('screen').innerHTML,/data-form="subjectDelete"/);
assert.match($('screen').innerHTML,/data-add-subject/);
assert.match($('screen').innerHTML,/<dialog id="subject-create-dialog"/);
assert.match($('screen').innerHTML,/Branch · 2026/i);
assert.match($('screen').innerHTML,/Year 8 A/);
const subjectClass='00000000-0000-4000-8000-000000000088';
const subjectCreate=el();subjectCreate.dataset={form:'subject'};subjectCreate.data={name:'  Science  ',subject_class:[subjectClass]};
await ctx.submitRecord(subjectCreate);
assert.deepEqual(JSON.parse(requests.find(x=>x.path.endsWith('schools_create_subject_with_classes')).body),
 {p_school_id:'tenant-a',p_name:'Science',p_class_ids:[subjectClass],p_branch_id:null});
$('workspace').events.change({target:{id:'subject-class-filter',value:subjectClass}});
await new Promise(resolve=>setImmediate(resolve));
assert.match(requests.findLast(r=>r.path.includes('/school_subjects?')).path,/school_class_subjects.class_id=eq\.00000000-0000-4000-8000-000000000088/);
assert.match($('screen').innerHTML,/Only subjects assigned to the selected class/);
const subjectAction=el(),sampleSubject='00000000-0000-4000-8000-000000000099';
subjectAction.dataset={form:'subjectRename'};subjectAction.data={id:sampleSubject,expected:'Mathematics',name:'  Applied Mathematics  '};
await ctx.submitRecord(subjectAction);
assert.deepEqual(JSON.parse(requests.filter(r=>r.path.endsWith('schools_manage_subject')).at(-1).body),
 {p_school_id:'tenant-a',p_subject_id:sampleSubject,p_expected_name:'Mathematics',p_action:'rename',p_name:'Applied Mathematics'});
subjectAction.dataset.form='subjectDelete';
await ctx.submitRecord(subjectAction);
assert.match(subjectAction.querySelector('[role=status]').textContent,/No records were deleted/);
await ctx.openPage('Create timetable');
assert.match($('screen').innerHTML,/review it in Timetable draft/);
await generatorMount.rpc('schools_timetable_draft_checkout',{p_branch_id:'first',p_action:'generate',p_revision:0,p_input:{mode:'weekly',start:'2099-01-05'}});
generatorMount.navigate('Timetable draft','first');await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Timetable draft');assert.equal(workbenchMount.initial,'first');
assert.doesNotMatch($('nav').innerHTML,/data-target="Timetable draft"/);
assert.match($('nav').innerHTML,/data-target="Timetable" aria-current="page"/);
assert.match($('screen').innerHTML,/data-target="Timetable draft" aria-pressed="true">Draft/);

assert.doesNotMatch($('screen').innerHTML,/Generate draft|timetablePreview|reviewed batch/);
assert.equal((await workbenchMount.rpc('schools_timetable_draft_checkout',{p_branch_id:'first',p_action:'read'})).draft_id,'fixture');
assert(!requests.filter(r=>r.path.endsWith('schools_timetable_draft_checkout')).some(r=>JSON.parse(r.body).p_action==='publish'));
await ctx.openPage('Timetable');assert.ok(publishedMount.active());await publishedMount.call('2099-01-05');
assert(requests.some(r=>r.path.endsWith('schools_timetable_active_view')&&!('p_from' in JSON.parse(r.body))));
await ctx.openPage('Payroll');assert.equal(payrollMount.canPrepare,true);assert.equal(payrollMount.schoolId,'tenant-a');assert.equal(typeof payrollMount.rpc,'function');assert.equal(payrollMount.mountAttendanceReview,undefined);
ctx.resetSession();role='hr_manager';await signin();await ctx.openPage('Payroll');assert.equal(payrollMount.canPrepare,true);
ctx.resetSession();role='teacher';await signin();await ctx.openPage('Payroll');assert.equal(payrollMount.canPrepare,false);assert.equal(payrollMount.schoolId,'tenant-a');
ctx.resetSession();role='nurse';await signin();await ctx.openPage('Nurse follow-ups');
assert.match($('screen').children.at(-1).innerHTML,/not enabled for this school/);
assert(requests.some(r=>r.path.includes('schools_welfare_context')&&JSON.parse(r.body).p_school==='tenant-a'));
ctx.resetSession();role='parent';await signin();assert.equal(parentOverviewMount.current(),true);
const parentRosterStart=requests.length;
await parentOverviewMount.loadRoster().catch(()=>{});
assert.ok(requests.slice(parentRosterStart).some(r=>r.path.endsWith('/schools_guardian_attendance_children')));
assert.ok(!requests.slice(parentRosterStart).some(r=>r.path.endsWith('/schools_attendance_family_rollup')));
const parentFeesStart=requests.length;
await ctx.openPage('Fees & finance');assert.equal(parentFeesMount.active(),true);assert.equal(parentOverviewMount.current(),false);
await parentFeesMount.read('00000000-0000-4000-8000-000000000001',0);
assert.ok(requests.slice(parentFeesStart).some(r=>r.path.endsWith('/schools_parent_fee_overview')));
assert.ok(!requests.slice(parentFeesStart).some(r=>/school_fee_invoices|school_students/.test(r.path)));
const parentRefundStart=requests.length;await ctx.submitRecord(refund);assert.equal(requests.length,parentRefundStart);
assert.doesNotMatch($('nav').innerHTML,/data-target="(Inventory|Visitors|Payroll|Documents|Hostel|Staff time|Timetable draft)"/);
await ctx.openPage('Canteen');assert.deepEqual(campusMount.roles,['parent']);
assert.doesNotMatch($('nav').innerHTML,/data-target="(?:Students|Academic settings)"/);
const parentHiddenStart=requests.length;
await ctx.openPage('Academic settings');await ctx.openPage('Students');
assert.equal(ctx.state.screen,'Canteen');assert.equal(requests.length,parentHiddenStart);
await ctx.openPage('Family services');const family=$('screen').children.at(-1);
assert.match(family.children[1].innerHTML,/Request a meeting/);assert.match(family.children[1].innerHTML,/Open a ticket/);
assert.doesNotMatch(family.children[1].innerHTML,/Teacher account UUID/);
const req=family.children[1].querySelector('form[data-family=meetingRequest]');
const child=req.querySelector('[name=student]'), teachers=req.querySelector('[name=teacher]'), meet=req.querySelector('button[type=submit]'), retry=req.querySelector('[data-teacher-retry]');
assert.equal(meet.disabled,true);
let resume;
holdTeacher=new Promise(resolve=>{resume=resolve});
child.value='00000000-0000-4000-8000-000000000001';const oldChoice=child.events.change();
assert.match(teachers.innerHTML,/Loading assigned teachers/);
child.value='00000000-0000-4000-8000-000000000003';await child.events.change();
assert.match(teachers.innerHTML,/No assigned teachers/);assert.equal(meet.disabled,true);resume();await oldChoice;holdTeacher=null;
assert.match(teachers.innerHTML,/No assigned teachers/);
child.value='00000000-0000-4000-8000-000000000001';failTeacher=true;await child.events.change();
assert.match(teachers.innerHTML,/Teacher lookup unavailable/);assert.equal(retry.hidden,false);
failTeacher=false;await retry.events.click();
assert.match(teachers.innerHTML,/Example &lt;teacher&gt;/);assert.equal(meet.disabled,false);assert.equal(retry.hidden,true);
req.dataset={family:'meetingRequest'};
const newDate=new Date(Math.ceil(Date.now()/1800000)*1800000+3600000).toISOString();
req.data={student:child.value,teacher:'00000000-0000-4000-8000-000000000003',start:newDate};
let beforeMeet=requests.length;await family.events.submit({target:{closest:()=>req},preventDefault(){}});assert.equal(requests.length,beforeMeet);
req.data.teacher='00000000-0000-4000-8000-000000000002';await family.events.submit({target:{closest:()=>req},preventDefault(){}});
assert(requests.some(r=>r.path.includes('schools_family_request_meeting')&&JSON.parse(r.body).p_teacher_user_id===req.data.teacher));

const familyForm=el();familyForm.dataset={family:'ticketOpen'};familyForm.data={category:'support',subject:'Synthetic support enquiry'};
await family.events.submit({target:{closest:()=>familyForm},preventDefault(){}});
assert(requests.some(r=>r.path.includes('schools_family_open_ticket')&&JSON.parse(r.body).p_school_id==='tenant-a'));
ctx.resetSession();memberships=false;await signin();assert.match($('screen').innerHTML,/No school access yet/);
ctx.resetSession();memberships=true;role='owner';useMfa=true;await signin();
assert($('mfa').open);assert.equal(ctx.state.token,'');
$('factor').value='factor';$('code').value='100001';
await ctx.submitMfa({preventDefault(){}});
assert.equal(ctx.state.token,'aal2');assert.equal($('code').value,'');
ctx.resetSession();useMfa=false;await signin();await $('set-authenticator').events.click();
assert.equal($('setup-secret').textContent,'TEMP_FIXTURE');
$('mfa-setup').close();assert.equal($('setup-secret').textContent,'');
expire=true;await ctx.openPage('Students');assert.equal($('screen').hidden,true);assert.equal(ctx.state.token,'');
console.log('Schools workspace auth, MFA, tenant, policy-facing action and expiry fixture checks passed.');

ctx.resetSession();role='owner';memberships=true;isPlatform=false;gateState='none';
const beforeGate=requests.length;
await signin();assert.equal(ctx.state.screen,'Membership access');assert.equal(gateMount.gate.can_request,true);
assert.doesNotMatch($('nav').innerHTML,/Attendance|Admissions/);
await ctx.openPage('Attendance');
assert.equal(requests.slice(beforeGate).some(r=>r.path.includes('school_students')||r.path.includes('schools_feature_flags')),false);
gateState='pending';await ctx.openPage('Membership access');assert.equal(gateMount.gate.state,'pending');
gateState='active';await ctx.openPage('Membership access');assert.equal(ctx.state.screen,'Overview');
assert.match($('nav').innerHTML,/Attendance/);

ctx.resetSession();memberships=false;isPlatform=true;await signin();
await ctx.openPage('Requests');
assert.match($('screen').innerHTML,/Review pending platform requests across all schools/);
assert.equal(membershipMount.requestsOnly,true);
assert.match($('nav').innerHTML,/data-target="Requests"/);
const requestBadge=$('nav').querySelector('[data-platform-request-count]');
assert.equal(requestBadge.textContent,'2');assert.equal(requestBadge.hidden,false);
badgeStatus=503;await ctx.refreshPlatformRequests(true);assert.equal(requestBadge.hidden,true);assert.equal(requestBadge.textContent,'');
badgeStatus=200;badgeResult={total:1,membership:1};await ctx.refreshPlatformRequests(true);assert.equal(requestBadge.textContent,'1');
badgeStatus=403;await ctx.refreshPlatformRequests(true);assert.equal(ctx.state.platform,false);
assert.doesNotMatch($('nav').innerHTML,/data-target="Requests"/);assert.equal(requestBadge.hidden,true);

ctx.resetSession();memberships=false;isPlatform=true;badgeStatus=200;badgeResult={total:1,membership:1};await signin();
ctx.openSchoolPicker();await new Promise(resolve=>setImmediate(resolve));
assert.equal($('school-picker').open,true);
assert.match($('school-picker-rows').innerHTML,/Alpha School/);
$('school-picker-query').value='alpha';holdPickerA=true;
const stale=ctx.loadSchoolPicker();
$('school-picker-query').value='beta';await ctx.loadSchoolPicker();
assert.match($('school-picker-rows').innerHTML,/Beta School/);
releasePickerA();await stale;
assert.doesNotMatch($('school-picker-rows').innerHTML,/Alpha School/);
ctx.selectSchoolFromPicker(0);
assert.equal(ctx.state.school.id,'_platform');assert.equal(ctx.state.platformScope.id,selectorB.id);
assert.equal($('choose-school').textContent,'Beta School');
await ctx.openPage('School access');assert.equal(adminMount.school.id,selectorB.id);
const oldAdmin=adminMount;
await ctx.openPage('Membership plans');assert.equal(membershipMount.schoolId,selectorB.id);
assert.equal(oldAdmin.active(),false);assert.throws(()=>oldAdmin.rpc('schools_feature_flags',{p_school_id:selectorB.id}));
await ctx.openPage('Requests');assert.equal(membershipMount.schoolId,selectorB.id);
assert.match($('screen').innerHTML,/badge counts all schools/);
await ctx.openPage('Audit history');assert.equal(adminMount.school.id,selectorB.id);
ctx.resetSession();assert.equal(ctx.state.platformScope,null);assert.equal($('choose-school').hidden,true);
isPlatform=false;memberships=true;expire=false;const before=requests.length;await signin();ctx.openSchoolPicker();await new Promise(resolve=>setImmediate(resolve));
assert.match($('school-picker-rows').innerHTML,/Authorised school/);
assert.doesNotMatch($('school-picker-rows').innerHTML,/Alpha School|clear selection/);
assert.equal(requests.slice(before).some(v=>v.path.endsWith('schools_platform_school_picker')),false);
assert.deepEqual(JSON.parse(requests.find(v=>v.path.endsWith('schools_platform_school_picker')).body),{p_query:'',p_limit:26,p_offset:0});

ctx.resetSession();role='owner';await signin();
await ctx.openPage('Students');assert.match($('screen').innerHTML,/data-form="enrolStudent"/);assert.doesNotMatch($('screen').innerHTML,/name="number"/);
assert.match($('screen').innerHTML,/aria-label="Student directory"/);
assert.match($('screen').innerHTML,/<span class="teacher-avatar student-card-avatar" aria-hidden="true">FS<\/span>/);
assert.doesNotMatch($('screen').innerHTML,/Guardian \/ student links/);
const firstStudentCard={dataset:{studentDetails:'00000000-0000-4000-8000-000000000001'},hasAttribute:()=>false};
document.events.click({target:{closest:selector=>selector==='button'?firstStudentCard:null}});
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Student details');
assert.equal(studentMount.studentId,firstStudentCard.dataset.studentDetails);
assert.match($('screen').innerHTML,/Student performance/);
const openPerformance=async id=>{
 const trigger={dataset:{studentPerformance:id},hasAttribute:k=>k==='data-student-performance'};
 document.events.click({target:{closest:selector=>selector==='button'?trigger:null}});
 await new Promise(resolve=>setImmediate(resolve));
};
const previousPerformanceMount=performanceMount;await openPerformance('00000000-0000-4000-8000-000000000003');assert.equal(performanceMount,previousPerformanceMount);
await openPerformance(firstStudentCard.dataset.studentDetails);
assert.equal(performanceMount.studentId,firstStudentCard.dataset.studentDetails);assert.ok(performanceMount.current());
await performanceMount.call('schools_assessment_performance',{p_school_id:'other',p_student_id:'other',p_limit:100});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_student_id:firstStudentCard.dataset.studentDetails,p_limit:100,p_branch_id:null});
$('student-performance-dialog').close();assert.ok(!performanceMount.current());

await ctx.openPage('Students');
const enrol=el();enrol.dataset={form:'enrolStudent'};enrol.data={name:'New fictional student',class:'class-one',number:'must-not-send',user:'must-not-send'};
enrol.data.class=ctx.state.cache.classes[0].id;
await ctx.submitRecord(enrol);
assert.deepEqual(JSON.parse(requests.find(r=>r.path.endsWith('schools_enrol_student')).body),{p_school_id:'tenant-a',p_class_id:enrol.data.class,p_display_name:'New fictional student'});
assert.equal(ctx.state.screen,'Student details');assert.equal(studentMount.studentId,'00000000-0000-4000-8000-000000000004');assert.equal(studentMount.own,false);assert.equal(typeof studentMount.onDeleted,'function');
await ctx.openPage('Students');
assert.match($('screen').innerHTML,/data-open-student-requests/);
assert.doesNotMatch($('nav').innerHTML,/Student requests|Student profile requests|Student login requests/);
const requestButton={dataset:{},hasAttribute:k=>k==='data-open-student-requests'};
const showRequests=()=>document.events.click({target:{closest:selector=>selector==='button'?requestButton:null}});
showRequests();await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Students');assert.ok($('student-requests-dialog').open);
assert.ok(reviewMount.current());assert.ok(loginReviewMount.current());assert.equal(studentMount.current(),false);
await reviewMount.call('schools_student_profile_requests',{p_limit:21,p_offset:0});await loginReviewMount.call({});
assert(requests.some(r=>r.path.endsWith('schools_student_profile_requests_scoped')&&JSON.parse(r.body).p_branch_id===null));
assert(requests.some(r=>r.path.endsWith('schools_review_student_access_requests')&&JSON.parse(r.body).p_branch_id===null));
$('student-requests-dialog').close();assert.ok(!reviewMount.current());assert.ok(!loginReviewMount.current());
ctx.state.branch={id:'selected-branch',name:'Selected branch'};
showRequests();await new Promise(resolve=>setImmediate(resolve));
await loginReviewMount.call({p_branch_id:'wrong'});
assert.equal(JSON.parse(requests.at(-1).body).p_branch_id,'selected-branch');
$('student-requests-dialog').close();
ctx.resetSession();assert.equal($('my-profile').hidden,true);role='student';await signin();
assert.equal($('my-profile').hidden,false);
assert.doesNotMatch($('nav').innerHTML,/My profile/);
await $('my-profile').events.click();
assert.equal(studentMount.studentId,null);assert.equal(studentMount.own,true);
await ctx.openPage('Learning');assert.match($('screen').innerHTML,/data-learning-view="in_class"/);
await learningTab('in_class');assert.match($('screen').innerHTML,/my-in-class-results/);
assert.equal(performanceMount.view,'in_class');
await performanceMount.call('schools_my_in_class_results',{p_limit:11,p_offset:0,p_school_id:'other'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_limit:11,p_offset:0});
await ctx.openPage('My profile');

await openPerformance('own');assert.equal(performanceMount.studentId,null);
$('student-performance-dialog').close();

assert.doesNotMatch($('nav').innerHTML,/Student requests/);
assert.match($('nav').innerHTML,/data-target="My Class"/);
assert.doesNotMatch($('nav').innerHTML,/data-target="(?:Classes|Students|Academic settings)"/);
const deniedAcademicSettings=requests.length;
await ctx.openPage('Academic settings');
assert.equal(requests.length,deniedAcademicSettings);
const beforeMyClass=requests.length;
await ctx.openPage('Students');
await ctx.openPage('Classes');
assert.equal(requests.length,beforeMyClass);
await ctx.openPage('Fees & finance');await new Promise(resolve=>setImmediate(resolve));assert.equal(studentFeeMount.student,true);assert.equal(studentFeeMount.staff,false);
assert.doesNotMatch($("screen").innerHTML,/All invoices and receipts|data-receipts/);
assert.equal((await studentFeeMount.readTotal()).length,1);
await ctx.openPage('Exams');assert.equal(examMount.student,true);assert.equal(examMount.editable,false);
await examMount.read('results',31,0);assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_branch_id:null,p_view:'results',p_limit:31,p_offset:0});
await ctx.openPage('My Class');
assert.equal(ctx.state.screen,'My Class');
assert.equal(classDashboardFixture.assigned.name,'Grade 8 A');
assert.deepEqual(classDashboardFixture.classmates.names,['Classmate fixture']);
assert.deepEqual(classDashboardFixture.details.subjects,[{name:'Mathematics',teacher_names:['Teacher fixture']}]);
assert.equal(classDashboardFixture.details.attendance.unmarked,2);
assert.equal(requests.slice(beforeMyClass).filter(r=>r.path.endsWith('schools_my_timetable')).length,1);
assert.doesNotMatch($('screen').innerHTML,/Student number|Subject timings|enrolStudent|data-student-details/);
assert.equal(requests.slice(beforeMyClass).some(r=>r.path.endsWith('schools_class_timetable_periods')),false);
showRequests();assert.equal($('student-requests-dialog').open,false);
const beforeEnrol=requests.length;await ctx.submitRecord(enrol);
assert.equal(requests.length,beforeEnrol);
ctx.resetSession();role='principal';await signin();await ctx.openPage('Students');
assert.doesNotMatch($('screen').innerHTML,/enrolStudent|data-student-details/);
assert.doesNotMatch($('nav').innerHTML,/Student requests|My profile/);
assert.equal($('my-profile').hidden,false);
await ctx.openPage('My profile');assert.ok(photoMount.current());
await photoMount.call('read');
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_action:'read',p_jpeg_base64:null});
assert.throws(()=>photoMount.call('other'));
await ctx.openPage('Students');assert.equal(photoMount.current(),false);

ctx.state.branch={id:'first',name:'Main branch'};
await ctx.openPage('Admissions');
assert.match($('screen').innerHTML,/Collect private applications/);
assert.ok(admissionsMount.active());
assert.equal(admissionsMount.schoolId,undefined);
assert.equal(admissionsMount.branchId,'first');
assert.equal(admissionsMount.manager,true);
assert.equal(admissionsMount.owner,false);
assert.equal(admissionsMount.requestInvite,null);
await admissionsMount.rpc('schools_admissions_list',{p_school_id:'other-school',p_limit:26,p_branch_id:'first'});
assert.deepEqual(JSON.parse(requests.findLast(r=>r.path.endsWith('schools_admissions_list')).body),{p_school_id:'tenant-a',p_limit:26,p_branch_id:'first'});
await admissionsMount.readClasses('first');
assert.match(requests.findLast(r=>r.path.includes('school_classes')).path,/branch_id=eq.first/);
assert.throws(()=>admissionsMount.readClasses('other'));
ctx.state.branch={id:'different'};
assert.equal(admissionsMount.active(),false);
assert.throws(()=>admissionsMount.rpc('schools_admissions_list',{}));
ctx.state.branch=null;
await ctx.openPage('Overview');
ctx.resetSession();role='teacher';await signin();
const beforeAdmissions=requests.length;
await ctx.openPage('Admissions');
assert.notEqual(ctx.state.screen,'Admissions');
assert.equal(requests.length,beforeAdmissions);

ctx.resetSession();role='owner';memberships=true;isPlatform=false;await signin();
await ctx.openPage('Classes');
classCountMode=true;await ctx.openPage('Classes');
assert.match($('screen').innerHTML,/class-directory-card/);
assert.match($('screen').innerHTML,/125 students/);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{openClass:countedClass},hasAttribute:()=>false}:null}});
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.classDetail,countedClass);
assert.match($('screen').innerHTML,/<strong>125<\/strong><span>Total students<\/span>/);
const classMath='00000000-0000-4000-8000-000000000099',classScience='00000000-0000-4000-8000-000000000098';
assert.match($('screen').innerHTML,/<strong>Mathematics<\/strong><small>Alex Teacher<\/small><small>Rooms: Lab 2, Room 4<\/small>/);
assert.match($('screen').innerHTML,/<strong>Science<\/strong><small>Not assigned<\/small><small>No timetable room yet<\/small>/);
assert.doesNotMatch($('screen').innerHTML,/<dt>Room<\/dt>|B-12/);
assert.ok(requests.some(r=>r.path.endsWith('schools_class_timetable_periods')&&JSON.parse(r.body).p_class_id===countedClass));

assert.match($('screen').innerHTML,/data-class-subject-link="[^"]+" aria-haspopup="dialog"><strong>Mathematics<\/strong><small>Alex Teacher<\/small>/);
assert.match($('screen').innerHTML,/<strong>Science<\/strong><small>Not assigned<\/small>/);
assert.doesNotMatch($('screen').innerHTML,/Teacher links|alex@example\.test/);
assert.match($('screen').innerHTML,/<dialog id="record-links"/);
assert.doesNotMatch($('screen').innerHTML,/<section id="record-links"/);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{classSubjectLink:classScience},hasAttribute:()=>false}:null}});
await new Promise(resolve=>setImmediate(resolve));
assert.equal($('record-links').open,true);
assert.match($('record-links').innerHTML,/Science · Grade 8 A|Assign teacher/);
assert.doesNotMatch($('record-links').innerHTML,/name="subject"[^>]+000000000099/);
const subjectAssign=el();subjectAssign.dataset={form:'teacherSubject'};
subjectAssign.data={target:countedClass,subject:classScience,user:'00000000-0000-4000-8000-000000000002',active:'true'};
await ctx.submitRecord(subjectAssign);
assert.equal(JSON.parse(requests.findLast(r=>r.path.endsWith('schools_set_class_teacher_subject')).body).p_subject_id,classScience);
assert.match($('screen').innerHTML,/<strong>Science<\/strong><small>Alex Teacher<\/small>/);

assert(requests.some(r=>r.path.endsWith('schools_class_roster_counts')&&JSON.parse(r.body).p_class_ids.includes(countedClass)));
$('record-links').close();
assert.equal($('record-links').open,false);
await ctx.recordLinks('teacher',countedClass,classMath);
assert.equal($('record-links').open,true);
assert.match($('record-links').innerHTML,/Alex Teacher/);
assert.match($('record-links').innerHTML,/Unlink teacher/);
assert.doesNotMatch($('record-links').innerHTML,/Existing school account UUID/);
$('record-links').close();
assert.match($('screen').innerHTML,/<dialog id="class-subject-editor"/);
assert.doesNotMatch($('screen').innerHTML,/<section id="class-subject-editor"/);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{classSubjects:countedClass},hasAttribute:()=>false}:null}});
await new Promise(resolve=>setImmediate(resolve));
assert.equal($('class-subject-editor').open,true);
assert.match($('class-subject-editor').innerHTML,/Assign subjects · Grade 8 A/);
$('class-subject-editor').querySelector('[data-close-subject-editor]').events.click();
assert.equal($('class-subject-editor').open,false);
assert.match($('screen').innerHTML,/<dialog id="class-edit"/);
assert.doesNotMatch($('screen').innerHTML,/<section id="class-edit"/);
assert.doesNotMatch($('screen').innerHTML,/id="class-monthly-fee"/,'monthly fee must not render outside the closed Edit class dialog');
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{editClass:countedClass},hasAttribute:()=>false}:null}});
assert.equal($('class-edit').open,true);
assert.match($('class-edit').innerHTML,/Edit class/);
assert.match($('class-edit').innerHTML,/Grade 8 A/);
assert.match($('class-edit').innerHTML,/Save class/);
assert.match($('class-edit').innerHTML,/<\/form><section id="class-monthly-fee"/,'fee form mounts after the class form, never nested inside it');
assert.doesNotMatch($('class-edit').innerHTML,/name="room"|Room number/);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{},hasAttribute:n=>n==='data-close-edit-class'}:null}});
assert.equal($('class-edit').open,false);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{},hasAttribute:n=>n==='data-class-attendance'}:null}});
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Attendance');
assert.equal(attendanceMount.initialClass,countedClass);
assert.match($('screen').innerHTML,/Attendance for the selected class only/);
attendanceMount.onReturnToClass();
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Classes');assert.equal(ctx.state.classDetail,countedClass);
classCountMode=false;await ctx.openPage('Classes');
assert.match($('screen').innerHTML,/Academic year: 2026–27/);
assert.doesNotMatch($('screen').innerHTML,/name="room"/);
assert.doesNotMatch($('screen').innerHTML,/name="year"/);
const classEdit=el();classEdit.dataset={form:'class'};classEdit.data={id:'one',branch:'first',name:'Year 8',room:'B-12',year:'must-not-send'};
await ctx.submitRecord(classEdit);
assert.deepEqual(JSON.parse(requests.findLast(r=>r.path.endsWith('schools_save_class_details')).body),{
  p_school_id:'tenant-a',p_branch_id:'first',p_name:'Year 8',p_class_id:'one'
});
await ctx.openPage('Timetable');
assert.match($('screen').innerHTML,/data-open-schedule-lesson/);
assert.doesNotMatch($('screen').innerHTML,/data-form="lesson"/);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{},hasAttribute:n=>n==='data-open-schedule-lesson'}:null}});
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Timetable');
assert.equal(ctx.state.timetableView,'schedule');
assert.match($('screen').innerHTML,/Choose class and subject first/);
assert.doesNotMatch($('screen').innerHTML,/Inactive Teacher|Teacher account UUID/);
const scheduleLesson=$('screen').querySelector('form[data-form=lesson]');
assert.match($('screen').innerHTML,/<select required name="branch">.*Second branch/);
const scheduleBranch=scheduleLesson.querySelector('[name=branch]');
scheduleBranch.value='second';scheduleBranch.events.change();await new Promise(resolve=>setImmediate(resolve));
assert.match(scheduleLesson.querySelector('[name=class]').innerHTML,/Second branch class/);
assert.doesNotMatch(scheduleLesson.querySelector('[name=class]').innerHTML,/Year 8/);
scheduleLesson.querySelector('[name=class]').value='branch-two-class';scheduleLesson.querySelector('[name=class]').events.change();
await new Promise(resolve=>setImmediate(resolve));
assert.match(scheduleLesson.querySelector('[name=subject]').innerHTML,/Science/);
assert.doesNotMatch(scheduleLesson.querySelector('[name=subject]').innerHTML,/Mathematics/);
assert.match(scheduleLesson.querySelector('[name=room]').innerHTML,/Other Branch Room/);
scheduleBranch.value='first';scheduleBranch.events.change();await new Promise(resolve=>setImmediate(resolve));
scheduleLesson.querySelector('[name=class]').value='one';scheduleLesson.querySelector('[name=class]').events.change();
await new Promise(resolve=>setImmediate(resolve));
scheduleLesson.querySelector('[name=subject]').value='00000000-0000-4000-8000-000000000099';
scheduleLesson.querySelector('[name=subject]').events.change();
await new Promise(resolve=>setImmediate(resolve));
assert.match(scheduleLesson.querySelector('[name=teacher]').innerHTML,/Alex Teacher · alex@example\.test/);
assert.match($('screen').innerHTML,/<select required name="room">/);
assert.match($('screen').innerHTML,/name="duration"/);
assert.doesNotMatch($('screen').innerHTML,/name="end"/);
assert.match(scheduleLesson.querySelector('[name=room]').innerHTML,/B-12/);
assert.doesNotMatch(scheduleLesson.querySelector('[name=room]').innerHTML,/Unavailable Lab|Other Branch Room/);
assert(requests.some(r=>r.path.includes('school_timetable_rooms?')&&r.path.includes('branch_id=eq.first')));
const lesson=el();lesson.dataset={form:'lesson'};
lesson.data={branch:'first',class:'one',subject:'00000000-0000-4000-8000-000000000099',teacher:'00000000-0000-4000-8000-000000000006',room:'b-12',start:'2099-01-02T23:45',duration:'45'};
const priorLessonWrites=requests.filter(x=>x.path==='/rest/v1/school_lessons'&&x.method==='POST').length;
await ctx.submitRecord(lesson);
assert.equal(requests.filter(x=>x.path==='/rest/v1/school_lessons'&&x.method==='POST').length,priorLessonWrites);
lesson.data.teacher='00000000-0000-4000-8000-000000000002';
for(const [room,duration] of [['other-room','45'],['offline','45'],['b-12','0'],['b-12','1.5'],['b-12','721']]){
 lesson.data.room=room;lesson.data.duration=duration;await ctx.submitRecord(lesson);
 assert.equal(requests.filter(x=>x.path==='/rest/v1/school_lessons'&&x.method==='POST').length,priorLessonWrites);
}
lesson.data.room='b-12';lesson.data.duration='45';await ctx.submitRecord(lesson);
assert.equal(JSON.parse(requests.findLast(x=>x.path==='/rest/v1/school_lessons'&&x.method==='POST').body).teacher_user_id,lesson.data.teacher);
const scheduledBody=JSON.parse(requests.findLast(x=>x.path==='/rest/v1/school_lessons'&&x.method==='POST').body);
assert.equal(scheduledBody.room,'b-12');assert.equal(scheduledBody.begins_at,new Date(lesson.data.start).toISOString());
assert.equal(Date.parse(scheduledBody.ends_at)-Date.parse(scheduledBody.begins_at),45*60_000);
document.events.click({target:{closest:selector=>selector==='button'?{dataset:{},hasAttribute:n=>n==='data-open-schedule-lesson'}:null}});
await new Promise(resolve=>setImmediate(resolve));
const coverLesson=$('screen').querySelector('form[data-form=lesson]');
coverLesson.querySelector('[name=branch]').value='first';coverLesson.querySelector('[name=branch]').events.change();await new Promise(resolve=>setImmediate(resolve));
coverLesson.querySelector('[name=class]').value='one';coverLesson.querySelector('[name=class]').events.change();await new Promise(resolve=>setImmediate(resolve));
coverLesson.querySelector('[name=subject]').value=lesson.data.subject;coverLesson.querySelector('[name=subject]').events.change();await new Promise(resolve=>setImmediate(resolve));
coverLesson.querySelector('[data-lesson-other-teacher]').events.click();
assert.match(coverLesson.querySelector('[name=teacher]').innerHTML,/Cover Teacher/);
assert.doesNotMatch(coverLesson.querySelector('[name=teacher]').innerHTML,/Inactive Teacher/);
lesson.data.teacher='00000000-0000-4000-8000-000000000007';await ctx.submitRecord(lesson);
const coverPayload=JSON.parse(requests.findLast(r=>r.path.endsWith('schools_save_period_teacher')).body);
assert.equal(coverPayload.p_teacher,lesson.data.teacher);assert.equal(coverPayload.p_lesson_id,null);assert.equal(coverPayload.p_branch,'first');assert.equal(coverPayload.p_minutes,45);


ctx.resetSession();role='teacher';await signin();const teacherReadStart=requests.length;
await ctx.openPage('Timetable');assert.doesNotMatch($('screen').innerHTML,/Alex Teacher|name="teacher"/);
assert.equal(requests.slice(teacherReadStart).some(x=>x.path.endsWith('schools_timetable_teachers')),false);
assert.match($('screen').innerHTML,/id="timetable-today"/);
assert.equal(todayTimetableMount.viewer,'teacher');
assert.ok(teacherClassTimetableMount.active());
await teacherClassTimetableMount.call(null);
assert.equal(JSON.parse(requests.findLast(r=>r.path.endsWith('schools_teacher_class_timetable')).body).p_class_id,null);
assert.ok(!requests.slice(teacherReadStart).some(r=>r.path.endsWith('schools_timetable_active_view')));
await assert.rejects(async()=>teacherClassTimetableMount.call('not-a-class'));
assert.equal((await todayTimetableMount.call()).rolling_active,true);
teacherClassMode=true;
await ctx.openPage('Classes');
assert.match($('screen').innerHTML,/Only classes linked to your account are shown/);
assert.match($('screen').innerHTML,/Linked Grade 8A/);
assert.doesNotMatch($('screen').innerHTML,/data-class-add/);
await ctx.openPage('Classes','',null,countedClass);
assert.match($('screen').innerHTML,/My subjects[^]*?<li><strong>Mathematics<\/strong><small>Rooms: Lab 2, Room 4<\/small><\/li>[^]*?Other subjects[^]*?<li><strong>Science<\/strong><small>No timetable room yet<\/small><\/li>/);
assert.doesNotMatch($('screen').innerHTML,/data-class-subject-link=/);

await ctx.openPage('Classes','',null,'00000000-0000-4000-8000-000000000777');
await new Promise(resolve=>setImmediate(resolve));
assert.match($('screen').innerHTML,/That class is not linked to your account/);
assert.equal(ctx.state.classDetail,null);
teacherClassAssigned=false;
await ctx.openPage('Classes');
assert.match($('screen').innerHTML,/No classes are linked to your account yet/);
teacherClassMode=false;
await ctx.openPage('Students');
assert.match($('screen').innerHTML,/Linked pupil/);
assert.match($('screen').innerHTML,/Linked Grade 8A/);
assert.ok(requests.some(r=>r.path.endsWith('schools_teacher_student_directory')&&JSON.parse(r.body).p_limit===51));
await ctx.openPage('Overview');
assert.ok(teacherOverviewMount.current());
assert.ok(teacherOverviewMount.panels.includes('students'));
assert.doesNotMatch($('nav').innerHTML,/My profile/);
assert.equal($('my-profile').hidden,false);
await $('my-profile').events.click();assert.equal(teacherProfileMount.schoolId,'tenant-a');
assert.equal(teacherProfileMount.current(),true);
assert.match($('screen').innerHTML,/Manage your personal teacher profile/);
const profileToken=teacherProfileMount.getToken;
assert.match($('nav').innerHTML,/My performance/);
await ctx.openPage('My performance');assert.equal(teacherPerformanceMount.current(),true);
await assert.rejects(async()=>teacherPerformanceMount.call('schools_school_feedback_summary'));
assert.equal(teacherProfileMount.current(),false);

await ctx.openPage('Overview');
assert.equal(teacherProfileMount.current(),false);
await assert.rejects(async()=>profileToken());

teacherPanelOverride=['classes'];
ctx.resetSession();role='teacher';await signin();
assert.doesNotMatch($('nav').innerHTML,/data-target="Students"|data-target="Attendance"/);
const deniedStudentRoute=requests.length;await ctx.openPage('Students');
assert.equal(ctx.state.screen,'Overview');
assert.equal(requests.length,deniedStudentRoute);
teacherPanelOverride=null;

ctx.resetSession();role='owner';await signin();await ctx.openPage('Admissions');
const enrolledTarget='00000000-0000-4000-8000-000000000004';
assert.ok(admissionsMount.active());
admissionsMount.openStudent(enrolledTarget,'ST-0004');
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Students');
assert.match($('screen').innerHTML,/ST-0004/);
assert.match(requests.findLast(r=>r.path.includes('/school_students')).path,/id=eq\.00000000-0000-4000-8000-000000000004/);
assert.equal(admissionsMount.active(),false);

ctx.resetSession();isPlatform=false;role='owner';gateState='active';useMfa=false;memberships=true;expire=false;await signin();
await ctx.openPage('Overview');
assert.match($('screen').innerHTML,/All branches/);
assert.match($('screen').innerHTML,/Bhimber/);
assert.match($('screen').innerHTML,/Weekly attendance/);
assert.match($('screen').innerHTML,/&lt;Synthetic pupil&gt;/);
assert.doesNotMatch($('screen').innerHTML,/<Synthetic pupil>|class="tile"/);
assert.equal(JSON.parse(requests.findLast(r=>r.path.endsWith('schools_admin_overview')).body).p_branch_id,null);
deferredOverview={};const staleOverview=ctx.openPage('Overview');
await new Promise(resolve=>setImmediate(resolve));
assert.equal(typeof deferredOverview.resume,'function');
ctx.state.branch={schoolId:'tenant-a',id:'first',name:'Barnala'};
await ctx.openPage('Overview');
assert.match($('screen').innerHTML,/Barnala &amp; Co\./);
assert.doesNotMatch($('screen').innerHTML,/Bhimber|Branch comparison|All branches/);
assert.equal(JSON.parse(requests.findLast(r=>r.path.endsWith('schools_admin_overview')).body).p_branch_id,'first');
deferredOverview.resume();await staleOverview;deferredOverview=null;
assert.doesNotMatch($('screen').innerHTML,/Bhimber/);
ctx.resetSession();role='student';await signin();await ctx.openPage('Timetable');
assert.match($('screen').innerHTML,/id="timetable-today"/);
assert.match($('screen').innerHTML,/Current class/);
assert.equal(todayTimetableMount.viewer,'student');
assert.equal((await todayTimetableMount.call()).rolling_active,true);
ctx.resetSession();role='student';const studentView=requests.length;await signin();await ctx.openPage('Overview');
assert(!requests.slice(studentView).some(r=>r.path.endsWith('schools_admin_overview')));
assert.ok(studentOverviewMount.current());
await Promise.all([studentOverviewMount.loadToday(),studentOverviewMount.loadLearning(),studentOverviewMount.loadExams(),studentOverviewMount.loadResults(),studentOverviewMount.loadAttendance(),studentOverviewMount.loadEvents()]);
const ownOverviewRequests=requests.slice(studentView);
const overviewEvents=ownOverviewRequests.find(r=>r.path.includes('school_calendar_events?'));
const eventParams=new URLSearchParams(overviewEvents.path.split('?')[1]);
assert.equal(eventParams.get('school_id'),'eq.tenant-a');assert.equal(eventParams.get('published'),'eq.true');
assert.match(eventParams.get('starts_at'),/^gte\./);assert.equal(eventParams.get('limit'),'4');

const examOverview=ownOverviewRequests.find(r=>r.path.endsWith('schools_exam_feed'));
assert.equal(JSON.parse(examOverview.body).p_view,'upcoming');
assert.equal(JSON.parse(examOverview.body).p_branch_id,null);
assert.ok(ownOverviewRequests.some(r=>r.path.includes('school_assignments?')&&r.path.includes('published=eq.true')&&r.path.includes('class_id=eq.'+learningClass)));
assert.ok(ownOverviewRequests.some(r=>r.path.endsWith('schools_assessment_performance')&&JSON.parse(r.body).p_student_id===null));
assert.ok(ownOverviewRequests.some(r=>r.path.endsWith('schools_my_attendance_summary')&&JSON.parse(r.body).p_period==='month'));
await ctx.openPage('My performance');await assert.rejects(async()=>studentOverviewMount.loadLearning());

console.log('Admin overview fixtures: all branches, scoped branch, slow response and student guard passed.');

ctx.resetSession();role='owner';gateState='active';expire=false;
sessionRotationFixture={access_token:fixtureJwt('aal2',0),refresh_token:'fixture-original',expires_in:3600};
await signin();
const provider=ctx.sessionTokenProvider(),session=ctx.sessionOf();session.expiresAt=Date.now()-100;
rotationMode='offline';
await assert.rejects(()=>ctx.refreshWorkspaceSession(),/offline/);
assert.equal(ctx.state.token,sessionRotationFixture.access_token);
rotationMode='success';
const beforeRotation=refreshCalls;
const [fresh1,fresh2]=await Promise.all([provider(),provider()]);
assert.equal(refreshCalls,beforeRotation+1);
assert.equal(fresh1,fresh2);assert.notEqual(fresh1,sessionRotationFixture.access_token);assert.equal(ctx.state.token,fresh1);
assert.ok(ctx.sessionOf().lastOnline>Date.now()-1000);
rotationMode='held';ctx.sessionOf().expiresAt=Date.now()-100;
const pending=provider();await new Promise(resolve=>setImmediate(resolve));
ctx.resetSession('Signed out');completeRotation();
await assert.rejects(()=>pending);assert.equal(ctx.state.token,'');assert.equal(ctx.sessionOf(),null);
await assert.rejects(()=>provider());
rotationMode='success';await signin();ctx.sessionOf().lastOnline-=24*3600000;
await assert.rejects(()=>ctx.refreshWorkspaceSession());assert.equal(ctx.state.token,'');
console.log('Workspace rotation: shared refresh, offline retry, same-session token provider, sign-out race and 24-hour cutoff passed.');

ctx.resetSession();role='student';rememberFamily=true;rotationMode='success';await signin();
assert.ok(familyRecord&&ctx.sessionOf().family);
ctx.sessionOf().lastOnline=Date.now()-72*3600000;
ctx.sessionOf().expiresAt=Date.now()-100;
await ctx.refreshWorkspaceSession();
assert.ok(ctx.state.token&&familyRecord);
const remembered={...familyRecord};
ctx.resetSession('',false);
await ctx.restoreSessionFixture(remembered);
assert.ok(ctx.state.token&&ctx.sessionOf().family&&ctx.state.members.every(m=>m.role==='student'));
const oldFamilyRestore={...familyRecord};
ctx.resetSession('',false);role='owner';rememberFamily=false;
await ctx.restoreSessionFixture(oldFamilyRestore);
assert.equal(ctx.state.token,'');
assert.equal(familyRecord,null);
rememberFamily=true;await signin();
assert.ok(ctx.state.token);assert.equal(familyRecord,null);assert.equal(ctx.sessionOf().family,false);
console.log('Remember family: student rotation past 24h, restore, elevation denial, and owner tab-only verified.');

await ctx.openPage('Create Paper');
assert.ok(paperMount?.active());
assert.equal(paperMount.schoolName,'Authorised school');
assert.equal(paperMount.subjects[0].name,'Mathematics');
await paperMount.list();
assert.deepEqual(JSON.parse(requests.findLast(r=>r.path.endsWith('schools_paper_drafts')).body),{p_school_id:'tenant-a',p_action:'list'});
const ownPaper=paperMount;
ctx.resetSession();role='teacher';await signin();
const beforePaper=requests.length;await ctx.openPage('Create Paper');
assert.equal(ownPaper.active(),false);await assert.rejects(async()=>ownPaper.list());
assert.ok(!requests.slice(beforePaper).some(r=>/schools_paper_(drafts|letterhead)$/.test(r.path)));
console.log('Create Paper owner routing, school scope, and stale callback denial passed.');

ctx.resetSession();role='owner';await signin();
assert.match($('nav').innerHTML,/Public Website Settings/);
await ctx.openPage('Public Website Settings');
assert.equal(publicSiteSettingsMount.current(),true);
await publicSiteSettingsMount.call({p_action:'read',p_school_id:'tenant-b'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_action:'read',p_school_id:'tenant-a'});
await ctx.openPage('Website Stats');assert.equal(statsMount.current(),true);
await statsMount.read();assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_days:30});
await ctx.openPage('Overview');assert.equal(publicSiteSettingsMount.current(),false);assert.equal(statsMount.current(),false);
assert.throws(()=>publicSiteSettingsMount.call({p_action:'read'}));
ctx.resetSession();role='administrator';await signin();
assert.doesNotMatch($('nav').innerHTML,/Public Website Settings|Website Stats/);
console.log('Public website management guarded by owner, active view and pinned school.');

// Session restore preserves only allowed navigation on the same tab/account.
ctx.resetSession(); role='owner'; await signin();
const store = new Map();
window.sessionStorage={getItem:k=>store.get(k)??null,setItem:(k,v)=>store.set(k,String(v)),removeItem:k=>store.delete(k)};
ctx.state.branch={schoolId:'tenant-a',id:'00000000-0000-4000-8000-000000009991',name:'Fixture resume branch'};
await ctx.openPage('Website Stats');
const resumeRaw=store.get('schools:tab-panel:v1');
assert.equal(JSON.parse(resumeRaw).panel,'Website Stats');
ctx.resetSession();assert.equal(store.size,0);
const liveToken='aal1';
store.set('schools:tab-panel:v1',resumeRaw);
await ctx.restoreSessionFixture({access_token:liveToken,expiresAt:Date.now()+3600000,lastOnline:Date.now()});
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Website Stats');
assert.equal(ctx.state.branch?.name,'Fixture resume branch');
ctx.resetSession(); role='administrator';
store.set('schools:tab-panel:v1',resumeRaw);
await ctx.restoreSessionFixture({access_token:liveToken,expiresAt:Date.now()+3600000,lastOnline:Date.now()});
await new Promise(resolve=>setImmediate(resolve));
assert.equal(ctx.state.screen,'Overview');
console.log('Refresh restores current permitted panel; changed role cannot reopen it.');

ctx.resetSession();role='teacher';teacherActionFixture=['create_paper','student_leave_decide'];await signin();
assert.match($('nav').innerHTML,/Create Paper/);assert.match($('nav').innerHTML,/data-target="Leave"/);
const actionStart=requests.length;await ctx.openPage('Create Paper');
assert.equal(paperMount.teacherRestricted,true);assert.equal(paperMount.saveLetterhead,null);
assert.deepEqual(paperMount.classNames,['Fixture link']);
assert.ok(requests.slice(actionStart).some(r=>r.path.endsWith('/schools_teacher_paper_context')));
assert.ok(!requests.slice(actionStart).some(r=>r.path.includes('school_settings?')||r.path.endsWith('/schools_paper_letterhead')));
ctx.resetSession();teacherActionFixture=[];await signin();
assert.doesNotMatch($('nav').innerHTML,/Create Paper|data-target="Leave"/);
assert.equal(paperMount.active(),false);
console.log('Teacher capabilities use scoped context, no school settings, and fail closed without a grant.');
ctx.resetSession();role='parent';await signin();
const guardianStart=requests.length;
await ctx.openPage('Classes');assert.equal(guardianClassesMount.current(),true);
await guardianClassesMount.read();
assert.ok(requests.slice(guardianStart).some(r=>r.path.endsWith('/schools_guardian_classes')));
assert.ok(!requests.slice(guardianStart).some(r=>/school_classes\?|school_students\?/.test(r.path)));
await ctx.openPage('Attendance');assert.equal(guardianClassesMount.current(),false);
assert.equal(guardianAttendanceMount.current(),true);
await guardianAttendanceMount.call('schools_guardian_attendance_children',{p_school_id:'tenant-b'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a'});
assert.throws(()=>guardianAttendanceMount.call('schools_my_attendance_day',{}));
console.log('Guardian classes and attendance bypass staff directories and force the selected school.');
await ctx.openPage('Timetable');assert.equal(parentTimetableMount.current(),true);assert.equal(parentTimetableMount.freshnessScope.schoolId,'tenant-a');
await parentTimetableMount.call('schools_guardian_timetable_day',{p_school_id:'tenant-b',p_student_id:'00000000-0000-4000-8000-000000000001'});
assert.equal(JSON.parse(requests.at(-1).body).p_school_id,'tenant-a');
assert.throws(()=>parentTimetableMount.call('schools_timetable_active_view'));
await ctx.openPage('Overview');assert.equal(parentTimetableMount.current(),false);
parentOverviewMount.go('Fees & finance');
await new Promise(resolve=>setImmediate(resolve));assert.equal(ctx.state.screen,'Fees & finance');

ctx.resetSession();role='parent';await signin();
assert.match($('nav').innerHTML,/data-target="Leave"/);
await ctx.openPage('Leave');assert.equal(parentLeaveMount.current(),true);
const fixtureChild='00000000-0000-4000-8000-000000000001';
await parentLeaveMount.call('schools_guardian_leave_workspace',{p_school_id:'tenant-b',p_student_id:fixtureChild});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_student_id:fixtureChild});
assert.throws(()=>parentLeaveMount.call('schools_review_student_leave',{p_student_id:fixtureChild}));
await parentLeaveMount.call('schools_request_guardian_leave_batch',{p_student_ids:[fixtureChild],p_school_id:'tenant-b',p_day:'2026-12-19'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_student_ids:[fixtureChild],p_school_id:'tenant-a',p_day:'2026-12-19'});
await ctx.openPage('Attendance');assert.equal(parentLeaveMount.current(),false);
assert.throws(()=>parentLeaveMount.call('schools_request_guardian_leave_range',{p_student_id:fixtureChild}));
console.log('Parent leave navigation uses only scoped child reads and requests; staff approval is not callable.');

ctx.resetSession();role='owner';await signin();await ctx.openPage('Employee Attendance');
assert.equal(employeeAttendanceMount.current(),true);
assert.equal(employeeAttendanceMount.deductions.canManage(),true);
await employeeAttendanceMount.deductions.call('list',{p_school_id:'tenant-b',work_date:'2026-12-19'});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_action:'list',p_input:{work_date:'2026-12-19'}});
assert.throws(()=>employeeAttendanceMount.deductions.call('credit',{}));
const oldOwnerAttendance=employeeAttendanceMount;
ctx.resetSession();role='hr_manager';await signin();await ctx.openPage('Employee Attendance');
assert.equal(employeeAttendanceMount.canWrite(),true);assert.equal(employeeAttendanceMount.deductions,null);
assert.throws(()=>oldOwnerAttendance.deductions.call('save_present',{}));
console.log('Employee Attendance preserves HR status-only access and financial adjustment is pinned to Owner/Admin and school.');

ctx.resetSession();role='teacher';await signin();await ctx.openPage('Overview');
assert.equal(teacherAppointmentsMount.current(),true);assert.equal(teacherAppointmentsMount.freshnessScope.schoolId,'tenant-a');
assert.doesNotMatch($('nav').innerHTML,/data-target="My Appointments"/);
await teacherAppointmentsMount.call('past',25);
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_view:'past',p_offset:25});
assert.throws(()=>teacherAppointmentsMount.call('staff',0));
await ctx.openPage('Calendar');assert.equal(teacherAppointmentsMount.current(),false);
console.log('Teacher appointments appear in Overview only, and use a school-pinned read-only route.');

ctx.resetSession();role='owner';await signin();
await new Promise(resolve=>setImmediate(resolve));
const liveScope=liveNavOptions.getScope();
assert.equal(liveScope.schoolId,'tenant-a');
await liveNavOptions.read({scope:liveScope});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_branch_id:null});
ctx.resetSession();assert.equal(liveNavOptions.getScope(),null);
await assert.rejects(liveNavOptions.read({scope:liveScope}));
console.log('Live navigation counts refresh through one bound school/session and cannot refresh after sign-out.');

ctx.resetSession();role='parent';await signin();assert.match($('nav').innerHTML,/data-target="Security"/);
await ctx.openPage('Security');assert.equal(schoolSecurityMount.current(),true);
assert.equal(typeof schoolSecurityMount.signOut,'function');assert.equal(schoolSecurityMount.changePassword,undefined);
await schoolSecurityMount.loadSessions();assert.deepEqual(JSON.parse(requests.at(-1).body),{});
assert.ok(requests.at(-1).path.endsWith('/schools_my_signin_sessions'));
await ctx.openPage('Attendance');assert.equal(schoolSecurityMount.current(),false);assert.throws(()=>schoolSecurityMount.loadSessions());
console.log('Own-account Security can open for family accounts and expires when leaving the panel.');


ctx.resetSession();role='parent';await signin();await ctx.openPage('Exams');assert.equal(guardianExamsMount.current(),true);
assert.equal(typeof guardianExamsMount.listChildren,'function');
const examsChild='00000000-0000-4000-8000-000000000001',feeDoc='00000000-0000-4000-8000-000000000002';
await guardianExamsMount.read(examsChild,'results',12,0);
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_student_id:examsChild,p_view:'results',p_limit:12,p_offset:0});
assert.throws(()=>guardianExamsMount.read(examsChild,'publish',12,0));
await ctx.openPage('Fees & finance');assert.equal(guardianExamsMount.current(),false);assert.equal(parentFeesMount.active(),true);
await parentFeesMount.readDocument(examsChild,feeDoc);
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_student_id:examsChild,p_invoice_id:feeDoc});
await ctx.openPage('Overview');assert.throws(()=>parentFeesMount.readDocument(examsChild,feeDoc));
console.log('Parent Exams and fee documents use narrow read-only school-pinned routes.');

ctx.resetSession();role='parent';await signin();await ctx.openPage('Child Performance');assert.equal(guardianPerformanceMount.current(),true);
await guardianPerformanceMount.call('schools_guardian_assessment_performance',{p_school_id:'tenant-b',p_student_id:examsChild});
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_student_id:examsChild});
assert.throws(()=>guardianPerformanceMount.call('schools_assessment_performance',{}));
await ctx.openPage('Overview');assert.equal(guardianPerformanceMount.current(),false);
console.log('Child Performance uses only the linked-child backend, and routes deactivate on navigation.');
assert.match($('nav').innerHTML,/data-target="Action inbox"/);
await ctx.openPage('Action inbox');assert.equal(parentActionInboxMount.current(),true);
await parentActionInboxMount.loadChildren();
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a'});
assert.throws(()=>parentActionInboxMount.loadFees('unvalidated-child'));
await parentActionInboxMount.loadFees(examsChild);
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:'tenant-a',p_student_id:examsChild,p_offset:0});
const inboxTime=Date.parse('2099-01-01T12:30:00Z');
await parentActionInboxMount.loadMeetings(inboxTime);
const inboxQuery=new URL(requests.at(-1).path,origin).searchParams;
assert.equal(inboxQuery.get('school_id'),'eq.tenant-a');
assert.equal(inboxQuery.get('guardian_user_id'),'eq.account');
assert.equal(inboxQuery.get('status'),'eq.confirmed');
assert.equal(inboxQuery.get('starts_at'),'gt.2099-01-01T12:30:00.000Z');
parentActionInboxMount.go('Students');assert.equal(ctx.state.screen,'Action inbox');
parentActionInboxMount.go('Family services');assert.equal(ctx.state.screen,'Family services');
assert.equal(parentActionInboxMount.current(),false);assert.throws(()=>parentActionInboxMount.loadChildren());
await new Promise(resolve=>setImmediate(resolve));
ctx.resetSession();role='owner';await signin();
assert.doesNotMatch($('nav').innerHTML,/data-target="Action inbox"/);
const tamperedInboxRequestStart=requests.length;
const priorPanel=ctx.state.screen;
await ctx.openPage('Action inbox');
assert.equal(ctx.state.screen,priorPanel);assert.equal(requests.length,tamperedInboxRequestStart);
console.log('Parent Action inbox uses role-scoped routes and expires on navigation.');

ctx.resetSession();role='parent';await signin();
assert.doesNotMatch($('nav').innerHTML,/data-target="Student follow-ups"/);
await ctx.openPage('Student follow-ups');assert.equal(ctx.state.screen,'Overview');
ctx.resetSession();role='teacher';teacherPanelOverride=['attendance'];await signin();
assert.match($('nav').innerHTML,/data-target="Student follow-ups"/);
ctx.state.branch={id:selectorA.id,name:'Synthetic branch'};
await ctx.openPage('Student follow-ups');await studentFollowupsMount.listClasses();
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_branch_id:selectorA.id,p_school_id:'tenant-a'});
await studentFollowupsMount.load(countedClass,30);
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_class_id:countedClass,p_branch_id:selectorA.id,p_offset:30,p_school_id:'tenant-a'});
ctx.state.branch=null;assert.throws(()=>studentFollowupsMount.assign(countedClass,examsChild,selectorB.id));
ctx.resetSession();teacherPanelOverride=['learning'];await signin();
assert.doesNotMatch($('nav').innerHTML,/data-target="Student follow-ups"/);
teacherPanelOverride=null;
console.log('Student follow-ups route follows teacher Attendance access and rejects stale branch actions.');

assert.doesNotMatch($('nav').innerHTML,/data-target="Grade trend review"/);
ctx.resetSession();role='teacher';teacherPanelOverride=['exams'];await signin();
assert.doesNotMatch($('nav').innerHTML,/data-target="Grade trend review"/);
ctx.resetSession();role='teacher';teacherPanelOverride=['exams','attendance'];await signin();
assert.match($('nav').innerHTML,/data-target="Grade trend review"/);
ctx.state.branch={id:selectorA.id,name:'Synthetic branch'};
await ctx.openPage('Grade trend review');
await gradeTrendMount.workspace(countedClass,learningSubject);
assert.deepEqual(JSON.parse(requests.at(-1).body),{p_class_id:countedClass,p_subject_id:learningSubject,p_branch_id:selectorA.id,p_school_id:'tenant-a'});
ctx.state.branch=null;
assert.throws(()=>gradeTrendMount.preview(examsChild,0));
teacherPanelOverride=null;
console.log('Grade trend review requires teacher Exams plus Attendance and rejects stale branch actions.');


ctx.resetSession();role='owner';await signin();assert.doesNotMatch($('nav').innerHTML,/data-target="School controls"/);
const staffView=ctx.state.screen;await ctx.openPage('School controls');assert.equal(ctx.state.screen,staffView);
console.log('School controls are not available in a normal School Owner account.');
ctx.state.platform=true;ctx.state.school={id:'_platform'};
const selectedPlatformSchool='00000000-0000-4000-8000-000000000221';
ctx.state.platformScope={id:selectedPlatformSchool,name:'Selected fixture school'};
await ctx.openPage('School controls');assert.equal(platformSchoolControlsMount.active(),true);
await platformSchoolControlsMount.read();assert.deepEqual(JSON.parse(requests.at(-1).body),{p_school_id:selectedPlatformSchool});
platformSchoolControlsMount.go('Staff access');assert.equal(ctx.state.screen,'School controls');
ctx.state.platformScope={id:'00000000-0000-4000-8000-000000000222',name:'Other fixture school'};
assert.equal(platformSchoolControlsMount.active(),false);assert.throws(()=>platformSchoolControlsMount.read());
console.log('Platform school control is selected-school pinned and never routes into individual staff records.');
ctx.resetSession();role='owner';await signin();await ctx.openPage('Admissions');
const schoolNav=$('nav').innerHTML;
assert.match(schoolNav,/<details[^>]+data-school-nav-group="Applications" open/);
assert.match(schoolNav,/<summary>Applications/);
assert.match(schoolNav,/<details[^>]+data-school-nav-group="Finance"/);
assert.equal((schoolNav.match(/data-target="Admissions"/g)??[]).length,1);
assert.ok(schoolNav.indexOf('data-target="Overview"')<schoolNav.indexOf('data-school-nav-group="Applications"'));
ctx.resetSession();role='parent';await signin();assert.doesNotMatch($('nav').innerHTML,/data-school-nav-group="Applications"|data-target="Recruitment"/);
console.log('Grouped sidebar keeps current permitted panels and collapses unavailable role groups.');
