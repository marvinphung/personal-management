-- Isolated fixtures only. Runner wraps this file in a rollback transaction.
insert into auth.users(id) values ('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select set_config('request.jwt.claim.sub','d1000000-0000-4000-8000-000000000001',true);
select public.finance_defaults();
reset role;
do $$
declare uid uuid:='d1000000-0000-4000-8000-000000000001'; food uuid; travel uuid; debt uuid; before jsonb; after jsonb;
begin
 select id into food from public.categories where user_id=uid and name='Ăn uống';
 select id into travel from public.categories where user_id=uid and name='Du lịch';
 select id into debt from public.categories where user_id=uid and behavior='cong_no_expense';
 if (select count(*) from public.tags where user_id=uid and name in ('ansang','taxi','caphe'))<>3 then raise exception 'Defaults missing'; end if;
 update public.tags set deleted_at=now() where user_id=uid and name='ansang';
 update public.tags set category_id=travel where user_id=uid and name='taxi';
 update public.categories set is_archived=true where id in (travel,debt);
 update public.categories set name='Ăn ngoài' where id=food;
 -- The first run may settle share bill tags of the archived category.
 perform public.finance_pmv_defaults(uid); perform public.finance_shared_bill_defaults(uid);
 if (select deleted_at from public.tags where user_id=uid and name='ansang') is null then raise exception 'Deleted tag came back'; end if;
 if (select category_id from public.tags where user_id=uid and name='taxi')<>travel then raise exception 'Moved tag was reset'; end if;
 if not (select is_archived from public.categories where id=travel) then raise exception 'Archived category came back'; end if;
 if (select name from public.categories where id=food)<>'Ăn ngoài' then raise exception 'Renamed category was reset'; end if;
 if (select is_archived from public.categories where id=debt) then raise exception 'Required debt category not restored'; end if;
 select jsonb_object_agg(id,updated_at) into before from (select id,updated_at from public.tags where user_id=uid union all select id,updated_at from public.categories where user_id=uid) r;
 perform public.finance_pmv_defaults(uid); perform public.finance_shared_bill_defaults(uid);
 select jsonb_object_agg(id,updated_at) into after from (select id,updated_at from public.tags where user_id=uid union all select id,updated_at from public.categories where user_id=uid) r;
 if before is distinct from after then raise exception 'Unchanged defaults were rewritten'; end if;
 delete from public.tags where user_id=uid and name='caphe';
 perform public.finance_pmv_defaults(uid);
 if not exists(select 1 from public.tags where user_id=uid and name='caphe') then raise exception 'Missing default not added'; end if;
end $$;
