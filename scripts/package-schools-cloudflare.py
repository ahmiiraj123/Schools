from pathlib import Path
import base64, hashlib, json, os, re, shutil, subprocess, sys

out=Path('cloudflare-dist')
out.mkdir(exist_ok=False)
tracked=subprocess.check_output(['git','ls-files','-z']).decode().rstrip('\0').split('\0')
allow={'_redirects','school-public-site.html','school-public-site.css','dawn-science-school-about.html','dawn-science-school-branches.html','dawn-science-school-admissions.html','dawn-science-school-jobs.html','dawn-science-school-contact.html','dawn-science-school.html','dawn-science-school.css','dawn-science-school.mjs','index.html','app.html','account.html','verify-result.html','school-result-verifier.css','application-status.html','school-application-portal.css','account.js','account-redirect.js','school-config.js','pwa.js','sw.js','workspace.js','tab-session.js','workspace.css','manifest.webmanifest','platform-admin.mjs'}
publish=[p for p in tracked if p in allow or re.fullmatch(r'school-[a-z0-9-]+\.mjs',p) or re.fullmatch(r'icons/schools-[0-9]+\.png',p)]
pending=list(publish)
while pending:
    p=pending.pop()
    if not p.endswith(('.js','.mjs')):
        continue
    for asset in re.findall(r"""['"]\./([a-zA-Z0-9_.-]+\.(?:js|mjs|css))(?:\?[^'"]*)?['"]""",Path(p).read_text(encoding='utf-8')):
        if asset in tracked and asset not in publish:
            publish.append(asset)
            pending.append(asset)
if not allow.issubset(publish) or not {'icons/schools-192.png','icons/schools-512.png'}.issubset(publish):
    sys.exit('Missing public web assets')
hashes=[]
for p in publish:
    source=Path(p)
    if source.is_symlink(): sys.exit('Unexpected symlink')
    target=out / p
    target.parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(source,target)
    if p.endswith('.html'):
        for inline in re.findall(r'<script(?:\s[^>]*)?>([\s\S]*?)</script>',source.read_text(encoding='utf-8'),re.I):
            if inline.strip():
                hashes.append("'sha256-"+base64.b64encode(hashlib.sha256(inline.encode()).digest()).decode()+"'")
csp="default-src 'none'; script-src 'self' "+' '.join(sorted(set(hashes)))+"; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self'; connect-src https://rjtqpzdybheyvbobelml.supabase.co; worker-src 'self'; manifest-src 'self'; base-uri 'none'; frame-ancestors 'none'; object-src 'none'; form-action 'self'"
(out/'_headers').write_text("/*\n  Content-Security-Policy: "+csp+"\n  Cache-Control: no-store\n  Referrer-Policy: no-referrer\n  X-Content-Type-Options: nosniff\n  X-Frame-Options: DENY\n  Cross-Origin-Opener-Policy: same-origin\n  X-Robots-Tag: noindex, nofollow\n",encoding='utf-8')
# Permit the challenge widget only on the public school website. Cloudflare
# applies matching rules in order, so replace rather than merge the default CSP.
turnstile='https://challenges.cloudflare.com'
public_csp=csp.replace("script-src 'self'", "script-src 'self' "+turnstile).replace("worker-src 'self'", "frame-src "+turnstile+"; worker-src 'self'")
with (out/'_headers').open('a',encoding='utf-8') as f:
    for path in ('/dawn-science-school-admissions','/dawn-science-school-admissions.html','/dawn-science-school-jobs','/dawn-science-school-jobs.html','/application-status','/application-status.html'):
        f.write("\n"+path+"\n  ! Content-Security-Policy\n  Content-Security-Policy: "+public_csp+"\n")
origin=os.environ.get('SCHOOLS_SESSION_ORIGIN','')
if origin:
    if not re.fullmatch(r'https://[a-z0-9][a-z0-9-]{1,62}\.pages\.dev',origin):
        sys.exit('Expected the exact, dedicated Schools Pages hostname')
    with (out/'school-config.js').open('a',encoding='utf-8') as f:
        f.write("\nwindow.SCHOOLS_PILOT.sessionOrigin = "+json.dumps(origin)+";\n")
invite_ready=(origin=='https://schools-workspace-live.pages.dev' and os.environ.get('SCHOOLS_FIRST_OWNER_INVITES_READY')=='true')
if invite_ready:
    with (out/'school-config.js').open('a',encoding='utf-8') as f:
        f.write("\nwindow.SCHOOLS_PILOT.firstOwnerInvitesReady = true;\n")
if invite_ready:
    with (out/'school-config.js').open('a',encoding='utf-8') as f:
        f.write("\nwindow.SCHOOLS_PILOT.onboardingInvitesReady = true;\n")
application_site_key=os.environ.get('SCHOOLS_TRACKED_APPLICATIONS_SITE_KEY','')
if origin=='https://schools-workspace-live.pages.dev' and os.environ.get('SCHOOLS_TRACKED_APPLICATIONS_UI_READY')=='true':
    if not re.fullmatch(r'[a-zA-Z0-9_-]{12,100}',application_site_key):
        sys.exit('Missing application portal Turnstile site key')
    with (out/'school-config.js').open('a',encoding='utf-8') as f:
        f.write("\nwindow.SCHOOLS_PILOT.applicationPortalSiteKey = "+json.dumps(application_site_key)+";\n")
print('Packaged only these web assets:',*sorted(publish),sep='\n')
