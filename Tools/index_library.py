"""Adds what an app needs to trust and offer each library file: fingerprint, length, genre and licence. Run after make_library.py or after changing a file.
Usage: python3 Tools/index_library.py [--check]"""
import hashlib, json, os, subprocess, sys
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "library")
sha = lambda p: hashlib.sha256(open(p, "rb").read()).hexdigest()
OWNED = {"kind": "owned", "rights": {"composition": True, "master": True, "sync": True, "performers": True}, "uses": ["post", "ads", "template"], "territories": ["*"], "holder": "Swift Labs"}
GENRE = {"Energy": "Electronic", "Chill": "Lo-fi", "Festive": "Sri Lankan", "Cinematic": "Cinematic", "Business": "Upbeat"}
f = os.path.join(R, "index.json"); i = json.load(open(f, encoding="utf8")); was = json.dumps(i, sort_keys=True)
for m in i["music"]:
    p = os.path.join(R, "music", m["id"] + ".m4a"); h = sha(p)
    if m.get("sha256") != h:
        m["sha256"] = h
        try: m["seconds"] = round(float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", p], capture_output=True, text=True).stdout), 1)
        except (ValueError, FileNotFoundError): pass
    m.setdefault("genre", GENRE.get(m["mood"], "Instrumental")); m.setdefault("artist", "Swift Labs"); m.setdefault("vocals", False)
    m.setdefault("license", OWNED)       # only right for tracks made by make_library.py; anything else must have its own licence written in by hand
    l = m["license"]; assert set(l["rights"]) == {"composition", "master", "sync", "performers"}, m["id"]
    if l["kind"] != "owned": assert l.get("holder") and (l.get("ends") or l["kind"] == "commissioned"), f'{m["id"]}: a licence needs a holder and an end'
for t in i["templates"]:
    p = os.path.join(R, "templates", t["id"] + ".swiftcut"); h = sha(p)
    if t.get("sha256") != h: t["version"] = t.get("version", 0) + 1 if t.get("sha256") else 1; t["sha256"] = h
if "--check" in sys.argv:
    if json.dumps(i, sort_keys=True) != was: sys.exit("library/index.json doesn't match its files. Run Tools/index_library.py")
    print(f'{len(i["music"])} tracks and {len(i["templates"])} templates match their fingerprints')
else: json.dump(i, open(f, "w", encoding="utf8"), ensure_ascii=False, indent=1)
