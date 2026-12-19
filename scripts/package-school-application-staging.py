#!/usr/bin/env python3
"""Package only the applicant portal for a separate synthetic staging origin."""
import json
import os
from pathlib import Path
import re
import shutil

env = os.environ
edge = env.get('SCHOOLS_APPLICATION_STAGING_SUPABASE_URL', '')
key = env.get('SCHOOLS_APPLICATION_STAGING_PUBLISHABLE_KEY', '')
site = env.get('SCHOOLS_APPLICATION_STAGING_TURNSTILE_SITE_KEY', '')
if (not re.fullmatch(r'https://[a-z0-9]+\.supabase\.co', edge)
        or edge == 'https://rjtqpzdybheyvbobelml.supabase.co'
        or not re.fullmatch(r'sb_publishable_[A-Za-z0-9_-]+', key)
        or not re.fullmatch(r'[A-Za-z0-9_-]{3,150}', site)):
    raise SystemExit('Provide explicit non-production applicant portal browser configuration.')
root = Path(__file__).resolve().parents[1]
dist = Path('school-applicant-staging-dist')
dist.mkdir(exist_ok=False)
for name in ('application-status.html', 'school-application-portal.css', 'school-application-portal.mjs',
             'school-verified-admissions.css', 'school-verified-admissions.mjs', 'school-job-verified-details.mjs'):
    shutil.copyfile(root / name, dist / name)
(dist / 'application-portal-config.js').write_text('window.SCHOOLS_APPLICATION_PILOT='+json.dumps({
    'url': edge, 'key': key, 'applicationPortalSiteKey': site,
})+';\n', encoding='utf-8')
(dist / '_headers').write_text('/*\n  Cache-Control: no-store\n  Referrer-Policy: no-referrer\n'
    '  X-Robots-Tag: noindex, nofollow\n  X-Content-Type-Options: nosniff\n'
    "  Content-Security-Policy: default-src 'none'; script-src 'self' https://challenges.cloudflare.com; "
    "style-src 'self'; img-src 'self' data:; frame-src https://challenges.cloudflare.com; "
    "connect-src "+edge+"; base-uri 'none'; form-action 'self'; frame-ancestors 'none'\n", encoding='utf-8')
print('Packaged the isolated staging portal only.')
