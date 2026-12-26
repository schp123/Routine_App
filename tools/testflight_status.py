"""Liest den TestFlight-Stand. Gibt nur Status und Anzahlen aus, keine Namen oder E-Mail-Adressen."""
import json, os, time, urllib.error, urllib.request
import jwt

env = {k: os.environ[k].strip() for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8")}
now = int(time.time())
token = jwt.encode({"iss": env["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, env["ASC_KEY_P8"], algorithm="ES256", headers={"kid": env["ASC_KEY_ID"]})


def get(path):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, headers={"Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        print(f"::warning::{path.split('?')[0].split('/')[-1]}: Apple antwortet mit {e.code}")
        return {"data": []}


app = next(a for a in get("/v1/apps?filter[bundleId]=de.egler.routine")["data"] if a["attributes"]["bundleId"] == "de.egler.routine")
builds = get(f"/v1/builds?filter[app]={app['id']}&include=buildBetaDetail&limit=5&sort=-uploadedDate")
detail = {i["id"]: i["attributes"] for i in builds.get("included", [])}
print(f"::notice::Builds: {len(builds['data'])}")
for b in builds["data"]:
    a = b["attributes"]
    ref = ((b.get("relationships", {}).get("buildBetaDetail") or {}).get("data") or {}).get("id")
    print(f"::notice::Build {a['version']}: Verarbeitung={a['processingState']} intern={detail.get(ref, {}).get('internalBuildState')} abgelaufen={a['expired']} Verschluesselung={a.get('usesNonExemptEncryption')}")
groups = get(f"/v1/apps/{app['id']}/betaGroups")["data"]
print(f"::notice::Gruppen: {len(groups)}")
for n, g in enumerate(groups, 1):
    a = g["attributes"]
    testers = get(f"/v1/betaGroups/{g['id']}/betaTesters?limit=200")["data"]
    print(f"::notice::Gruppe {n}: intern={a['isInternalGroup']} alleBuilds={a.get('hasAccessToAllBuilds')} Tester={[t['attributes'].get('state') for t in testers]}")
