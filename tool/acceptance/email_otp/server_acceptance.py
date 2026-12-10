"""Server-side Email OTP acceptance against the LOCAL code-only stack.

Run from anywhere:  python3 -B tool/acceptance/email_otp/server_acceptance.py
Environment and guards: see _local_stack.py. Needs BW_LOCAL_DB_CONTAINER:
two cases use PRIVILEGED local fixture SQL (ageing a code and a session).

Expected on the current code: 23 passed, 0 failed, and
FINDING SEC-RECOVERY-CLAIM: PRESENT (an open weakness, not a pass).
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _local_stack import (PW, address, call, err, finding, info, jwt_claims,  # noqa: E402
                          latest_mail, rec, require_synthetic_db, sql, summary)

require_synthetic_db()  # fail before any request if the fixture DB is not synthetic


def signup_confirmed(tag):
    a = address(tag)
    call("POST", "/auth/v1/signup", {"email": a, "password": PW})
    code, _, _ = latest_mail(a, 0)
    _, b = call("POST", "/auth/v1/verify", {"type": "signup", "email": a, "token": code})
    return a, (b or {}).get("access_token")


def password_login(a):
    s, b = call("POST", "/auth/v1/token?grant_type=password", {"email": a, "password": PW})
    return (b or {}).get("access_token") if s == 200 else None


def rows(b):
    return len(b) if isinstance(b, list) else b


# ---- 1. sign-up: valid, wrong, reused, expired ---------------------------------
a = address("signup")
s, _ = call("POST", "/auth/v1/signup", {"email": a, "password": PW})
rec("signup request accepted", s == 200, s)
code, link, subject = latest_mail(a, 0)
rec("signup email delivered to Mailpit with a code", code is not None, f"link={bool(link)}")
s, b = call("POST", "/auth/v1/verify",
            {"type": "signup", "email": a, "token": "000000" if code != "000000" else "111111"})
rec("signup wrong code refused", s in (400, 401, 403), f"{s} {err(b)}")
s, b = call("POST", "/auth/v1/verify", {"type": "signup", "email": a, "token": code})
rec("signup correct code confirms", s == 200 and "access_token" in (b or {}), s)
s, b = call("POST", "/auth/v1/verify", {"type": "signup", "email": a, "token": code})
rec("signup code cannot be reused", s in (400, 401, 403), f"{s} {err(b)}")

a = address("expired")
call("POST", "/auth/v1/signup", {"email": a, "password": PW})
code, _, _ = latest_mail(a, 0)
sql(f"update auth.users set confirmation_sent_at = now() - interval '2 hours' where email = '{a}'")
s, b = call("POST", "/auth/v1/verify", {"type": "signup", "email": a, "token": code})
rec("signup code expired after otp_expiry (local DB aged 2 h)", s in (400, 401, 403), f"{s} {err(b)}")

# ---- 2. resend gap; uniform recovery answer ---------------------------------------
a = address("resend")
call("POST", "/auth/v1/signup", {"email": a, "password": PW})
latest_mail(a, 0)
s, b = call("POST", "/auth/v1/resend", {"type": "signup", "email": a})
rec("resend inside max_frequency refused by server", s == 429, f"{s} {err(b)}")

known, _ = signup_confirmed("enum-known")
time.sleep(61)  # leave the per-user gap from sign-up
s1, b1 = call("POST", "/auth/v1/recover", {"email": known})
s2, b2 = call("POST", "/auth/v1/recover", {"email": address("enum-unknown")})
rec("recover: known and unknown address get the same first answer", s1 == s2 and b1 == b2,
    f"known={s1} unknown={s2}")
s3, b3 = call("POST", "/auth/v1/recover", {"email": known})
rec("recover: second request inside the gap is rate-limited", s3 == 429, f"{s3} {err(b3)}")
# Whether that 429 reveals account existence is SEC-RATE-LIMIT-ENUMERATION:
# see enumeration_probe.py. It is not judged here.

# ---- 3. recovery session vs backend authorization ------------------------------
code, _, _ = latest_mail(known, 1)
s, b = call("POST", "/auth/v1/verify", {"type": "recovery", "email": known, "token": code})
rtok = (b or {}).get("access_token")
rec("recovery code opens a session", s == 200 and rtok is not None, s)
if rtok:
    c = jwt_claims(rtok)
    info("recovery JWT", "amr=" + ",".join(x.get("method", "?") for x in c.get("amr", []))
         + f" aal={c.get('aal')}")
    s, b = call("GET", "/rest/v1/profiles?select=id", token=rtok)
    rec("recovery session (unclaimed) reads no profile rows", s == 200 and b == [], f"{s} rows={rows(b)}")
    s, b = call("POST", "/rest/v1/rpc/is_current_app_session", {}, token=rtok)
    rec("recovery session is not the current app session", s == 200 and b is False, f"{s} {b}")
    s, b = call("POST", "/rest/v1/rpc/get_subscription_state", {}, token=rtok)
    rec("recovery session: gated RPC refused", s >= 400, f"{s} {err(b)}")
    s, b = call("POST", "/rest/v1/rpc/claim_current_app_session", {}, token=rtok)
    s2, b2 = call("GET", "/rest/v1/profiles?select=id", token=rtok)
    finding("SEC-RECOVERY-CLAIM",
            s == 200 and b is True and isinstance(b2, list) and len(b2) > 0,
            f"claim={s}/{b} rows_after={rows(b2)}")
    s, b = call("PUT", "/auth/v1/user", {"password": PW + "x"}, token=rtok)
    rec("recovery session may set a new password (intended)", s == 200, f"{s} {err(b)}")

# ---- 4. Single Active Device -----------------------------------------------------
a, _ = signup_confirmed("sad")
ta = password_login(a)
call("POST", "/rest/v1/rpc/claim_current_app_session", {}, token=ta)
s, b = call("GET", "/rest/v1/profiles?select=id", token=ta)
rec("SAD: device A claimed reads its profile", s == 200 and isinstance(b, list) and len(b) == 1,
    f"{s} rows={rows(b)}")
tb = password_login(a)
s, b = call("POST", "/rest/v1/rpc/claim_current_app_session", {}, token=tb)
rec("SAD: device B claims", s == 200 and b is True, f"{s} {b}")
s, b = call("GET", "/rest/v1/profiles?select=id", token=ta)
rec("SAD: device A loses data access", s == 200 and b == [], f"{s} rows={rows(b)}")
s, b = call("POST", "/rest/v1/rpc/claim_current_app_session", {}, token=ta)
rec("SAD: device A cannot reclaim", s >= 400 and "superseded" in json.dumps(b), f"{s} {err(b)}")

# ---- 5. password change needs a reauthentication nonce ----------------------------
a, _ = signup_confirmed("reauth")
t = password_login(a)
sql("update auth.sessions set created_at = now() - interval '25 hours' "
    f"where user_id = (select id from auth.users where email = '{a}')")
s, b = call("PUT", "/auth/v1/user", {"password": PW + "y"}, token=t)
rec("old session: password change without nonce refused", s in (400, 401, 403, 422), f"{s} {err(b)}")
s, _ = call("GET", "/auth/v1/reauthenticate", token=t)
code, _, _ = latest_mail(a, 1)
rec("reauthentication code sent", s == 200 and code is not None, s)
s, b = call("PUT", "/auth/v1/user", {"password": PW + "y", "nonce": "000000"}, token=t)
rec("wrong reauthentication nonce refused", s >= 400, f"{s} {err(b)}")
s, b = call("PUT", "/auth/v1/user", {"password": PW + "y", "nonce": code}, token=t)
rec("correct nonce changes password", s == 200, f"{s} {err(b)}")
s, b = call("PUT", "/auth/v1/user", {"password": PW + "z", "nonce": code}, token=t)
rec("nonce cannot be reused", s >= 400, f"{s} {err(b)}")

summary()
