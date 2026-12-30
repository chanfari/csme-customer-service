-- Run once in Supabase Dashboard: SQL Editor.
-- Keeps all service data protected while allowing public ticket submission.

alter table public.workspace_members
add column if not exists role text;

update public.workspace_members
set role='owner'
where role is null;

alter table public.workspace_members
alter column role set default 'staff';

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname='workspace_members_role_check'
  ) then
    alter table public.workspace_members
    add constraint workspace_members_role_check
    check (role in ('owner','admin','staff','customer'));
  end if;
end $$;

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

grant execute on function public.workspace_role(uuid) to authenticated;

alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;
alter table public.apps enable row level security;
alter table public.tickets enable row level security;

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
create policy "owners and admins can manage membership"
on public.workspace_members for all to authenticated
using (public.workspace_role(workspace_id) in ('owner','admin'))
with check (
  public.workspace_role(workspace_id)='owner'
  or (
    public.workspace_role(workspace_id)='admin'
    and role in ('staff','customer')
  )
);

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
using (public.workspace_role(workspace_id) is not null);

drop policy if exists "staff can manage tickets" on public.tickets;
create policy "staff can manage tickets"
on public.tickets for all to authenticated
using (public.workspace_role(workspace_id) in ('owner','admin','staff'))
with check (public.workspace_role(workspace_id) in ('owner','admin','staff'));

create or replace function public.submit_public_ticket(
  p_workspace_name text,
  p_customer_name text,
  p_subject text,
  p_description text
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
  if coalesce(length(trim(p_subject)),0)=0 then
    raise exception 'Ticket subject is required';
  end if;

  select id into v_workspace_id
  from public.workspaces
  where name=p_workspace_name
  limit 1;

  if v_workspace_id is null then
    raise exception 'Workspace not found';
  end if;

  insert into public.tickets(
    workspace_id, subject, customer_name, description,
    status, priority
  ) values (
    v_workspace_id, trim(p_subject),
    nullif(trim(p_customer_name),''), trim(p_description),
    'open', 'normal'
  )
  returning id::text into v_ticket_id;

  return v_ticket_id;
end;
$$;

grant execute on function public.submit_public_ticket(text,text,text,text) to anon, authenticated;
