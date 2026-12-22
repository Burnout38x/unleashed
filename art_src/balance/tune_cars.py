"""Searches in-band stats for each wheeled car so its modelled benchmark lands on a wanted % of Blade,
changing as little as it can and keeping each car's signature axis at the top of its level."""
import json, itertools
from lap_model import *
tr = json.load(open(os.path.join(G, 'tracks/saltline/track.json')))
k, seg = curvature(tr)
P = {'lat_per_grip': 13 / 1.5, 'brake_plan': 13.0}
L = json.load(open(os.path.join(G, 'roster/levels.json')))['levels']
cars = {c['id']: c for c in json.load(open(os.path.join(G, 'roster/cars.json')))['cars']}
ref = lap(cars['blade']['stats'], k, seg, P)
def pct(s): return 100 * lap(s, k, seg, P) / ref
def rng(a, b, st): 
    n = int(round((b - a) / st)); return [round(a + i * st, 3) for i in range(n + 1)]
import sys
plan = json.loads(sys.argv[1])  # {id: {"want": pct, "fix": {stat: value}}}
for cid, spec in plan.items():
    c = cars[cid]; lv = L[c['level']]; s0 = c['stats']
    hov = c['drive_type'] == 'hover'
    gs = 0.77 if hov else 1.0; bs = 0.8333 if hov else 1.0
    opts = {'top_kmh': rng(lv['top_kmh'][0], lv['top_kmh'][1], 1), 'launch': rng(lv['launch'][0], lv['launch'][1], 0.1),
            'grip': rng(lv['grip'][0] * gs, lv['grip'][1] * gs, 0.01), 'brake': rng(lv['brake'][0] * bs, lv['brake'][1] * bs, 0.1)}
    opts['grip'] = [g for g in opts['grip'] if lv['grip'][0]*gs - 1e-6 <= g <= lv['grip'][1]*gs + 1e-6]
    opts['brake'] = [b for b in opts['brake'] if lv['brake'][0]*bs - 1e-6 <= b <= lv['brake'][1]*bs + 1e-6]
    for f, v in spec.get('fix', {}).items(): opts[f] = [v]
    best = None
    # local search around current values: try each stat within a window
    cand = {a: [v for v in opts[a] if abs(v - s0[a]) <= {'top_kmh': 14, 'launch': 1.0, 'grip': 0.12, 'brake': 1.2}[a] + 1e-9] or opts[a] for a in opts}
    for t in cand['top_kmh'][::1]:
        for la in cand['launch']:
            for g in cand['grip']:
                for b in cand['brake']:
                    st = {'top_kmh': t, 'launch': la, 'grip': g, 'brake': b}
                    pp = pct(st)
                    if abs(pp - spec['want']) > 0.12: continue
                    cost = abs(t - s0['top_kmh']) / 14 + abs(la - s0['launch']) / 1.0 + abs(g - s0['grip']) / 0.1 + abs(b - s0['brake']) / 1.0
                    if best is None or cost < best[0]: best = (cost, st, pp)
    print(cid, s0, '->', best)
