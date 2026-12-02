-- SELECT ONLY. Delete Account acceptance read-back for ONE designated disposable
-- account (task 02D, docs/ACCOUNT_DELETION_02D.md section 8b). Replace the uuid
-- in `params` (a copy outside the repository), run before the deletion, right after
-- it, and again >= 10 minutes later (the finalizer's R2 sweep). Prints counts and
-- statuses only, never a value of the account.
--   before: the account and what it owns exist;
--   after:  every row below is 0, except the deletion job (auth_deleted, then gone
--           once the finalizer proved the R2 prefix empty).
with params as (
  select '00000000-0000-4000-8000-000000000000'::uuid as u
),
owned as (
  -- Every public uuid column that names an account, counted for this account
  -- (query_to_xml keeps this a single read-only SELECT).
  select c.table_name || '.' || c.column_name as item,
         (xpath('/row/n/text()', query_to_xml(
            format('select count(*) as n from public.%I where %I = %L', c.table_name, c.column_name, p.u),
            false, true, '')))[1]::text::int as n
    from information_schema.columns c
    join information_schema.tables t
      on t.table_schema = c.table_schema and t.table_name = c.table_name and t.table_type = 'BASE TABLE'
   cross join params p
   where c.table_schema = 'public'
     and c.data_type = 'uuid'
     and (c.column_name in ('owner_id', 'user_id', 'recipient_id', 'profile_id', 'target_user_id', 'actor_id')
          or (c.table_name = 'profiles' and c.column_name = 'id'))
)
select 'auth.users' as item, (select count(*) from auth.users, params where id = params.u)::int as n, null::text as status
union all select 'auth.identities', (select count(*) from auth.identities, params where user_id = params.u)::int, null
union all select 'auth.sessions', (select count(*) from auth.sessions, params where user_id = params.u)::int, null
union all select 'auth.refresh_tokens', (select count(*) from auth.refresh_tokens, params where user_id = params.u::text)::int, null
union all select 'storage.objects (owner or owner_id)',
  (select count(*) from storage.objects o, params
    where (to_jsonb(o) ->> 'owner') = params.u::text or (to_jsonb(o) ->> 'owner_id') = params.u::text)::int, null
union all select 'account_deletion_jobs', (select count(*) from public.account_deletion_jobs, params where user_id = params.u)::int,
  (select string_agg(status || ' / bucket ' || bucket || coalesce(' / sweep after ' || to_char(cleanup_not_before, 'HH24:MI:SS'), ''), ', ')
     from public.account_deletion_jobs, params where user_id = params.u)
union all select 'media_objects by bucket', (select count(*) from public.media_objects, params where owner_id = params.u)::int,
  (select string_agg(bucket || ' ' || status || ' x' || n, ', ')
     from (select bucket, status, count(*) n from public.media_objects, params where owner_id = params.u group by 1, 2) m)
union all select item, n, null from owned where n > 0 or item = 'profiles.id'
order by 1;
