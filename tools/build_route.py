#!/usr/bin/env python3
"""
Construieste route.json (traseul Dej -> Jilava) din OSRM si calculeaza
routeKm pentru fiecare camera din cameras.json.

Rulare (din folderul App):
    python tools/build_route.py

Scrie:
    CameraAlert/Resources/route.json   - polilinia folosita de aplicatie
    tools/camere_pe_traseu.md          - tabelul cu routeKm si grupurile pe sensuri

Nu are nevoie de biblioteci externe (doar Python 3.9+).
"""
import json
import math
import os
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CAMERAS = os.path.join(ROOT, "cameras.json")  # acelasi fisier pe care il descarca aplicatia
ROUTE_OUT = os.path.join(ROOT, "CameraAlert", "Resources", "route.json")
TABLE_OUT = os.path.join(ROOT, "tools", "camere_pe_traseu.md")

OSRM = "https://router.project-osrm.org/route/v1/driving/"

# Puncte de trecere, in ordine (lat, lon). Toate sunt pe drumuri cu doua
# sensuri pe aceeasi cale sau in localitati, ca OSRM sa nu se agate de
# caldarea opusa a unei autostrazi.
WAYPOINTS = [
    ("Dej", 47.14266, 23.87598),
    # Jucu NU e punct de trecere: un punct langa drum face OSRM sa faca o bucla
    # (dus-intors) pana la el. DN1C trece oricum prin Jucu.
    # Centura Apahida-Valcele (DN1N / VOCE). Someseni NU e pus ca punct de
    # trecere: ar face un dus-intors pe Centura Cluj Nord-Est, iar o polilinie
    # care se suprapune pe ea insasi strica determinarea sensului.
    ("DN1 Valcele", 46.68860, 23.62850),
    ("Tureni (DN1)", 46.63960, 23.68490),
    ("DEx4", 46.60902, 23.68201),
    ("DN7 Boita", 45.63462, 24.26024),
    ("DN7 Seaca", 45.21336, 24.35894),
    ("Dedulesti (DN7)", 45.01487, 24.53947),
    ("Jilava (DN5)", 44.33609, 26.08103),
]

# Verificari pe geometrie
MUST_PASS = [  # (nume, lat, lon, toleranta_km)
    ("Dedulesti", 45.01487, 24.53947, 1.0),
    ("Ramnicu Valcea", 45.10317, 24.36472, 2.5),
    ("Pitesti (nod A1)", 44.8941, 24.8426, 1.5),
    ("Bolintin Deal", 44.45270, 25.82445, 3.0),
]
MUST_AVOID = [  # (nume, lat, lon, raza_km)
    ("Curtea de Arges", 45.1393, 24.6789, 6.0),
]
EXPECTED_REFS = ["DN1C", "DN1N", "DEx4", "A3", "A10", "A1", "DN7", "A1", "A0"]

GROUP_GAP_KM = 10.0
WARN_CAMERA_KM = 2.0
SIMPLIFY_M = 8.0


# ---------------------------------------------------------------- geometrie
R = 6371000.0


def to_xy(lat, lon, lat0):
    """Proiectie locala echirectangulara (metri)."""
    return (math.radians(lon) * R * math.cos(math.radians(lat0)), math.radians(lat) * R)


def haversine(a, b):
    la1, lo1 = map(math.radians, a)
    la2, lo2 = map(math.radians, b)
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * R * math.asin(math.sqrt(h))


def cumulative(points):
    cum = [0.0]
    for i in range(1, len(points)):
        cum.append(cum[-1] + haversine(points[i - 1], points[i]))
    return cum


def project(points, cum, p):
    """Intoarce (routeKm, distanta_m) pentru punctul p proiectat pe polilinie."""
    best = (float("inf"), 0.0)
    for i in range(len(points) - 1):
        a, b = points[i], points[i + 1]
        lat0 = (a[0] + b[0] + p[0]) / 3
        ax, ay = to_xy(*a, lat0)
        bx, by = to_xy(*b, lat0)
        px, py = to_xy(*p, lat0)
        dx, dy = bx - ax, by - ay
        L2 = dx * dx + dy * dy
        t = 0.0 if L2 == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / L2))
        qx, qy = ax + t * dx, ay + t * dy
        d = math.hypot(px - qx, py - qy)
        if d < best[0]:
            best = (d, cum[i] + t * (cum[i + 1] - cum[i]))
    return best[1] / 1000.0, best[0]


