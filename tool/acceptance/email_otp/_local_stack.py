"""Shared guards and helpers for the local Email OTP acceptance kit.

LOCAL STACK ONLY. Nothing here may reach the hosted project.

Required environment (explicit; there is no production fallback):
  BW_LOCAL_SUPABASE_URL        loopback API URL, e.g. http://127.0.0.1:54321
  BW_LOCAL_SUPABASE_ANON_KEY   the local stack's anon key (`supabase status`)
Optional:
  BW_LOCAL_MAILPIT_URL         default http://127.0.0.1:54324 (loopback only)
  BW_LOCAL_DB_CONTAINER        required only by scripts that run privileged
                               fixture SQL; no default
  BW_LOCAL_SUPABASE_PUBLISHABLE_KEY, BW_LOCAL_SUPABASE_SERVICE_ROLE_KEY
                               checked against production markers when set

Guards, applied on import:
  * every URL must be loopback (127.0.0.1, localhost, ::1);
  * no key or URL may carry the production project ref or the production
    publishable key, both read from lib/src/config/supabase_config.dart
    (a missing file stops the run: fail closed);
  * a JWT key carrying a hosted project `ref` claim is refused.
Privileged SQL additionally requires an explicit Supabase CLI DB container
on the local Docker daemon whose accounts are all synthetic (see
require_synthetic_db). Output is statuses and error codes only: never
tokens, codes or passwords.

Run `python3 -B _local_stack.py` to check the environment without making a
request; add `--privileged` to also check the fixture database.
"""
import base64
import html
import http.client
import json
import os
import re
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
LOOPBACK = ("127.0.0.1", "localhost", "::1")
# Addresses and phones this kit creates. Anything else in the fixture
# database means it is not the isolated synthetic stack.
SYNTHETIC_EMAIL_SQL = r"(@example\.test|-local-acceptance@outlook\.com)$"
SYNTHETIC_PHONE_SQL = r"^9715000[0-9]{6}$"


def _die(message):
    sys.exit(f"REFUSED: {message}")


def _production_markers():
    path = os.path.join(REPO, "lib", "src", "config", "supabase_config.dart")
    try:
        source = open(path, encoding="utf-8").read()
    except OSError:
        _die(f"cannot read {os.path.relpath(path, REPO)} to load production markers")
    markers = re.findall(r"productionProjectRef\s*=\s*'([^']+)'", source)
    markers += re.findall(r"'SUPABASE_PUBLISHABLE_KEY',\s*defaultValue:\s*'([^']+)'", source)
    if len(markers) < 2:
        _die("production markers not found in supabase_config.dart")
    return markers


def _require_loopback(name, url):
    if urllib.parse.urlparse(url).hostname not in LOOPBACK:
        _die(f"{name} is not a loopback URL")


def _check_key(name, value, markers):
    if any(m in value for m in markers):
        _die(f"{name} carries a production marker")
    parts = value.split(".")
    if len(parts) == 3:  # JWT: hosted keys name their project in `ref`
        try:
            claims = json.loads(base64.urlsafe_b64decode(parts[1] + "=" * (-len(parts[1]) % 4)))
        except ValueError:
            _die(f"{name} is not a readable key")
        if claims.get("ref"):
            _die(f"{name} belongs to a hosted project")


API = os.environ.get("BW_LOCAL_SUPABASE_URL", "").rstrip("/")
if not API:
    _die("BW_LOCAL_SUPABASE_URL is not set (no default, by design)")
MAIL = os.environ.get("BW_LOCAL_MAILPIT_URL", "http://127.0.0.1:54324").rstrip("/")
_MARKERS = _production_markers()
for _name, _url in (("BW_LOCAL_SUPABASE_URL", API), ("BW_LOCAL_MAILPIT_URL", MAIL)):
    _require_loopback(_name, _url)
    if any(m in _url for m in _MARKERS):
        _die(f"{_name} carries a production marker")
for _name in ("BW_LOCAL_SUPABASE_ANON_KEY", "BW_LOCAL_SUPABASE_PUBLISHABLE_KEY",
              "BW_LOCAL_SUPABASE_SERVICE_ROLE_KEY"):
    if os.environ.get(_name):
        _check_key(_name, os.environ[_name], _MARKERS)

PW = "Bw-" + secrets.token_urlsafe(18)  # random per run, never printed
CODE_RE = re.compile(r'direction:ltr;">(\d{6,10})</td>')
LINK_RE = re.compile(r'href="(http[^"]*/auth/v1/verify[^"]*)"')

results = []
findings = []


def rec(case, ok, detail=""):
    """An acceptance check: counted, and any FAIL fails the run."""
    results.append((case, ok))
    print(("PASS " if ok else "FAIL ") + case + (f"  [{detail}]" if detail else ""), flush=True)


def info(case, detail=""):
    """An observation: printed, never counted."""
    print("INFO " + case + (f"  [{detail}]" if detail else ""), flush=True)


def finding(finding_id, present, detail=""):
    """A security diagnostic. PRESENT means the weakness still reproduces;
    it is reported, never counted as a pass."""
    findings.append((finding_id, present))
    print(f"FINDING {finding_id}: {'PRESENT' if present else 'NOT REPRODUCED'}"
          + (f"  [{detail}]" if detail else ""), flush=True)


