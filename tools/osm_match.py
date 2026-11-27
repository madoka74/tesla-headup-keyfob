"""카메라를 실제 도로(OpenStreetMap)에 맞추기

공공데이터 카메라 좌표는 교차로 가운데·주소 지점 등으로 실제 차로에서 수십 m 어긋난 경우가 많음
(실제 주행 기록: 35~76m). 옆 거리만으로는 '내 길 카메라'와 '옆길 카메라'를 가를 수 없어서,
자료를 만들 때 카메라마다 '어느 도로 위에 있는지'를 정해 두고, 앱은 그 도로 위 점·도로 방향과 비교함.

도로 고르기 (카메라에서 120m 안의 차도 구간 중):
  점수 = 거리 − (이름이 자료의 도로노선명과 같으면 60m) + 도로 등급 벌점(골목일수록 큼)
  → 가장 낮은 것. 그 도로 위 가장 가까운 점(=맞춘 위치)과 그 구간의 방향(0~179°)을 기록.
  알맞은 도로가 없으면 원래 좌표·방향 모름(0xFFFF)으로 둠 — 앱은 예전 규칙(옆 거리)으로 판단.

또 OSM의 과속 카메라(highway=speed_camera) 중 공공데이터에 없는 것(60m 안에 같은 것 없음)을 보탬 (제한속도가 있는 것만).
"""
import math
import osmium

DRIVE = {  # 도로 등급 → 벌점(m)
    'motorway': 0, 'trunk': 0, 'primary': 0, 'secondary': 5, 'tertiary': 15,
    'motorway_link': 20, 'trunk_link': 20, 'primary_link': 20, 'secondary_link': 25, 'tertiary_link': 25,
    'unclassified': 30, 'residential': 40, 'living_street': 60, 'service': 80,
}
CELL = 0.002   # 격자 크기(도) ≈ 200m
REACH = 120.0  # 카메라에서 도로까지 최대 거리(m)


def _mx(lat):
    return 111320 * math.cos(math.radians(lat))


def _cell(lat, lon):
    return (int(math.floor(lat / CELL)), int(math.floor(lon / CELL)))


def _norm(s):
    return (s or '').replace(' ', '').replace('(', '').replace(')', '')


class _Cams(osmium.SimpleHandler):
    """1차: OSM 과속 카메라 점만 모음"""
    def __init__(self):
        super().__init__()
        self.osm_cams = []          # (lat, lon, maxspeed)

    def node(self, n):
        t = n.tags
        if t.get('highway') == 'speed_camera' and n.location.valid():
            sp = t.get('maxspeed', '')
            try:
                v = int(''.join(ch for ch in sp.split(';')[0] if ch.isdigit()))
            except ValueError:
                v = 0
            self.osm_cams.append((n.location.lat, n.location.lon, v))


class _H(osmium.SimpleHandler):
    """2차: 카메라 근처 격자의 차도 구간만 모음"""
    def __init__(self, cells):
        super().__init__()
        self.cells = cells          # 카메라가 있는 격자 (+이웃)
        self.segs = {}              # 격자 → [(lat1,lon1,lat2,lon2,cls,name,ref)]

    def way(self, w):
        cls = w.tags.get('highway')
        if cls not in DRIVE:
            return
        name = w.tags.get('name', '')
        ref = w.tags.get('ref', '')
        ow = w.tags.get('oneway', '')
        one = 1 if (ow in ('yes', 'true', '1') or (cls == 'motorway' and ow != 'no')) else (-1 if ow == '-1' else 0)
        t = w.tags
        grade = 1 if (t.get('tunnel') not in (None, 'no') or t.get('bridge') not in (None, 'no')
                      or t.get('layer', '0') not in ('0', '')) else 0
        prev = None
        for nd in w.nodes:
            if not nd.location.valid():
                prev = None
                continue
            cur = (nd.location.lat, nd.location.lon)
            if prev:
                cs = {_cell(*prev), _cell(*cur)}
                hit = [c for c in cs if c in self.cells]
                if hit:
                    seg = (prev[0], prev[1], cur[0], cur[1], cls, name, ref, one, grade)
                    for c in hit:
                        self.segs.setdefault(c, []).append(seg)
            prev = cur