def simplify(points, tol_m):
    """Douglas-Peucker iterativ."""
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        s, e = stack.pop()
        a, b = points[s], points[e]
        lat0 = a[0]
        ax, ay = to_xy(*a, lat0)
        bx, by = to_xy(*b, lat0)
        dx, dy = bx - ax, by - ay
        L2 = dx * dx + dy * dy
        imax, dmax = -1, 0.0
        for i in range(s + 1, e):
            px, py = to_xy(*points[i], lat0)
            t = 0.0 if L2 == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / L2))
            d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
            if d > dmax:
                imax, dmax = i, d
        if dmax > tol_m:
            keep[imax] = True
            stack.append((s, imax))
            stack.append((imax, e))
    return [p for p, k in zip(points, keep) if k]


# ---------------------------------------------------------------- OSRM
def fetch_route():
    coords = ";".join(f"{lon},{lat}" for _, lat, lon in WAYPOINTS)
    url = f"{OSRM}{coords}?overview=full&geometries=geojson&steps=true"
    req = urllib.request.Request(url, headers={"User-Agent": "camera-alert-route-builder/1.0"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=90) as r:
                data = json.load(r)
            if data.get("code") == "Ok":
                return data["routes"][0]
            raise RuntimeError(data.get("message", data.get("code")))
        except Exception as e:  # noqa: BLE001
            print(f"  OSRM a esuat ({e}), reincerc...")
            time.sleep(3)
    sys.exit("EROARE: nu am putut lua traseul de la OSRM.")


def ref_sequence(route):
    seq = []
    for leg in route["legs"]:
        for s in leg["steps"]:
            ref = (s.get("ref") or "").split(";")[0].strip()
            if ref and s["distance"] > 1000 and (not seq or seq[-1] != ref):
                seq.append(ref)
    return seq


def is_subsequence(needle, hay):
    it = iter(hay)
    return all(any(x == y for y in it) for x in needle)


# ---------------------------------------------------------------- grupuri
def groups_for(cams, direction):
    sel = [c for c in cams if c["sens"] in (direction, "ambele")]
    sel.sort(key=lambda c: c["routeKm"], reverse=(direction == "spre_cluj"))
    groups = []
    for c in sel:
        if groups and abs(c["routeKm"] - groups[-1][-1]["routeKm"]) < GROUP_GAP_KM:
            groups[-1].append(c)
        else:
            groups.append([c])
    return groups


def main():
    print("Iau traseul de la OSRM...")
    route = fetch_route()
    pts = [(lat, lon) for lon, lat in route["geometry"]["coordinates"]]
    print(f"  {len(pts)} puncte, {route['distance'] / 1000:.1f} km")

    problems = []

    # 1. drumurile pe care trece
    refs = ref_sequence(route)
    print("  drumuri:", " -> ".join(refs))
    if not is_subsequence(EXPECTED_REFS, refs):
        problems.append(f"ordinea drumurilor nu e cea asteptata ({' -> '.join(EXPECTED_REFS)})")

    simp = simplify(pts, SIMPLIFY_M)
    cum = cumulative(simp)
    print(f"  simplificat la {len(simp)} puncte (toleranta {SIMPLIFY_M} m)")

    # 2. puncte obligatorii / interzise
    for name, lat, lon, tol in MUST_PASS:
        km, d = project(simp, cum, (lat, lon))
        status = "OK" if d / 1000 <= tol else "PROBLEMA"
        print(f"  trece pe la {name}: {d / 1000:.2f} km de traseu (km {km:.1f}) {status}")
        if status != "OK":
            problems.append(f"traseul nu trece pe la {name}")
    for name, lat, lon, rad in MUST_AVOID:
        _, d = project(simp, cum, (lat, lon))
        status = "OK" if d / 1000 > rad else "PROBLEMA"
        print(f"  ocoleste {name}: cel mai aproape {d / 1000:.1f} km {status}")
        if status != "OK":
            problems.append(f"traseul trece pe la {name}")

    # 3. suprapuneri / bucle (dus-intors): doua puncte la peste 100 m unul de altul
    #    pe traseu, dar la sub 25 m in linie dreapta, strica determinarea sensului.
    #    Se verifica pe geometria completa (nesimplificata).
    full_cum = cumulative(pts)
    overlaps = []
    for i in range(0, len(pts), 2):
        pi = pts[i]
        for j in range(i + 1, len(pts)):
            if full_cum[j] - full_cum[i] <= 100:
                continue
            if abs(pts[j][0] - pi[0]) > 0.0004 or abs(pts[j][1] - pi[1]) > 0.0006:
                continue
            if haversine(pi, pts[j]) < 25:
                overlaps.append((full_cum[i] / 1000, full_cum[j] / 1000))
                break
    merged = []
    for a_km, b_km in overlaps:
        if merged and a_km - merged[-1][1] < 0.5:
            merged[-1] = (merged[-1][0], max(merged[-1][1], b_km))
        else:
            merged.append((a_km, b_km))
    for a_km, b_km in merged:
        print(f"  ATENTIE: bucla pe traseu: km {a_km:.2f} se intoarce pe aceeasi cale pana la km {b_km:.2f}")
        problems.append(f"bucla (dus-intors) intre km {a_km:.2f} si km {b_km:.2f}")

    # 4. camerele
    with open(CAMERAS, encoding="utf-8") as f:
        camdata = json.load(f)
    cams = camdata["camere"]
    for c in cams:
        km, d = project(simp, cum, (c["lat"], c["lon"]))
        c["routeKm"] = round(km, 2)
        c["dist_m"] = round(d)
        if d > WARN_CAMERA_KM * 1000:
            msg = f"camera {c['id']} e la {d / 1000:.2f} km de traseu"
            print("  ATENTIE:", msg)
            problems.append(msg)

    order = sorted(cams, key=lambda c: c["routeKm"])
    if [c["id"] for c in order] != [c["id"] for c in cams]:
        print("  Nota: ordinea camerelor pe traseu difera de ordinea din cameras.json")

    # 5. scriere route.json
    out = {
        "versiune": 1,
        "generat": time.strftime("%Y-%m-%d"),
        "sursa": "OSRM router.project-osrm.org, overview=full, simplificat Douglas-Peucker 8 m",
        "puncte_trecere": [w[0] for w in WAYPOINTS],
        "lungime_km": round(cum[-1] / 1000, 2),
        "puncte": [[round(a, 5), round(b, 5)] for a, b in simp],
    }
    os.makedirs(os.path.dirname(ROUTE_OUT), exist_ok=True)
    with open(ROUTE_OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"  scris {ROUTE_OUT}")

    # 6. tabelul
    sens_txt = {"spre_bucuresti": "spre București", "spre_cluj": "spre Cluj", "ambele": "ambele"}
    lines = [
        "# Camerele pe traseu",
        "",
        f"Traseu OSRM Dej → Jilava: **{cum[-1] / 1000:.1f} km**, generat {out['generat']}.",
        f"Drumuri: {' → '.join(refs)}",
        "",
        "| # | Cameră | Sens | routeKm | Dist. față de traseu |",
        "|---|---|---|---:|---:|",
    ]
    for i, c in enumerate(order, 1):
        lines.append(f"| {i} | {c['nume']} | {sens_txt[c['sens']]} | {c['routeKm']:.1f} | {c['dist_m']} m |")
    for direction, title in (("spre_bucuresti", "Spre București (routeKm crește)"),
                             ("spre_cluj", "Spre Cluj (routeKm scade)")):
        lines += ["", f"## Grupuri {title}", ""]
        for gi, g in enumerate(groups_for(cams, direction), 1):
            first, last = g[0], g[-1]
            span = abs(last["routeKm"] - first["routeKm"])
            names = ", ".join(c["nume"] for c in g)
            sign = 1 if direction == "spre_bucuresti" else -1
            alert_at = first["routeKm"] - sign * 10
            after_at = last["routeKm"] + sign * 2.5
            lines.append(f"{gi}. **{len(g)} camer{'ă' if len(g) == 1 else 'e'}** ({span:.1f} km): {names}  ")
            lines.append(f"   alertă la km {alert_at:.1f}, mesaj după la km {after_at:.1f}")
    if problems:
        lines += ["", "## Probleme", ""] + [f"- {p}" for p in problems]
    with open(TABLE_OUT, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"  scris {TABLE_OUT}")

    if problems:
        print("\nPROBLEME:")
        for p in problems:
            print(" -", p)
        sys.exit(1)
    print("\nTotul e in regula.")


if __name__ == "__main__":
    main()
