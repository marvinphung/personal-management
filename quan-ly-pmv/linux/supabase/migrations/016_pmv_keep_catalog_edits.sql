-- finance_defaults runs on every sync. It must add what is missing, not undo the
-- owner's edits or rewrite unchanged rows. No stored row is changed here.
begin;
do $migration$
declare
 source text;
 category_old text := $$on conflict(id) do update set behavior = excluded.behavior, is_archived = false;$$;
 -- Debt and investment screens need their own categories, so only those are restored.
 category_new text := $$on conflict do nothing;
   update public.categories c set behavior = beh, is_archived = false
     where c.id = category and beh <> 'normal' and (c.behavior is distinct from beh or c.is_archived);
   if not exists(select 1 from public.categories c where c.id = category) then continue; end if;$$;
 tag_old text := $$on conflict(id) do update set category_id = excluded.category_id, deleted_at = null;$$;
begin
 select pg_get_functiondef('public.finance_pmv_defaults(uuid)'::regprocedure) into source;
 if position(category_old in source)=0 or position(tag_old in source)=0 then raise exception 'Unexpected finance_pmv_defaults'; end if;
 execute replace(replace(source,category_old,category_new),tag_old,'on conflict do nothing;');
end $migration$;
commit;
