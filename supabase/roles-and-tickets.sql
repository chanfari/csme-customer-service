-- Run once in Supabase Dashboard: SQL Editor.
-- Keeps all service data protected while allowing public ticket submission.

alter table public.workspace_members
add column if not exists role text;

alter table public.workspace_members
drop constraint if exists workspace_members_role_check;

update public.workspace_members wm
set role=case
  when w.owner_id=wm.user_id then 'owner'
  when lower(coalesce(wm.role,'')) in ('admin','staff','customer')
    then lower(wm.role)
  when lower(coalesce(wm.role,''))='user' then 'customer'
  when lower(coalesce(wm.role,'')) in ('supervisor','agent','moderator','member','employee')
    then 'staff'
  else wm.role
end
from public.workspaces w
where wm.workspace_id=w.id;

update public.workspace_members
set role='staff'
where role is null
   or role not in ('owner','admin','staff','customer');

alter table public.workspace_members
alter column role set default 'staff';

alter table public.workspace_members
add constraint workspace_members_role_check
check (role in ('owner','admin','staff','customer'));

create or replace function public.workspace_role(p_workspace_id uuid)
returns text
language sql
stable
security definer
set search_path=public
as $$
  select
    case
      when w.owner_id=auth.uid() then 'owner'
      else wm.role
    end
  from public.workspaces w
  left join public.workspace_members wm
    on wm.workspace_id=w.id
   and wm.user_id=auth.uid()
  where w.id=p_workspace_id
  limit 1;
$$;

revoke all on function public.workspace_role(uuid) from public, anon;
grant execute on function public.workspace_role(uuid) to authenticated;

create table if not exists public.workspace_access_requests (
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  email text,
  phone text,
  status text not null default 'pending'
    check (status in ('pending','approved','rejected')),
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id),
  primary key (workspace_id,user_id)
);

create table if not exists public.ai_usage_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists ai_usage_events_user_created_idx
on public.ai_usage_events(user_id,created_at desc);
alter table public.ai_usage_events enable row level security;
grant select,insert on public.ai_usage_events to service_role;
grant usage,select on sequence public.ai_usage_events_id_seq to service_role;

