import assert from "node:assert/strict";
import test from "node:test";
import {teacherAttendanceRows,teacherFeedbackRows} from "../school-teacher-performance.mjs";
test("attendance uses only recorded present and absent days, excluding leave and empty months",()=>{
 const rows=teacherAttendanceRows([{month:"2026-12-01",present:2,absent:1,paid_leave:1,unpaid_leave:2,holiday:8},{month:"2026-11-01",present:0,absent:0,paid_leave:0,unpaid_leave:0,holiday:0}]);
 assert.equal(rows[0].rate,67);
 assert.equal(rows[1].rate,null);
});
test("feedback preserves both ratings, ignoring malformed entries",()=>{
 const rows=teacherFeedbackRows([{month:"2026-11-01",teacher_satisfaction:4.2,teacher_clarity:3.1},{month:"bad",teacher_satisfaction:5,teacher_clarity:5},{month:"2026-10-01",teacher_satisfaction:0,teacher_clarity:5}]);
 assert.deepEqual(rows,[{month:"2026-11-01",satisfaction:4.2,clarity:3.1}]);
});
