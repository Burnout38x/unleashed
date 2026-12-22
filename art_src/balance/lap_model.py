"""Python twin of games/unleashed/balance/balance_model.gd's lap model, for fast iteration.
Point mass over the Saltline centre line: corner speed from the autopilot's planning grip,
forward pass with the car's drive curve, backward pass with its planning brake."""
import json, math, sys, os
HERE = os.path.dirname(os.path.abspath(__file__))
G = os.path.join(HERE, '..', '..', 'games', 'unleashed')

def curvature(track):
    pts = [(p[0], p[2]) for p in track['centre']]
    n = len(pts)
    seg = track['length_m'] / n
    k = []
    for i in range(n):
        a = pts[(i - 3) % n]; b = pts[i]; c = pts[(i + 3) % n]
        h1 = math.atan2(b[1] - a[1], b[0] - a[0]); h2 = math.atan2(c[1] - b[1], c[0] - b[0])
        d = (h2 - h1 + math.pi) % (2 * math.pi) - math.pi
        k.append(abs(d) / (3 * seg))
    # smooth
    sm = [sum(k[(i + j) % n] for j in range(-2, 3)) / 5 for i in range(n)]
    return sm, seg

def lap(car, k, seg, p):
    top = car['top_kmh'] / 3.6
    grip = car['grip']
    lat = p['lat_per_grip'] * grip
    br = p['brake_plan'] * car['brake'] / 18.0
    acc = car['launch']
    n = len(k)
    vmax = [min(top, math.sqrt(lat / max(x, 1e-6))) for x in k]
    v = vmax[:]
    for _ in range(2):
        for i in range(n):  # forward
            j = (i + 1) % n
            a = acc * (1 - (v[i] / top) ** 2)
            v[j] = min(v[j], math.sqrt(v[i] ** 2 + 2 * a * seg))
        for i in range(n - 1, -1, -1):  # backward
            j = (i - 1) % n
            v[j] = min(v[j], math.sqrt(v[i] ** 2 + 2 * br * seg))
    return sum(seg / max(0.5 * (v[i] + v[(i + 1) % n]), 1) for i in range(n))

if __name__ == '__main__':
    tr = json.load(open(os.path.join(G, 'tracks/saltline/track.json')))
    k, seg = curvature(tr)
    cars = json.load(open(os.path.join(G, 'roster/cars.json')))['cars']
    p = {'lat_per_grip': 13.0 / 1.5, 'brake_plan': 13.0}
    base = None
    for c in cars:
        t = lap(c['stats'], k, seg, p)
        base = base or t
        print('%-9s %-9s %7.2f s %6.2f%%' % (c['id'], c['level'], t, 100 * t / base))
