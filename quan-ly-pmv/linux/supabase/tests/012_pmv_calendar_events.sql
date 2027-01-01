-- Fake data only; caller runs in a transaction and rolls back.
insert into auth.users(id) values('d1000000-0000-4000-8000-000000000001'),('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','d1000000-0000-4000-8000-000000000001',true);
do $$
declare op uuid:=gen_random_uuid(); base jsonb; result jsonb; bad jsonb; blocked boolean; row public.calendar_events;
begin
 base:=jsonb_build_object('id','d2000000-0000-4000-8000-000000000001','user_id',auth.uid(),
 'created_at',now(),'updated_at',now(),'client_modified_at',now(),'mutation_id',gen_random_uuid(),'deleted_at',null,
 'title','Test meeting','note',null,'color','blue','all_day',false,
 'starts_at','2027-01-05T09:00:00','ends_at','2027-01-05T10:00:00','repeat_freq','weekly','repeat_interval',1,
 'repeat_weekdays',jsonb_build_array(2,4),'repeat_until',null,'excluded_dates',jsonb_build_array('2027-01-07'));
 result:=public.finance_apply(op,jsonb_build_array(jsonb_build_object('table','calendar_events','data',base)));
 if result->>'conflict'<>'false' then raise exception 'Event push failed';end if;
 perform public.finance_apply(op,jsonb_build_array(jsonb_build_object('table','calendar_events','data',base)));
 select * into strict row from public.calendar_events;
 if row.starts_at<>'2027-01-05 09:00' or row.repeat_weekdays<>array[2,4] or row.excluded_dates<>array['2027-01-07'::date] then raise exception 'Event changed in transit';end if;
 if to_jsonb(row)->>'starts_at'<>'2027-01-05T09:00:00' then raise exception 'Wall time gained a zone';end if;
 -- An older edit loses; a newer one wins.
 result:=public.finance_apply(gen_random_uuid(),jsonb_build_array(jsonb_build_object('table','calendar_events','data',base||jsonb_build_object('title','Old','client_modified_at',now()-interval '1 hour','mutation_id',gen_random_uuid()))));
 if result->>'conflict'<>'true' then raise exception 'Stale edit accepted';end if;
 foreach bad in array array[
  '{"title":"  "}','{"color":"pink"}','{"ends_at":"2027-01-05T08:00:00"}','{"all_day":true}',
  '{"repeat_weekdays":[]}','{"repeat_weekdays":[8]}','{"repeat_freq":"daily"}','{"repeat_interval":0}','{"repeat_until":"2027-01-01"}']::jsonb[] loop
  blocked:=false;
  begin perform public.finance_apply(gen_random_uuid(),jsonb_build_array(jsonb_build_object('table','calendar_events','data',base||bad||jsonb_build_object('id',gen_random_uuid()))));
  exception when check_violation then blocked:=true;end;
  if not blocked then raise exception 'Invalid event accepted: %',bad;end if;
 end loop;
 blocked:=false;
 begin update public.calendar_events set title='x';exception when insufficient_privilege then blocked:=true;end;
 if not blocked then raise exception 'Direct write allowed';end if;
 -- Existing entities keep working through the patched RPC.
 perform public.finance_apply(gen_random_uuid(),jsonb_build_array(jsonb_build_object('table','notes','data',jsonb_build_object(
  'id',gen_random_uuid(),'user_id',auth.uid(),'created_at',now(),'updated_at',now(),'client_modified_at',now(),'mutation_id',gen_random_uuid(),
  'title','Test note','content','','is_pinned',false,'reminder_at',now()))));
 if (select count(*) from public.notes)<>1 then raise exception 'Notes stopped syncing';end if;
end $$;
select set_config('request.jwt.claim.sub','d1000000-0000-4000-8000-000000000002',true);
do $$ begin if exists(select 1 from public.calendar_events) then raise exception 'RLS isolation failed';end if;end $$;
reset role;