def summary():
    fails = [c for c, ok in results if not ok]
    print(f"\n{len(results) - len(fails)} passed, {len(fails)} failed")
    for finding_id, present in findings:
        print(f"finding {finding_id}: {'PRESENT (open, see docs/CURRENT_CHECKPOINT.md)' if present else 'not reproduced'}")
    sys.exit(1 if fails else 0)


def anon_key():
    key = os.environ.get("BW_LOCAL_SUPABASE_ANON_KEY")
    if not key:
        _die("BW_LOCAL_SUPABASE_ANON_KEY is not set")
    return key


def call(method, path, body=None, token=None):
    key = anon_key()
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("apikey", key)
    req.add_header("Authorization", "Bearer " + (token or key))
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except ValueError:
            return e.code, None


def err(body):
    if isinstance(body, dict):
        return body.get("error_code") or body.get("code") or ""
    return ""


def address(tag):
    return f"bw-acc-{tag}-{int(time.time() * 1000)}@example.test"


def jwt_claims(token):
    part = token.split(".")[1]
    return json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))


def latest_mail(to, after, wait=20):
    """Newest Mailpit message to `to` once more than `after` exist:
    (code or None, verify link or None, subject or None)."""
    end = time.time() + wait
    while time.time() < end:
        q = urllib.parse.urlencode({"query": f'to:"{to}"'})
        with urllib.request.urlopen(f"{MAIL}/api/v1/search?{q}", timeout=10) as r:
            msgs = json.loads(r.read()).get("messages") or []
        if len(msgs) > after:
            with urllib.request.urlopen(f"{MAIL}/api/v1/message/{msgs[0]['ID']}", timeout=10) as r:
                full = json.loads(r.read())
            body = full.get("HTML") or ""
            codes = CODE_RE.findall(body)
            links = [html.unescape(x) for x in LINK_RE.findall(body)]
            return (codes[0] if codes else None), (links[0] if links else None), full.get("Subject")
        time.sleep(0.25)
    return None, None, None


def follow(link):
    """GET a verify link without following it: (status, has_session, error_code)."""
    u = urllib.parse.urlparse(link)
    if u.hostname not in LOOPBACK:
        _die("verify link points at a non-loopback host")
    conn = http.client.HTTPConnection(u.hostname, u.port, timeout=10)
    conn.request("GET", u.path + "?" + u.query)
    r = conn.getresponse()
    loc = r.getheader("Location") or ""
    m = re.search(r"error_code=([a-z_]+)", loc)
    return r.status, "access_token=" in loc, (m.group(1) if m else None)


# ---- privileged fixture SQL ----------------------------------------------------
_db_checked = False


def _psql(container, query):
    out = subprocess.run(["docker", "exec", container, "psql", "-U", "postgres", "-v",
                          "ON_ERROR_STOP=1", "-tAc", query],
                         capture_output=True, text=True, timeout=30)
    if out.returncode != 0:
        _die(f"fixture SQL failed in {container}: {out.stderr.strip()[:200]}")
    return out.stdout.strip()


def require_synthetic_db():
    """Refuse privileged SQL unless the target is an isolated synthetic stack:
    an explicitly named Supabase CLI DB container on the local Docker daemon,
    whose every account is one this kit could have created."""
    global _db_checked
    container = os.environ.get("BW_LOCAL_DB_CONTAINER", "")
    if not re.fullmatch(r"supabase_db_[a-z0-9_]+", container):
        _die("BW_LOCAL_DB_CONTAINER must name a Supabase CLI DB container (supabase_db_<project>)")
    docker_host = os.environ.get("DOCKER_HOST", "")
    if docker_host and not docker_host.startswith(("unix://", "npipe://")):
        _die("DOCKER_HOST points at a remote Docker daemon")
    labels = subprocess.run(["docker", "inspect", "-f",
                             '{{index .Config.Labels "com.supabase.cli.project"}}', container],
                            capture_output=True, text=True, timeout=30)
    if labels.returncode != 0 or not labels.stdout.strip():
        _die(f"{container} is not a running Supabase CLI container")
    foreign = _psql(container, (
        "select count(*) from auth.users where "
        f"(coalesce(email, '') <> '' and email !~ '{SYNTHETIC_EMAIL_SQL}') or "
        f"(coalesce(phone, '') <> '' and phone !~ '{SYNTHETIC_PHONE_SQL}')"))
    if foreign != "0":
        _die(f"{container} holds {foreign} non-synthetic account(s); privileged fixtures refused")
    _db_checked = True
    return container


def sql(query):
    """Privileged LOCAL fixture SQL, only after require_synthetic_db() passed."""
    container = require_synthetic_db() if not _db_checked else os.environ["BW_LOCAL_DB_CONTAINER"]
    return _psql(container, query)


if __name__ == "__main__":
    if "--privileged" in sys.argv:
        print("privileged fixture database:", require_synthetic_db(), "is synthetic")
    print("local acceptance environment: OK (loopback only, no production markers)")
