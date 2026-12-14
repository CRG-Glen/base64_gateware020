#!/usr/bin/env python3
"""Study phase 2: read nextpnr's report.json of every run under the given
folder. Prints Fmax, the utilisation, and the critical path with its logic
and routing split, its start and end cells and where the time goes by
block (the u_core.u_<block> prefix of each cell on the path)."""
import glob, json, os, re, sys

def block(name):
    m = re.match(r'u_core\.(u_\w+?)\.', name)
    if m: return m.group(1)
    return 'core' if name.startswith('u_core.') else 'wrap' if not name.startswith('$') else '?'

def main(out):
    rows = []
    for rp in sorted(glob.glob(os.path.join(out, 'f*_s*', 'report.json'))):
        r = json.load(open(rp))
        fm = list(r['fmax'].values())[0]
        cp = [p for p in r['critical_paths'] if p['from'] == p['to']]
        path = max(cp, key=lambda p: sum(s['delay'] for s in p['path']))['path']
        logic = sum(s['delay'] for s in path if s['type'] != 'routing')
        route = sum(s['delay'] for s in path if s['type'] == 'routing')
        src, dst = path[0]['from']['cell'], path[-1]['to']['cell']
        hops = [s['to']['cell'] for s in path if s['type'] == 'routing']
        u = r['utilization']
        rows.append((os.path.basename(os.path.dirname(rp)), fm['achieved'], logic, route,
                     len([s for s in path if s['type'] == 'logic']), src, dst, hops, u))
    print('%-14s %7s %7s %6s %6s %4s  %s' % ('run', 'Fmax', 'path ns', 'logic', 'route', 'lvls', 'from -> to'))
    for n, f, l, rt, lv, src, dst, hops, u in rows:
        print('%-14s %7.2f %7.2f %6.2f %6.2f %4d  %s -> %s' % (n, f, l + rt, l, rt, lv, src, dst))
        print('%14s   through: %s' % ('', ' '.join(block(h) for h in hops)))
    if rows:
        u = rows[0][8]
        print('utilisation:', ', '.join('%s %d/%d' % (k, v['used'], v['available'])
              for k, v in u.items() if v['used']))

main(sys.argv[1] if len(sys.argv) > 1 else 'build/study_core')
