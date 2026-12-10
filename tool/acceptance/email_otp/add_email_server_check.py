"""Add Email by code at the server, against a LOCAL code-only stack.

PRIVILEGED LOCAL FIXTURE: an email-less account is made by clearing the email
of a fresh account with postgres SQL in the local container. This proves the
GoTrue email-change-by-code path only; it is not phone-provider acceptance.
Needs BW_LOCAL_DB_CONTAINER. Takes ~70 s (one 60 s resend gap).
Expected: 8 passed, 0 failed.
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _local_stack import (PW, address, call, err, latest_mail, rec,  # noqa: E402
                          require_synthetic_db, sql, summary)

require_synthetic_db()  # fail before any request if the fixture DB is not synthetic

old, new = address("addemail-old"), address("addemail-new")
call("POST", "/auth/v1/signup", {"email": old, "password": PW})
code, _, _ = latest_mail(old, 0)
s, b = call("POST", "/auth/v1/verify", {"type": "signup", "email": old, "token": code})
token, uid = b["access_token"], b["user"]["id"]
call("POST", "/rest/v1/rpc/claim_current_app_session", {}, token)
sql(f"update auth.users set email = null, email_confirmed_at = null where id = '{uid}'")
s, u = call("GET", "/auth/v1/user", token=token)
rec("fixture account has no email", not u.get("email"))

s, b = call("PUT", "/auth/v1/user", {"email": new}, token)
rec("add email request accepted", s == 200, s)
c1, _, _ = latest_mail(new, 0)
rec("code sent to the new address", bool(c1))
s, b = call("POST", "/auth/v1/verify", {"type": "email_change", "email": new, "token": "000000"})
rec("wrong code refused", s == 403, f"{s} {err(b)}")
time.sleep(61)
s, _ = call("PUT", "/auth/v1/user", {"email": new}, token)
c2, _, _ = latest_mail(new, 1)
rec("re-request after the gap sends a new code", s == 200 and c2 and c2 != c1, s)
s, b = call("POST", "/auth/v1/verify", {"type": "email_change", "email": new, "token": c1})
rec("old code refused after re-request", s == 403, f"{s} {err(b)}")
s, _ = call("POST", "/auth/v1/verify", {"type": "email_change", "email": new, "token": c2})
rec("new code accepted", s == 200, s)
s, u = call("GET", "/auth/v1/user", token=token)
rec("same account now has the confirmed address", u.get("id") == uid and u.get("email") == new
    and bool(u.get("email_confirmed_at")))
summary()
