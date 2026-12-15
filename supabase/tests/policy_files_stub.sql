create role service_role nologin bypassrls;
create table storage.buckets(id text primary key, public boolean, file_size_limit bigint, allowed_mime_types text[]);
alter table storage.objects add column metadata jsonb;
