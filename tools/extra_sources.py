"""표준데이터에 없는 곳 보태기: 한국도로공사 구간단속(이정만 있음), 시도경찰청 이동식 단속함 (tools/data/README.md)

이동식 단속함은 늘 단속하는 것이 아니므로 자료에 '이동식' 표시를 달고, 앱 카드에도 이동식이라고 적음.
"""
import csv
import os
import re
import osmium
import milepost as M

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'data')
SECTIONS, JUNCTIONS = 'ex_sections_20260801.csv', 'ex_junctions_20260730.csv'
MOBILE = ['mobile_chungbuk_20250121.csv', 'mobile_jeju_20250110.csv']
NEAR = 1500.0         # 시점과 종점이 둘 다 이 안이면 같은 구간 (두 자료의 이정이 1km쯤 다른 곳도 있음)
JOIN = 800.0          # 한쪽만 맞을 때 같은 시점(종점)으로 볼 거리


def rows(name):
    with open(os.path.join(DATA, name), encoding='utf-8-sig', newline='') as f:
        return list(csv.DictReader(f))


class _Net(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.ways, self.jn = [], []

    def node(self, n):
        if n.tags.get('highway') == 'motorway_junction' and n.tags.get('name') and n.location.valid():
            self.jn.append((n.tags.get('name'), (n.location.lat, n.location.lon)))

    def way(self, w):
        t = w.tags
        if t.get('highway') == 'motorway' and t.get('oneway') != 'no':
            self.ways.append(('motorway', t.get('name', ''), t.get('ref', ''), t.get('maxspeed', ''),
                              [(n.ref, n.location.lat, n.location.lon) for n in w.nodes if n.location.valid()]))


def mileposts(cams, ways, junctions):
    pts = []
    for c in cams:
        km = M.km_in_text(c.get('place')) if c.get('hw') else None
        if km is None:
            continue
        refs = {c['no']} if c.get('no') else set()
        refs |= {v for n, v in M.REF.items() if n.rstrip('선') and n.rstrip('선') in (c.get('road') or '')}
        pts += [(r, km, c['p']) for r in refs]
    ics = []
    for r in rows(JUNCTIONS):
        try:
            ics.append((r['구분(633개)'], r['교차로명'], float(r['위치(km)'])))
        except ValueError:
            pass
    return M.Mileposts(ways, junctions, ics, pts)


def load(pbf, cams):
    h = _Net()
    h.apply_file(pbf, locations=True, idx='flex_mem')
    return mileposts(cams, h.ways, h.jn)


def add_sections(cams, mp, dist):
    """도로공사 구간단속 중 표준데이터에 없는 것 보태기 (pair_sections 뒤에 부름) → 보탠 개수들"""
    starts = [c for c in cams if c['sec'] == 2]
    ends = [c for c in cams if c['sec'] == 4]
    n = dict(있음=0, 종점이어줌=0, 새로=0, 못찾음=0)
    for r in rows(SECTIONS):
        ref, a, z = M.refof(r['노선']), float(r['시점']), float(r['종점'])
        L = abs(z - a) * 1000
        f, g = _pick(r, mp, ref, a, z, L, starts, ends, dist) if ref else (None, None)
        if f and _backward(r, mp, f, g, L, dist):
            # 시점·종점이 이정 작은 쪽부터 적힌 줄(호남지선 논산방향 39→45.1 등): 가는 쪽에 맞게 뒤집음
            r = dict(r, 시점=r['종점'], 종점=r['시점'], 시점인근시설물=r['종점인근시설물'], 종점인근시설물=r['시점인근시설물'])
            a, z = z, a
            f, g = _pick(r, mp, ref, a, z, L, starts, ends, dist)
            print('  도로공사 구간 방향 뒤집음', *r.values())
        if not f:
            n['못찾음'] += 1
            print('  도로공사 구간 못 찾음', *r.values())
            continue
        near = sorted((s for s in starts if s['hw'] and dist(s['p'], f[0]) < NEAR), key=lambda s: dist(s['p'], f[0]))
        near_e = sorted((e for e in ends if e['hw'] and dist(e['p'], g[0]) < JOIN), key=lambda e: dist(e['p'], g[0]))
        what = f"{r['노선']} {r['방향']} {r['시점']}→{r['종점']}km"
        hit = next((s for s in near for e in s.get('end_cands') or [] if dist(e['p'], g[0]) < NEAR), None)
        if hit:
            # 도로공사 목록이 확인해 준 종점을 첫 후보로
            k = next(i for i, e in enumerate(hit['end_cands']) if dist(e['p'], g[0]) < NEAR)
            for key in ('end_cands', 'end_wants'):
                hit[key].insert(0, hit[key].pop(k))
            hit['end_cam'], hit['ex'] = hit['end_cands'][0], True
            n['있음'] += 1
            continue
        # 시점 자리와 길이가 같으면 같은 구간 (표준데이터의 종점 좌표가 틀린 곳: 이 종점을 다음 후보로 둠)
        same = next((s for s in near if s.get('sure') and abs(s['end_wants'][0] - L) < max(700, 0.15 * L)), None)
        if same:
            e = next((e for e in near_e if e['lim'] == same['lim']), None)
            if e is None:
                e = _cam(g[0], same['lim'], 4, L, what + ' 종점')
                cams.append(e)
            same['end_cands'].insert(1, e)
            same['end_wants'].insert(1, L)
            same['ex'] = True
            n['있음'] += 1
            continue
        lim = f[2] or (near[0]['lim'] if near else 0) or min(((dist(c['p'], f[0]), c['lim']) for c in cams if c['hw']), default=(0, 100))[1]
        # 가까운 시점이 있는데 종점이 없거나, 길이가 확인 안 된 엉뚱한 종점과 짝지어져 있으면 이 종점으로 바꿈
        s = next((s for s in near if dist(s['p'], f[0]) < JOIN and not s.get('ex') and not s.get('sure')), None)
        if s:
            n['종점이어줌'] += 1
        else:
            s = _cam(f[0], lim, 2, L, what + ' 시점')
            cams.append(s)
            n['새로'] += 1
        e = next((e for e in near_e if e['lim'] == s['lim']), None)
        if e is None:
            e = _cam(g[0], s['lim'], 4, L, what + ' 종점')
            cams.append(e)
        s.update(end_cands=[e], end_wants=[L], end_cam=e, end_raw=e['p'], L=L, L0=L, ex=True)
    return n


def _pick(r, mp, ref, a, z, L, starts, ends, dist):
    """이정이 가리키는 시점·종점 후보 중 맞는 짝: 표준데이터의 시점·종점과 겹치거나, 적힌 나들목이 가까이 있어야 함"""
    A, Z = mp.place(r['시점인근시설물']), mp.place(r['종점인근시설물'])
    best = None
    for f in mp.find(ref, a, z > a):
        for g in mp.find(ref, z, z > a):
            if g[4] is not f[4] or not 0.9 * L - 500 <= g[5] - f[5] <= 1.1 * L + 500:
                continue
            known = any(dist(s['p'], f[0]) < NEAR for s in starts) and any(dist(e['p'], g[0]) < NEAR for e in ends)
            named = any(dist(p, f[0]) < 7000 for p in A) or any(dist(p, g[0]) < 7000 for p in Z)
            if (known or named) and (best is None or (named, known, -f[3] - g[3]) > best[0]):
                best = ((named, known, -f[3] - g[3]), f, g)
    return best[1:] if best else (None, None)


def _backward(r, mp, f, g, L, dist):
    """'방향'에 적힌 도시가 종점보다 시점 쪽에 있으면 True (그 도시의 나들목을 아는 때만)"""
    P = mp.place(r['방향'])
    return bool(P) and min(dist(p, g[0]) for p in P) > min(dist(p, f[0]) for p in P) + 0.4 * L


def _cam(p, lim, sec, L, place, hw=True, **kw):
    return dict(ids=set(), p=p, lim=lim, hw=hw, sec=sec, zone='', L=L, Ls={L} if L else set(), road='', end=None, place=place, **kw)


def dms(x):
    """'36.4539' = 36도 45분 39초로 적힌 값 (충북 목록 일부) → 도, 그렇게 읽을 수 없으면 None"""
    a, b = ('%.4f' % float(x)).split('.')
    m, s = int(b[:2]), int(b[2:])
    return int(a) + m / 60 + s / 3600 if m < 60 and s < 60 else None


def mobile(cams, mp, dist):
    """이동식 단속함 → 카메라 목록 (제한속도 0 = 도로를 맞춘 뒤 정함). 같은 자리에 고정식이 있으면 뺌"""
    out, count = [], {}
    for name in MOBILE:
        for r in rows(name):
            place = r['설치장소']
            if r.get('부스 유무', '부스') != '부스':
                how = '단속함 없음'
            else:
                p, how = _place(r, place, mp, dist)
                if p and any(c['sec'] == 0 and dist(c['p'], p) < 100 for c in cams):
                    how = '고정식과 같은 자리'
                elif p and any(dist(c['p'], p) < 100 for c in out):
                    how = '겹침'
                elif p:
                    hw = '이정' in how or '고속도로' in how
                    c = _cam(p, int(float(r.get('제한속도') or 0)), 0, 0.0, place, hw=hw, mobile=True)
                    out.append(c)
            count[how] = count.get(how, 0) + 1
    return out, count


def _place(r, place, mp, dist):
    deg = (float(r['위도']), float(r['경도']))
    m = re.match(r'\s*(\S+?선?)\s*(\d+(?:\.\d+)?)\s*k?\s*\(', place)
    ref = M.refof(m[1] if m[1].endswith('선') else m[1] + '선') if m and '지구대' in r.get('경찰서', '') else None
    if not ref:
        return deg, '좌표'
    f = mp.find(ref, float(m[2]), True) or mp.find(ref, float(m[2]), False)
    f = f and f[0]
    alt = (dms(r['위도']), dms(r['경도']))
    if f:
        tol = 300 + f[3]
        if dist(deg, f[0]) <= tol:
            return deg, '고속도로 좌표(이정과 맞음)'
        if None not in alt and dist(alt, f[0]) <= tol:
            return alt, '고속도로 좌표(도·분·초)'
        if f[3] <= 600:
            return f[0], '이정으로 찾음(좌표가 틀림)'
    if any(c.project(deg, 60) for c in mp.ch.get(ref, ())):
        return deg, '고속도로 좌표(이정 확인 못 함)'
    return None, '위치 모름'
