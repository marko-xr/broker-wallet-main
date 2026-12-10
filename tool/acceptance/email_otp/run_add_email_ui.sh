#!/bin/zsh
# usage: run_add_email_ui.sh
# PRIVILEGED LOCAL FIXTURE, local stack only. Builds an email-less phone-style
# account the way a phone sign-up would look, without any SMS provider:
#   1. admin API creates a confirmed email account (service role key);
#   2. a password grant gives a session, which is claimed for Single Active Device;
#   3. in ONE local transaction with triggers suspended
#      (set local session_replication_role = replica): sign-in method 'phone',
#      a synthetic confirmed phone, email and profile email cleared.
# This proves the Add Email UI and the email-change-by-code path. It is NOT
# phone-provider (SMS) end-to-end acceptance.
# Env: as run_simulator_ui.sh, plus BW_LOCAL_SUPABASE_ANON_KEY,
#      BW_LOCAL_SUPABASE_SERVICE_ROLE_KEY, BW_LOCAL_DB_CONTAINER (required, no default).
# Refuses to run unless every account in that database is synthetic.
set -u
HERE=${0:A:h}; API=${BW_LOCAL_SUPABASE_URL:-}; DB=${BW_LOCAL_DB_CONTAINER:?name the local Supabase DB container explicitly}
case "$API" in http://127.0.0.1:*|http://localhost:*) ;; *) echo "REFUSED: BW_LOCAL_SUPABASE_URL must be a loopback URL"; exit 1;; esac
: ${BW_LOCAL_SUPABASE_ANON_KEY:?} ${BW_LOCAL_SUPABASE_SERVICE_ROLE_KEY:?}
# Loopback, production-marker and synthetic-database guards, before any write.
python3 -B "$HERE/_local_stack.py" --privileged || exit 1
TS=$(date +%s); OLD="bw-add-old-$TS-local-acceptance@outlook.com"; NEW="bw-add-new-$TS-local-acceptance@outlook.com"
PW="Bw-$(openssl rand -hex 12)"
J() { python3 -I -c "import sys,json;print(json.load(sys.stdin)[sys.argv[1]])" "$1"; }
UID_=$(curl -s -X POST "$API/auth/v1/admin/users" -H "apikey: $BW_LOCAL_SUPABASE_SERVICE_ROLE_KEY" \
  -H "Authorization: Bearer $BW_LOCAL_SUPABASE_SERVICE_ROLE_KEY" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$OLD\",\"password\":\"$PW\",\"email_confirm\":true,\"user_metadata\":{\"name\":\"BW Add Email\"}}" | J id)
TOK=$(curl -s -X POST "$API/auth/v1/token?grant_type=password" -H "apikey: $BW_LOCAL_SUPABASE_ANON_KEY" \
  -H 'Content-Type: application/json' -d "{\"email\":\"$OLD\",\"password\":\"$PW\"}")
RT=$(print -r -- "$TOK" | J refresh_token); AT=$(print -r -- "$TOK" | J access_token)
curl -s -o /dev/null -X POST "$API/rest/v1/rpc/claim_current_app_session" -H "apikey: $BW_LOCAL_SUPABASE_ANON_KEY" \
  -H "Authorization: Bearer $AT" -H 'Content-Type: application/json' -d '{}'
docker exec $DB psql -U postgres -v ON_ERROR_STOP=1 -q -c "begin; set local session_replication_role = replica;
  insert into public.account_sign_in_methods(user_id, primary_method) values ('$UID_','phone')
    on conflict (user_id) do update set primary_method = 'phone';
  update auth.users set email = null, email_confirmed_at = null,
    phone = '9715000'||substr('$TS',5,6), phone_confirmed_at = now() where id = '$UID_';
  update public.profiles set email = null where id = '$UID_'; commit;"
$HERE/run_simulator_ui.sh add_email_code_acceptance_test.dart en light false \
  --dart-define=BW_ADD_REFRESH="$RT" --dart-define=BW_ADD_EMAIL="$NEW"; RC=$?
docker exec $DB psql -U postgres -tAc "select 'db: new_email_set=' || (email = '$NEW') || ' confirmed=' || (email_confirmed_at is not null) from auth.users where id = '$UID_'"
exit $RC
