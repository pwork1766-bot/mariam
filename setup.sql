-- Run this once in Supabase: SQL Editor > New query > paste > Run.
-- 1) Replace mariam@example.com below with Mariam's login email (her "username").

create or replace function public.is_mariam() returns boolean language sql stable as $$
  select coalesce(auth.jwt()->>'email','') = 'mariam@example.com'
$$;

create table if not exists public.gifts (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 40),
  msg  text not null check (char_length(msg) between 3 and 1200),
  sym  int  not null default 4 check (sym between 0 and 4),
  read boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.config (
  id int primary key check (id = 1),
  anon_allowed boolean not null default true,
  open_at timestamptz,
  close_at timestamptz
);
insert into public.config (id) values (1) on conflict do nothing;

alter table public.gifts enable row level security;
alter table public.config enable row level security;

-- Visitors: may ONLY add a gift. They cannot read, edit or delete anything.
create policy "anyone can send" on public.gifts for insert to anon, authenticated with check (true);
-- Only Mariam's account can read / update / delete.
create policy "mariam reads"   on public.gifts for select to authenticated using (public.is_mariam());
create policy "mariam updates" on public.gifts for update to authenticated using (public.is_mariam()) with check (public.is_mariam());
create policy "mariam deletes" on public.gifts for delete to authenticated using (public.is_mariam());

create policy "everyone reads config" on public.config for select to anon, authenticated using (true);
create policy "mariam edits config"   on public.config for update to authenticated using (public.is_mariam()) with check (public.is_mariam());

-- Server-side guard: opening/closing dates, anonymous switch, flood limit.
create or replace function public.gifts_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare c public.config; n int;
begin
  select * into c from public.config where id = 1;
  if c.open_at  is not null and now() < c.open_at  then raise exception 'not open yet'; end if;
  if c.close_at is not null and now() > c.close_at then raise exception 'closed'; end if;
  if not c.anon_allowed and new.name = 'Anonymous' then raise exception 'anonymous disabled'; end if;
  select count(*) into n from public.gifts where created_at > now() - interval '1 minute';
  if n >= 20 then raise exception 'too many gifts, try again soon'; end if;
  new.read := false;
  return new;
end $$;
drop trigger if exists gifts_guard on public.gifts;
create trigger gifts_guard before insert on public.gifts for each row execute function public.gifts_guard();
