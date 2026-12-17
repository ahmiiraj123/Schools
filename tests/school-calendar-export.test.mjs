import test from "node:test";
import assert from "node:assert/strict";
import {calendarEventFile} from "../school-calendar-export.mjs";

const schoolId="11111111-1111-1111-1111-111111111111";
const event={id:"first",title:"Parents evening",published:true,starts_at:"2026-12-18T10:00:00+05:00",ends_at:"2026-12-18T11:00:00+05:00"};
test("exports one event with absolute dates and a 30 minute reminder",()=>{
 const contents=calendarEventFile(event,schoolId,new Date("2026-12-17T10:00:00Z"));
 assert.match(contents,/^BEGIN:VCALENDAR\r\n/);
 assert.match(contents,/DTSTAMP:20261217T100000Z\r\nDTSTART:20261218T050000Z\r\nDTEND:20261218T060000Z\r\n/);
 assert.match(contents,/TRIGGER:-PT30M\r\nACTION:DISPLAY\r\n/);
 assert.match(contents.replaceAll("\r\n ",""),/^UID:first\.11111111-1111-1111-1111-111111111111@schools-workspace-live.pages\.dev\r$/m);
 assert.match(contents,/END:VCALENDAR\r\n$/);
});
test("escapes text, blocks injected properties, and folds UTF-8 safely",()=>{
 const title="اساتذہ،\\;\nATTENDEE:other@example.test,"+"🎓".repeat(40);
 const contents=calendarEventFile({...event,title},schoolId);
 assert.doesNotMatch(contents,/^ATTENDEE:/m);
 assert.ok(contents.replaceAll("\r\n ","").includes("SUMMARY:اساتذہ،\\\\\\;\\nATTENDEE:other@example.test\\,"+"🎓".repeat(40)));
 for(const line of contents.split("\r\n"))assert.ok(Buffer.byteLength(line)<=75);
});
test("never exports a draft, invalid time, reversed event, or invalid ID",()=>{
 for(const change of [{published:false},{starts_at:null},{ends_at:event.starts_at},{id:"bad\nproperty"}])
  assert.throws(()=>calendarEventFile({...event,...change},schoolId));
});