def _project(p, s):
    """점 p를 구간 s에 내린 점, 거리(m), 방향: 일방통행이면 진행 방향 0~359, 아니면 0~179 (+ 일방통행 여부)"""
    lat0 = p[0]
    mx = _mx(lat0)
    ax, ay = (s[1] - p[1]) * mx, (s[0] - p[0]) * 110540
    bx, by = (s[3] - p[1]) * mx, (s[2] - p[0]) * 110540
    dx, dy = bx - ax, by - ay
    L2 = dx * dx + dy * dy
    t = 0.0 if L2 == 0 else max(0.0, min(1.0, -(ax * dx + ay * dy) / L2))
    qx, qy = ax + t * dx, ay + t * dy
    d = math.hypot(qx, qy)
    full = (math.degrees(math.atan2(dx, dy)) + 360) % 360
    one = s[7]
    if one == -1:
        full = (full + 180) % 360
    brg = full if one else full % 180
    return (p[0] + qy / 110540, p[1] + qx / mx), d, brg, bool(one)


def osm_cameras(pbf, cams):
    """OSM 과속 카메라 중 공공데이터 카메라 60m 안에 없는 것 (제한속도 있는 것만) → 카메라 dict 목록"""
    h = _Cams()
    h.apply_file(pbf)
    grid = {}
    for c in cams:
        grid.setdefault(_cell(*c['p']), []).append(c['p'])
    out = []
    for la, lo, v in h.osm_cams:
        if not (10 <= v <= 130):
            continue
        a, b = _cell(la, lo)
        near = any(math.hypot((la - p[0]) * 110540, (lo - p[1]) * _mx(la)) < 60
                   for da in (-1, 0, 1) for db in (-1, 0, 1) for p in grid.get((a + da, b + db), ()))
        if not near:
            out.append(dict(p=(la, lo), lim=v, hw=v >= 100, sec=0, L=0.0, road='', end=None, osm=True))
    return out, len(h.osm_cams)


def match(cams, pbf):
    """cams: [{'p':(lat,lon), 'road':도로노선명, ...}] → 각 카메라에 'snap','brg','off','cls' 채움, 맞춘 개수 돌려줌"""
    cells = set()
    for c in cams:
        a, b = _cell(*c['p'])
        for da in (-1, 0, 1):
            for db in (-1, 0, 1):
                cells.add((a + da, b + db))
    h = _H(cells)
    h.apply_file(pbf, locations=True, idx='flex_mem')
    matched = 0
    for c in cams:
        a, b = _cell(*c['p'])
        best = None
        want = _norm(c.get('road'))
        for da in (-1, 0, 1):
            for db in (-1, 0, 1):
                for s in h.segs.get((a + da, b + db), ()):
                    q, d, brg, one = _project(c['p'], s)
                    if d > REACH:
                        continue
                    score = d + DRIVE[s[4]]
                    named = bool(want and (want == _norm(s[5]) or (s[5] and (_norm(s[5]) in want or want in _norm(s[5])))))
                    # 옮기는 거리 한도: 이름이 같은 도로 80m, 다른 도로 30m, 보호구역(어린이·노인) 카메라는 25m.
                    # (v0.9.2 실차: 학교 앞 골목 카메라를 이름이 같은 큰길로 45~74m 옮겨 큰길에서 30 카드가 떴음)
                    cap = 25 if c.get('zone') in ('1', '2', '3') else (80 if named else 30)
                    if d > cap:
                        continue
                    if named:
                        score -= 60
                    if best is None or score < best[0]:
                        best = (score, q, d, brg, s[4], one, s[8], s[5])
        if best:
            c['snap'], c['off'], c['brg'], c['cls'], c['oneway'] = best[1], best[2], best[3], best[4], best[5]
            c['grade'], c['way'] = best[6], best[7]
            matched += 1
            # 중앙분리대로 나뉜 도로(일방 두 줄)는 카메라 좌표(주소 기준)로는 어느 쪽 차로인지 알 수 없음
            # → 반대 방향 일방 도로가 원래 좌표 45m 안에 있으면 방향을 모르는 것으로(양방향처럼) 둠.
            #   (v0.9.1 실차: 실제로 지나간 카메라를 반대편으로 잘못 붙여 안 띄운 곳이 여러 곳)
            if best[5]:
                for da in (-1, 0, 1):
                    for db in (-1, 0, 1):
                        for s in h.segs.get((a + da, b + db), ()):
                            if not s[7]:
                                continue
                            q, d, brg, one = _project(c['p'], s)
                            if d > 45:
                                continue
                            diff = abs((brg - best[3] + 180) % 360 - 180)
                            if diff > 135:
                                c['oneway'] = 0
                                c['ambiguous'] = True
                                break
                        if c.get('ambiguous'):
                            break
                    if c.get('ambiguous'):
                        break
        else:
            c['snap'], c['off'], c['brg'], c['cls'] = c['p'], 0.0, None, ''
    return matched
