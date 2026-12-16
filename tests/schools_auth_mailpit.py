#!/usr/bin/env python3
"""Run against a disposable loopback Supabase Auth + Mailpit stack only."""
import html
import json
import os
import re
import time
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[1]
API = "http://127.0.0.1:54321"
MAIL = "http://127.0.0.1:54324"
ACCOUNT = "https://ahmiiraj123.github.io/Schools/account.html"
EMAIL = "school-ci-fixture@example.invalid"
P1 = "Local-Invite-Password-42!"
P2 = "Local-Recovery-Password-43!"

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None

OPENER = build_opener(NoRedirect())
def http(url, *, key=None, session=None, method="GET", body=None):
    parsed = urlsplit(url)
    assert parsed.scheme == "http" and parsed.hostname in ("127.0.0.1", "localhost") and parsed.port in (54321, 54324), "Nonlocal request blocked"
    headers = {"Content-Type": "application/json"}
    if key:
        headers["apikey"] = key
    if session:
        headers["Authorization"] = "Bearer " + session
    req = Request(url, data=None if body is None else json.dumps(body).encode(), method=method, headers=headers)
    try:
        with OPENER.open(req, timeout=10) as response:
            payload = response.read()
            return response.status, response.headers, json.loads(payload) if payload else None
    except HTTPError as e:
        return e.code, e.headers, None

def auth(path, *, method="GET", body=None, token=None, admin=False, ok=(200,)):
    pub = os.environ["SCHOOLS_LOCAL_ANON_KEY"]
    key = os.environ["SCHOOLS_LOCAL_SERVICE_KEY"] if admin else pub
    status, _, data = http(API+"/auth/v1/"+path, key=key, session=key if admin else token, method=method, body=body)
    assert status in ok, f"Unexpected {path.split('?')[0]} response: {status}"
    return data

def latest_after(previous):
    deadline = time.monotonic()+45
    while time.monotonic()<deadline:
        status, _, result=http(MAIL+"/api/v1/messages")
        assert status==200, f"Mailpit list failed: {status}"
        for row in result["messages"]:
            if row["ID"] not in previous and EMAIL in [e["Address"] for e in row["To"]]:
                status, _, message=http(MAIL+"/api/v1/message/"+row["ID"])
                assert status==200, "Mailpit message unavailable"
                return row["ID"], message
        time.sleep(.5)
    raise AssertionError("Mailpit did not capture the expected test email")

def callback(message, kind):
    links=re.findall(r'https?://[^\s<>"\']+',html.unescape((message.get("HTML") or "")+" "+(message.get("Text") or "")))
    existing=[v for v in links if urlsplit(v).path=="/auth/v1/verify"]
    assert existing, f"No local verification link in {kind} email"
    link=existing[0]
    assert parse_qs(urlsplit(link).query).get("type")==[kind], "Unexpected email action"
    assert parse_qs(urlsplit(link).query).get("redirect_to")==[ACCOUNT], "Wrong callback in email"
    status,headers,_=http(link)
    assert status in (302,303), f"Wrong HTTP status for {kind} redirect: {status}"
    loc=urlsplit(headers["Location"])
    assert loc._replace(query="",fragment="").geturl()==ACCOUNT and not loc.query, "Provider did not redirect to the fragment-only Schools callback"
    frag=parse_qs(loc.fragment)
    assert frag.get("type")==[kind] and len(frag.get("access_token",[]))==1, "Callback shape incompatible with Schools account page"
    access=frag["access_token"][0]
    assert re.fullmatch(r"[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}",access), "Callback bearer incompatible with Schools account page"
    expiry=frag.get("expires_at")
    assert not expiry or len(expiry)==1 and expiry[0].isdigit() and int(expiry[0])>time.time(), "Expired callback"
    return access

def main():
    src=(ROOT/"account.js").read_text()
    redirect=(ROOT/"account-redirect.js").read_text()
    assert re.search(r"const legacyCanonical=['\"]"+re.escape(ACCOUNT)+r"['\"]",src), "Canonical account callback changed"
    assert "recover?redirect_to='+encodeURIComponent(canonical)" in src and "kind==='invite'" in src and "type==='recovery'" in src and "q.has('access_token')" in src
    assert "kind==='invite'||kind==='recovery'" in redirect and "access_token" in redirect, "Legacy app redirect parity changed"
    query="?"+urlencode({"redirect_to":ACCOUNT})
    auth("invite"+query,method="POST",body={"email":EMAIL},admin=True,ok=(200,201))
    inv_id, invite=latest_after(set())
    bearer=callback(invite,"invite")
    uid=auth("user",token=bearer)["id"]
    auth("user",method="PUT",token=bearer,body={"password":P1})
    auth("logout?scope=global",method="POST",token=bearer,ok=(200,204))
    assert auth("token?grant_type=password",method="POST",body={"email":EMAIL,"password":P1})["user"]["id"]==uid
    time.sleep(1.2)
    auth("recover"+query,method="POST",body={"email":EMAIL})
    _, recovery=latest_after({inv_id})
    bearer=callback(recovery,"recovery")
    assert auth("user",token=bearer)["id"]==uid
    auth("user",method="PUT",token=bearer,body={"password":P2})
    auth("logout?scope=global",method="POST",token=bearer,ok=(200,204))
    auth("token?grant_type=password",method="POST",body={"email":EMAIL,"password":P1},ok=(400,))
    assert auth("token?grant_type=password",method="POST",body={"email":EMAIL,"password":P2})["user"]["id"]==uid
    print("Invite and recovery captured by Mailpit; canonical callback, identity, and password replacement passed.")

if __name__=="__main__":
    main()
