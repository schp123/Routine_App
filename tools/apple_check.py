"""Prüft vor dem TestFlight-Upload, ob bei Apple alles angelegt ist, legt bei Bedarf die App-ID des Widgets an und ermittelt die Team-ID."""
import json, os, re, time, urllib.error, urllib.request
import jwt

BUNDLE = "de.egler.routine"


def note(level, text):
    print(f"::{level}::{text}")


def get(path, token):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def add_widget_id(token):
    body = json.dumps({"data": {"type": "bundleIds", "attributes": {"identifier": BUNDLE + ".widget", "name": "Routine Widget", "platform": "IOS"}}}).encode()
    req = urllib.request.Request("https://api.appstoreconnect.apple.com/v1/bundleIds", data=body, method="POST",
                                 headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        urllib.request.urlopen(req, timeout=30).close()
        note("notice", "App-ID für das Widget angelegt.")
    except urllib.error.HTTPError as e:
        note("warning", f"App-ID für das Widget ließ sich nicht anlegen ({e.code}).")


def main():
    out = {"enabled": "false", "team_id": ""}
    key_id, issuer, p8 = (os.environ.get(k, "").strip() for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8"))
    if not (key_id and issuer and p8):
        note("notice", "TestFlight ist noch nicht eingerichtet, es wird nur die IPA gebaut.")
        return out
    try:
        now = int(time.time())
        token = jwt.encode({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, p8, algorithm="ES256", headers={"kid": key_id})
    except Exception as e:
        note("error", f"ASC_KEY_P8 ist kein gültiger Schlüssel ({type(e).__name__}). Der ganze Inhalt der .p8-Datei muss hinein, mit BEGIN- und END-Zeile.")
        return out
    try:
        ids = get("/v1/bundleIds?limit=200", token)["data"]
        apps = get(f"/v1/apps?filter[bundleId]={BUNDLE}", token)["data"]
        mine = next((b for b in ids if b["attributes"]["identifier"] == BUNDLE), None)
        caps = [c["attributes"]["capabilityType"] for c in get(f"/v1/bundleIds/{mine['id']}/bundleIdCapabilities", token)["data"]] if mine else []
    except urllib.error.HTTPError as e:
        hint = {401: "Schlüssel-ID, Issuer-ID und .p8-Datei passen nicht zusammen.", 403: "Der Schlüssel hat zu wenig Rechte oder bei Apple ist eine Vereinbarung offen."}.get(e.code, "")
        note("error", f"Apple antwortet mit {e.code}. {hint}")
        return out

    if mine and not any(b["attributes"]["identifier"] == BUNDLE + ".widget" for b in ids):
        add_widget_id(token)

    team = os.environ.get("TEAM_ID", "").strip()
    if not team:
        # seedId ist bei heutigen App-IDs die Team-ID.
        seeds = {b["attributes"].get("seedId") for b in ([mine] if mine else ids)} - {None, ""}
        team = seeds.pop() if len(seeds) == 1 else ""
    team_ok = bool(re.fullmatch(r"[A-Z0-9]{10}", team))
    app = any(a["attributes"]["bundleId"] == BUNDLE for a in apps)
    note("notice", f"App-ID={bool(mine)} HealthKit={'HEALTHKIT' in caps} App={app} Team-ID={team_ok}")
    if mine and app and team_ok:
        out.update(enabled="true", team_id=team)
    return out


result = main()
with open(os.environ["GITHUB_OUTPUT"], "a") as f:
    for k, v in result.items():
        f.write(f"{k}={v}\n")
