#!/bin/zsh
# usage: run_simulator_ui.sh <test-file> <lang en|ar> <appearance light|dark> [resend true|false] [extra --dart-define ...]
# Env: BW_EXPORT_DIR (isolated export with these tests in integration_test/),
#      BW_SIM_UDID (a throwaway simulator), BW_EVIDENCE_DIR (output),
#      BW_LOCAL_SUPABASE_URL, BW_LOCAL_SUPABASE_PUBLISHABLE_KEY.
# The tests themselves refuse to run without BW_ACCEPTANCE_ISOLATED=true and a
# loopback SUPABASE_URL. Reinstalls the app and resets the simulator keychain before the run, then
# records screenshots every 2 s and the app's sockets while the test runs.
set -u
HERE=${0:A:h}; T=$1; L=$2; AP=$3; RS=${4:-false}; shift 4 2>/dev/null || shift $#
case "${BW_LOCAL_SUPABASE_URL:-}" in http://127.0.0.1:*|http://localhost:*) ;; *) echo "REFUSED: BW_LOCAL_SUPABASE_URL must be a loopback URL"; exit 1;; esac
: ${BW_LOCAL_SUPABASE_PUBLISHABLE_KEY:?set the local stack publishable key} ${BW_EXPORT_DIR:?} ${BW_SIM_UDID:?} ${BW_EVIDENCE_DIR:?}
python3 -B "$HERE/_local_stack.py" || exit 1   # loopback and production-marker guards
U=$BW_SIM_UDID; OUT=$BW_EVIDENCE_DIR/${T:t:r}-$L-$AP$([[ $RS == true ]] && echo -resend); mkdir -p "$OUT"
BUNDLE=${BW_BUNDLE_ID:-com.nmodigital.brokerwallet}
xcrun simctl uninstall $U $BUNDLE 2>/dev/null; xcrun simctl keychain $U reset; xcrun simctl ui $U appearance $AP
$HERE/netwatch.sh $U $OUT/net.log 600 &; NW=$!
( i=0; while kill -0 $NW 2>/dev/null; do xcrun simctl io $U screenshot $OUT/s$(printf %03d $i).png >/dev/null 2>&1; i=$((i+1)); sleep 2; done ) &; SH=$!
(cd "$BW_EXPORT_DIR" && flutter test "integration_test/${T:t}" -d $U --no-pub \
  --dart-define=BW_ACCEPTANCE_ISOLATED=true \
  --dart-define=SUPABASE_URL="$BW_LOCAL_SUPABASE_URL" \
  --dart-define=SUPABASE_PUBLISHABLE_KEY="$BW_LOCAL_SUPABASE_PUBLISHABLE_KEY" \
  --dart-define=EMAIL_OTP_ENABLED=true \
  --dart-define=R2_UPLOAD_WORKER_URL=http://127.0.0.1:9 --dart-define=TOOLKIT_WORKER_URL=http://127.0.0.1:9 \
  --dart-define=BW_UI_LANG=$L --dart-define=BW_UI_RESEND=$RS "$@") > $OUT/test.log 2>&1
RC=$?; echo "test exit $RC" >> $OUT/test.log
sleep 3; kill $NW $SH 2>/dev/null; wait 2>/dev/null
awk '{print $5}' $OUT/net.log | grep -v -E '^(127\.0\.0\.1|\[::1\]|localhost)' | sort -u > $OUT/non-loopback.txt
echo "exit=$RC non_loopback=$(grep -c . $OUT/non-loopback.txt) out=$OUT"; exit $RC
