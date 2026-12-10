"""Stage 1 (hybrid code + link) templates, against a SEPARATE LOCAL stack whose
config.toml points confirm_signup, recovery and email_change at
supabase/templates/stage1-hybrid/. No privileged SQL. Takes ~70 s.
Expected: 13 passed, 0 failed (the original inline run, 2026-12-10).
NOT YET RE-RUN in this sanitized form: verify before relying on it.
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _local_stack import PW, address, call, follow, latest_mail, rec, summary  # noqa: E402

a = address("hyb-su-link")
call("POST", "/auth/v1/signup", {"email": a, "password": PW})
c, l, _ = latest_mail(a, 0)
rec("signup email has code and link", bool(c and l))
st, tok, _ = follow(l)
rec("signup link confirms (redirect with session)", st in (302, 303) and tok, st)
s, _ = call("POST", "/auth/v1/verify", {"type": "signup", "email": a, "token": c})
rec("signup code refused after link used", s == 403, s)

a = address("hyb-su-code")
call("POST", "/auth/v1/signup", {"email": a, "password": PW})
c, l, _ = latest_mail(a, 0)
s, _ = call("POST", "/auth/v1/verify", {"type": "signup", "email": a, "token": c})
rec("signup code confirms", s == 200, s)
st, tok, e = follow(l)
rec("signup link refused after code used", not tok, f"{st} {e}")

time.sleep(61)
call("POST", "/auth/v1/recover", {"email": a})
c, l, _ = latest_mail(a, 1)
rec("recovery email has code and link", bool(c and l))
st, tok, _ = follow(l)
rec("recovery link opens session", st in (302, 303) and tok, st)
s, _ = call("POST", "/auth/v1/verify", {"type": "recovery", "email": a, "token": c})
rec("recovery code refused after link used", s == 403, s)

a2 = address("hyb-ec")
call("POST", "/auth/v1/signup", {"email": a2, "password": PW})
c, _, _ = latest_mail(a2, 0)
s, b = call("POST", "/auth/v1/verify", {"type": "signup", "email": a2, "token": c})
t = b["access_token"]
new = address("hyb-ec-new")
s, _ = call("PUT", "/auth/v1/user", {"email": new}, t)
rec("email change requested", s == 200, s)
cc, lc, _ = latest_mail(a2, 1)
cn, ln, _ = latest_mail(new, 0)
rec("both addresses get code and link", bool(cc and lc and cn and ln))
s, _ = call("POST", "/auth/v1/verify", {"type": "email_change", "email": a2, "token": cc})
rec("current address confirmed by code", s == 200, s)
st, tok, e = follow(ln)
rec("new address confirmed by link completes", st in (302, 303) and e is None, f"{st} {e}")
s, u = call("GET", "/auth/v1/user", token=t)
rec("email changed after mixed code and link", u.get("email") == new)
summary()