create or replace function public.consume_ai_suggestion_quota(p_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path=public
as $$
declare
  v_usage_count integer;
begin
  perform pg_advisory_xact_lock(61001,hashtext(p_user_id::text));

  select count(*) into v_usage_count
  from public.ai_usage_events
  where user_id=p_user_id
    and created_at>=now()-interval '1 hour';

  if v_usage_count>=20 then
    return false;
  end if;

  insert into public.ai_usage_events(user_id) values(p_user_id);
  return true;
end;
$$;

revoke all on function public.consume_ai_suggestion_quota(uuid) from public,anon,authenticated;
grant execute on function public.consume_ai_suggestion_quota(uuid) to service_role;

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.workspaces to authenticated;
grant select, insert, update, delete on public.workspace_members to authenticated;
grant select, insert, update, delete on public.apps to authenticated;
grant select, insert, update, delete on public.tickets to authenticated;
grant select on public.workspace_access_requests to authenticated;
grant usage, select on all sequences in schema public to authenticated;

alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;
alter table public.apps enable row level security;
alter table public.tickets enable row level security;
alter table public.workspace_access_requests enable row level security;

drop policy if exists "owners and members can read workspaces" on public.workspaces;
create policy "owners and members can read workspaces"
on public.workspaces for select to authenticated
using (owner_id=auth.uid() or public.workspace_role(id) is not null);

drop policy if exists "owners can update workspaces" on public.workspaces;
create policy "owners can update workspaces"
on public.workspaces for update to authenticated
using (owner_id=auth.uid())
with check (owner_id=auth.uid());

drop policy if exists "users can create workspaces" on public.workspaces;
create policy "users can create workspaces"
on public.workspaces for insert to authenticated
with check (owner_id=auth.uid());

drop policy if exists "members can read membership" on public.workspace_members;
create policy "members can read membership"
on public.workspace_members for select to authenticated
using (
  user_id=auth.uid()
  or public.workspace_role(workspace_id) in ('owner','admin')
);

drop policy if exists "owners and admins can manage membership" on public.workspace_members;
drop policy if exists "owners can manage all membership" on public.workspace_members;
drop policy if exists "admins can manage staff and customers" on public.workspace_members;

create policy "owners can manage all membership"
on public.workspace_members for all to authenticated
using (public.workspace_role(workspace_id)='owner')
with check (public.workspace_role(workspace_id)='owner');

create policy "admins can manage staff and customers"
on public.workspace_members for all to authenticated
using (
  public.workspace_role(workspace_id)='admin'
  and role in ('staff','customer')
)
with check (
  public.workspace_role(workspace_id)='admin'
  and role in ('staff','customer')
);

drop policy if exists "users and workspace managers can read access requests"
on public.workspace_access_requests;
create policy "users and workspace managers can read access requests"
on public.workspace_access_requests for select to authenticated
using (
  user_id=auth.uid()
  or public.workspace_role(workspace_id)='owner'
);

create or replace function public.request_workspace_access()
returns text
language plpgsql
security definer
set search_path=public
as $$
declare
  v_user_id uuid:=auth.uid();
  v_workspace_id uuid;
  v_status text;
  v_email text;
  v_phone text;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select id into v_workspace_id
  from public.workspaces
  where name='Sofiane - Customer Service Middle East'
  order by created_at
  limit 1;

  if v_workspace_id is null then
    return 'not_configured';
  end if;

  if public.workspace_role(v_workspace_id) is not null then
    return 'approved';
  end if;

  select email,phone into v_email,v_phone
  from auth.users where id=v_user_id;

  insert into public.workspace_access_requests(
    workspace_id,user_id,email,phone,status,requested_at,reviewed_at,reviewed_by
  ) values (
    v_workspace_id,v_user_id,v_email,v_phone,'pending',now(),null,null
  )
  on conflict (workspace_id,user_id) do update
    set email=excluded.email,
        phone=excluded.phone,
        status='pending',
        requested_at=now(),
        reviewed_at=null,
        reviewed_by=null
    where public.workspace_access_requests.status in ('rejected','approved');

  select status into v_status
  from public.workspace_access_requests
  where workspace_id=v_workspace_id and user_id=v_user_id;

  return v_status;
end;
$$;

revoke all on function public.request_workspace_access() from public, anon;
grant execute on function public.request_workspace_access() to authenticated;

create or replace function public.approve_workspace_access(
  p_user_id uuid,
  p_role text
)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  v_workspace_id uuid;
  v_caller_role text;
begin
  if p_role not in ('admin','staff','customer') then
    raise exception 'Invalid membership role';
  end if;

  select id into v_workspace_id
  from public.workspaces
  where name='Sofiane - Customer Service Middle East'
  order by created_at
  limit 1;

  v_caller_role:=public.workspace_role(v_workspace_id);
  if v_caller_role<>'owner' then
    raise exception 'Only the workspace owner may approve access requests';
  end if;
  if not exists (
    select 1 from public.workspace_access_requests
    where workspace_id=v_workspace_id
      and user_id=p_user_id
      and status='pending'
  ) then
    raise exception 'Pending access request not found';
  end if;

  update public.workspace_members
  set role=p_role
  where workspace_id=v_workspace_id and user_id=p_user_id;

  if not found then
    insert into public.workspace_members(workspace_id,user_id,role)
    values(v_workspace_id,p_user_id,p_role);
  end if;

  update public.workspace_access_requests
  set status='approved',reviewed_at=now(),reviewed_by=auth.uid()
  where workspace_id=v_workspace_id and user_id=p_user_id;
end;
$$;

revoke all on function public.approve_workspace_access(uuid,text) from public, anon;
grant execute on function public.approve_workspace_access(uuid,text) to authenticated;

create or replace function public.reject_workspace_access(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  v_workspace_id uuid;
  v_caller_role text;
begin
  select id into v_workspace_id
  from public.workspaces
  where name='Sofiane - Customer Service Middle East'
  order by created_at
  limit 1;

  v_caller_role:=public.workspace_role(v_workspace_id);
  if v_caller_role<>'owner' then
    raise exception 'Only the workspace owner may reject access requests';
  end if;

  update public.workspace_access_requests
  set status='rejected',reviewed_at=now(),reviewed_by=auth.uid()
  where workspace_id=v_workspace_id and user_id=p_user_id and status='pending';

  if not found then
    raise exception 'Pending access request not found';
  end if;
end;
$$;

revoke all on function public.reject_workspace_access(uuid) from public, anon;
grant execute on function public.reject_workspace_access(uuid) to authenticated;

drop policy if exists "members can read apps" on public.apps;
create policy "members can read apps"
on public.apps for select to authenticated
using (public.workspace_role(workspace_id) is not null);

drop policy if exists "owners and admins manage apps" on public.apps;
create policy "owners and admins manage apps"
on public.apps for all to authenticated
using (public.workspace_role(workspace_id) in ('owner','admin'))
with check (public.workspace_role(workspace_id) in ('owner','admin'));

drop policy if exists "members can read tickets" on public.tickets;
create policy "members can read tickets"
on public.tickets for select to authenticated
using (public.workspace_role(workspace_id) in ('owner','admin','staff'));

drop policy if exists "staff can manage tickets" on public.tickets;
drop policy if exists "ticket support can insert and update" on public.tickets;
drop policy if exists "owner and admin can delete tickets" on public.tickets;

create policy "ticket support can insert"
on public.tickets for insert to authenticated
with check (public.workspace_role(workspace_id) in ('owner','admin','staff'));

create policy "ticket support can update"
on public.tickets for update to authenticated
using (public.workspace_role(workspace_id) in ('owner','admin','staff'))
with check (public.workspace_role(workspace_id) in ('owner','admin','staff'));

create policy "owner and admin can delete tickets"
on public.tickets for delete to authenticated
using (public.workspace_role(workspace_id) in ('owner','admin'));

alter table public.tickets
add column if not exists customer_app_id text,
add column if not exists customer_phone text,
add column if not exists attachments text[] not null default '{}';

insert into storage.buckets(
  id,name,public,file_size_limit,allowed_mime_types
) values (
  'support-ticket-attachments',
  'support-ticket-attachments',
  false,
  10485760,
  array['image/jpeg','image/png','image/webp','image/gif',
        'video/mp4','video/webm','video/quicktime']
)
on conflict (id) do update
set public=false,
    file_size_limit=excluded.file_size_limit,
    allowed_mime_types=excluded.allowed_mime_types;

grant usage on schema storage to anon, authenticated;
grant insert on storage.objects to anon, authenticated;
grant select on storage.objects to authenticated;

drop policy if exists "public can upload support ticket media" on storage.objects;
create policy "public can upload support ticket media"
on storage.objects for insert to anon, authenticated
with check (
  bucket_id='support-ticket-attachments'
  and (storage.foldername(name))[1]='incoming'
  and (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
  and array_length(storage.foldername(name),1)=2
);

drop policy if exists "workspace staff can read ticket media" on storage.objects;
create policy "workspace staff can read ticket media"
on storage.objects for select to authenticated
using (
  bucket_id='support-ticket-attachments'
  and exists (
    select 1
    from public.tickets t
    where t.attachments @> array[storage.objects.name]::text[]
      and public.workspace_role(t.workspace_id) in ('owner','admin','staff')
  )
);

drop function if exists public.submit_public_ticket(text,text,text,text);

create or replace function public.submit_public_ticket(
  p_workspace_name text,
  p_customer_name text,
  p_customer_phone text,
  p_customer_app_id text,
  p_subject text,
  p_description text,
  p_submission_id text,
  p_attachment_paths text[]
)
returns text
language plpgsql
security definer
set search_path=public
as $$
declare
  v_workspace_id uuid;
  v_ticket_id text;
begin
  if p_submission_id !~* '^[0-9a-f-]{36}$' then
    raise exception 'Invalid submission identifier';
  end if;

  if coalesce(length(trim(p_subject)),0)=0 then
    raise exception 'Ticket subject is required';
  end if;

  if coalesce(length(trim(p_customer_phone)),0)=0
     or p_customer_phone !~ '^\+[1-9][0-9]{7,14}$' then
    raise exception 'Valid international customer phone is required';
  end if;

  if coalesce(length(trim(p_customer_app_id)),0)=0 then
    raise exception 'App user ID is required';
  end if;

  if cardinality(coalesce(p_attachment_paths,'{}')) > 5 then
    raise exception 'A maximum of 5 attachments is allowed';
  end if;

  if exists (
    select 1
    from unnest(coalesce(p_attachment_paths,'{}')) as attachment(path)
    where path not like 'incoming/'||p_submission_id||'/%'
       or path !~* '\.(jpg|jpeg|png|webp|gif|mp4|webm|mov)$'
  ) then
    raise exception 'Invalid attachment path';
  end if;

  select id into v_workspace_id
  from public.workspaces
  where name=p_workspace_name
  limit 1;

  if v_workspace_id is null then
    raise exception 'Workspace not found';
  end if;

  insert into public.tickets(
    workspace_id, subject, customer_name, customer_phone, customer_app_id,
    description, attachments,
    status, priority
  ) values (
    v_workspace_id, trim(p_subject),
    nullif(trim(p_customer_name),''), trim(p_customer_phone),
    nullif(trim(p_customer_app_id),''),
    trim(p_description), coalesce(p_attachment_paths,'{}'),
    'open', 'normal'
  )
  returning id::text into v_ticket_id;

  return v_ticket_id;
end;
$$;

drop function if exists public.submit_public_ticket(text,text,text,text);
drop function if exists public.submit_public_ticket(text,text,text,text,text,text,text[]);

revoke all on function public.submit_public_ticket(text,text,text,text,text,text,text,text[]) from public;
grant execute on function public.submit_public_ticket(text,text,text,text,text,text,text,text[]) to anon, authenticated;
