"""SECURITY DIAGNOSTIC for SEC-RATE-LIMIT-ENUMERATION. Not an acceptance test:
it never passes the weakness. LOCAL STACK ONLY, no privileged SQL.

Exit 2 and "FINDING ... PRESENT" while the rate limit still tells an existing
account from an unknown one; exit 0 once it no longer does (the fix).

Observed 2026-12-10 on GoTrue v2.196.0 with max_frequency 60 s:
  /recover unknown address twice inside 60 s -> 200, 200
  /recover existing address twice inside 60 s -> 200, 429 over_email_send_rate_limit
  /signup  existing unconfirmed address again -> 429 over_email_send_rate_limit
The bodies are uniform; the 429 itself tells the caller the address exists.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _local_stack import PW, address, call, err  # noqa: E402

unknown = address("enum-unknown")
print("recover unknown #1", call("POST", "/auth/v1/recover", {"email": unknown})[0])
s, b = call("POST", "/auth/v1/recover", {"email": unknown})
unknown_second = s
print("recover unknown #2 inside 60 s", s, err(b))

known = address("enum-known")
call("POST", "/auth/v1/signup", {"email": known, "password": PW})
# Sign-up and recovery are limited separately, so the comparison is two
# /recover calls on the same existing address.
s, b = call("POST", "/auth/v1/recover", {"email": known})
print("recover existing #1", s, err(b))
s, b = call("POST", "/auth/v1/recover", {"email": known})
existing_second = s
print("recover existing #2 inside 60 s", s, err(b))

s, b = call("POST", "/auth/v1/signup", {"email": known, "password": PW})
print("signup existing unconfirmed again", s, err(b))

# The weakness is present when the second /recover inside the gap is treated
# differently for an existing and an unknown address.
present = unknown_second != existing_second
print(f"FINDING SEC-RATE-LIMIT-ENUMERATION: {'PRESENT' if present else 'NOT REPRODUCED'}"
      f"  [unknown #2={unknown_second} existing #2={existing_second}]")
sys.exit(2 if present else 0)
