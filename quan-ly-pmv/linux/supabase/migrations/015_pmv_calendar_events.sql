-- PMV owns its calendar. Times are wall-clock values without a zone; ends_at is exclusive.
begin;
create table public.calendar_events (
 id uuid primary key,
 user_id uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 client_modified_at timestamptz not null default now(),
 mutation_id uuid not null,
 deleted_at timestamptz,
 unique(user_id,id),
 title text not null check(length(trim(title)) between 1 and 500),
 note text,
 color text not null default 'teal' check(color in ('teal','blue','green','yellow','orange','red','purple','gray')),
 all_day boolean not null default false,
 starts_at timestamp not null,
 ends_at timestamp not null,
 repeat_freq text not null default 'none' check(repeat_freq in ('none','daily','weekly','monthly','yearly')),
 repeat_interval integer not null default 1 check(repeat_interval between 1 and 999),
 repeat_weekdays integer[] not null default '{}',
 repeat_until date,
 excluded_dates date[] not null default '{}',
 check(case when all_day then ends_at>starts_at and starts_at::time='00:00' and ends_at::time='00:00' else ends_at>=starts_at end),
 check(repeat_weekdays <@ array[1,2,3,4,5,6,7] and array_position(repeat_weekdays,null) is null),
 check((repeat_freq='weekly')=(cardinality(repeat_weekdays)>0)),
 check(repeat_until is null or repeat_until>=starts_at::date)
);
alter table public.calendar_events enable row level security;
alter table public.calendar_events force row level security;
create policy owner_select on public.calendar_events for select to authenticated using ((select auth.uid())=user_id);
revoke all on public.calendar_events from public,anon,authenticated;
grant select on public.calendar_events to authenticated;
create index calendar_events_sync_idx on public.calendar_events(user_id,updated_at,id);
create trigger stamp before insert or update on public.calendar_events for each row execute function public.finance_stamp();
-- Preserve all current RPC validations, idempotency and conflict handling.
do $migration$
declare source text; original text := $$'share_bills','share_bill_payments'$$;
begin
 select pg_get_functiondef('public.finance_apply(uuid,jsonb)'::regprocedure) into source;
 if position(original in source)=0 then raise exception 'Unexpected finance_apply allowlist'; end if;
 source:=replace(source,original,$$'share_bills','share_bill_payments','calendar_events'$$);
 execute source;
end $migration$;
notify pgrst, 'reload schema';
commit;
