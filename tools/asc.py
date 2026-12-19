#!/usr/bin/env python3
"""Minimal App Store Connect API client.

Lives in the repo rather than a scratch directory so it survives between
sessions — it is the only way builds reach TestFlight without opening Xcode.
No third-party deps: openssl signs the ES256 JWT and the DER signature is
unpacked to the raw r||s pair with the standard library.

  python3 tools/asc.py GET "/v1/apps"
  python3 tools/asc.py POST "/v1/betaGroups/<id>/relationships/builds" '{"data":[...]}'
"""
import base64
import json
import os
import subprocess
import sys
import time
import urllib.request

# Credentials come from the environment (see tools/release.sh: ~/.appstoreconnect/cue.env), never the repo.
KEY_ID = os.environ.get("ASC_KEY_ID", "")
ISSUER_ID = os.environ.get("ASC_ISSUER_ID", "")
if not KEY_ID or not ISSUER_ID:
    sys.exit("Set ASC_KEY_ID and ASC_ISSUER_ID (e.g. `source ~/.appstoreconnect/cue.env`).")
KEY_PATH = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{KEY_ID}.p8")
BASE = "https://api.appstoreconnect.apple.com"


def b64url(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def der_to_raw(der: bytes) -> bytes:
    """SEQUENCE { INTEGER r, INTEGER s } -> r||s, each left-padded to 32 bytes."""
    assert der[0] == 0x30, "not a DER sequence"
    i = 2 if der[1] < 0x80 else 3 + (der[1] & 0x7F) - 1

    def read_int(pos):
        assert der[pos] == 0x02, "expected INTEGER"
        length = der[pos + 1]
        val = der[pos + 2: pos + 2 + length]
        return val.lstrip(b"\x00").rjust(32, b"\x00"), pos + 2 + length

    r, i = read_int(i)
    s, _ = read_int(i)
    return r + s


def token() -> str:
    header = {"alg": "ES256", "kid": KEY_ID, "typ": "JWT"}
    now = int(time.time())
    payload = {"iss": ISSUER_ID, "iat": now, "exp": now + 900,
               "aud": "appstoreconnect-v1"}
    signing_input = ".".join(
        b64url(json.dumps(part, separators=(",", ":")).encode())
        for part in (header, payload)
    )
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", KEY_PATH],
                         input=signing_input.encode(), capture_output=True,
                         check=True).stdout
    return f"{signing_input}.{b64url(der_to_raw(der))}"


def _call(method: str, path: str, body=None):
    url = path if path.startswith("http") else BASE + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {token()}")
    if data:
        req.add_header("Content-Type", "application/json")
    for attempt in range(4):   # Apple's API sometimes never answers: time out and retry
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError:
            raise
        except (TimeoutError, urllib.error.URLError) as e:
            if attempt == 3:
                print(f"no answer from App Store Connect on {method} {path}: {e}", file=sys.stderr)
                return None
            time.sleep(3)


def call(method: str, path: str, body=None):
    try:
        return _call(method, path, body)
    except urllib.error.HTTPError as e:
        detail = e.read().decode()
        try:
            errs = json.loads(detail).get("errors", [])
            msg = "; ".join(f"{x.get('title')}: {x.get('detail')}" for x in errs)
        except Exception:
            msg = detail[:400]
        print(f"HTTP {e.code} on {method} {path}\n  {msg}", file=sys.stderr)
        return None


if __name__ == "__main__":
    method = sys.argv[1].upper() if len(sys.argv) > 2 else "GET"
    path = sys.argv[2] if len(sys.argv) > 2 else sys.argv[1]
    body = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    out = call(method, path, body)
    if out is None:
        sys.exit(1)
    print(json.dumps(out, indent=2))
