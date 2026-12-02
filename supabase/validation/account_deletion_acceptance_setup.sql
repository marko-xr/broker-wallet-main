-- SELECT ONLY. Task 02D acceptance SETUP check (docs/ACCOUNT_DELETION_02D.md section 8b):
-- the accounts created after the acceptance baseline T0, masked, with what the
-- acceptance needs to see before anything is deleted:
--   - a unique Supabase Auth user per test identity, its providers and identity count
--     (an unexpected second provider = an accidental link);
--   - exactly one profile;
--   - its media rows by bucket (the staging build stores them in
--     broker-wallet-media-staging) and listings;
--   - whether it holds the Single Active Device claim.
-- Replace T0 in `params` (a copy outside the repository). Prints no full email,
-- phone, name or id.
with params as (
  select '2026-12-02T12:00:39Z'::timestamptz as t0
)
select right(u.id::text, 6) as id_tail,
       to_char(u.created_at at time zone 'UTC', 'MM-DD HH24:MI') as created_utc,
       case when coalesce(u.email, '') = '' then '-'
            else left(split_part(u.email, '@', 1), 3) || '…@' || split_part(u.email, '@', 2) end as email_masked,
       (u.email_confirmed_at is not null) as email_confirmed,
       case when coalesce(u.phone, '') = '' then '-' else '…' || right(u.phone, 2) end as phone_masked,
       coalesce((select string_agg(i.provider, '+' order by i.provider) from auth.identities i where i.user_id = u.id), '-') as providers,
       (select count(*) from auth.identities i where i.user_id = u.id) as identities,
       (select count(*) from public.profiles p where p.id = u.id) as profiles,
       coalesce((select string_agg(m.bucket || ' x' || m.n, ', ')
                   from (select bucket, count(*) n from public.media_objects where owner_id = u.id group by bucket) m), '-') as media_by_bucket,
       (select count(*) from public.offers o where o.owner_id = u.id) as offers,
       exists (select 1 from public.user_active_sessions s where s.user_id = u.id) as active_device
  from auth.users u, params
 where u.created_at > params.t0
 order by u.created_at;
