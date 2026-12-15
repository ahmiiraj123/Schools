create schema storage;
grant usage on schema storage to anon,authenticated;
create table storage.objects(bucket_id text not null,name text not null);
alter table storage.objects enable row level security;
grant select,insert,update,delete on storage.objects to anon,authenticated;
create policy intentionally_overbroad_stub on storage.objects for all to authenticated using(true) with check(true);
