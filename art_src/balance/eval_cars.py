"""Prints the modelled benchmark % of Blade for candidate stats: python3 eval_cars.py '{"id": [top, launch, grip, brake], ...}'"""
import json, sys
from lap_model import *
tr = json.load(open(os.path.join(G, 'tracks/saltline/track.json'))); k, seg = curvature(tr)
P = {'lat_per_grip': 13 / 1.5, 'brake_plan': 13.0}
ref = lap({'top_kmh': 216, 'launch': 12.0, 'grip': 1.5, 'brake': 17.5}, k, seg, P)
for cid, v in json.loads(sys.argv[1]).items():
    s = dict(zip(['top_kmh', 'launch', 'grip', 'brake'], v))
    print('%-9s %s %.2f' % (cid, v, 100 * lap(s, k, seg, P) / ref))
