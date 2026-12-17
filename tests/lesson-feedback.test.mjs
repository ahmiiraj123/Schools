import {strict as a} from 'node:assert';
import {payload,resultRows} from '../school-lesson-feedback.mjs';
a.deepEqual(payload('lesson',['1','5','3','2']),{p_lesson_id:'lesson',p_teacher_satisfaction:1,p_teacher_clarity:5,p_school_environment:3,p_school_resources:2});
a.equal(payload('lesson',['1','','3','2']),null);
a.equal(payload('lesson',['1','7','3','2']),null);
a.deepEqual(resultRows([{month:'2025-03-01',school_environment:4.1,school_resources:2.5,student_id:'private'},{month:'2025-02-01',school_environment:null,school_resources:0}]),[{month:'2025-03-01',scores:[4.1,2.5]}]);
