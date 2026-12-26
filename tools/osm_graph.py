"""카메라마다 '그 카메라로 들어오는 실제 도로 경로'(접근 경로)와 구간단속 시점→종점 경로를 지도 도로망에서 만듦

왜: 앱이 직선거리·옆 거리·방향 같은 기하 규칙만으로 '내 앞 카메라'를 추측하면 굽은 길·옆 평행 도로·
터널 위아래 도로·구간 경로에서 계속 틀림. 도로망에서 경로를 미리 만들어 두면 앱은
'내가 그 경로 위에서 같은 방향으로 가고 있나'만 보면 되고, 남은 거리도 도로 거리로 셈.

만드는 것
 - 접근 경로: 카메라를 도로(OSM 차도)에 맞춘 점에서 진행 방향 반대로 거슬러 올라가며 모은 도로 조각들.
   조각마다 카메라까지의 도로 거리(d, 지난 뒤는 음수)를 둠. 갈림길에서는 곧게 이어지는 길·합류(50° 이하)만 따라감.
   방향을 모르는 카메라(양방향 도로, 중앙분리대로 나뉜 도로)는 두 방향 경로를 다 만듦.
 - 구간 경로: 구간 시점 → 종점 최단 도로 경로 (일방통행 지킴). 종점 후보를 차례로 보고, 자료 길이와 크게 다르면 다음 후보.
   못 찾으면 자료에 길이가 있는 시점만 곧게 이어지는 길을 그 길이만큼.
   종점까지 경로를 찾은 시점은 그 경로 방향 하나만 남김(반대 차로에서 시점 카드가 안 뜨게).
 - 조각마다 '땅 아래'(터널·지하차도) 표시 — 앱은 터널 안에서는 터널 조각만, 땅 위에서는 땅 위 조각만 봄.
"""
import heapq
import math
import osmium

DRIVE = {  # 도로 등급 → 벌점(m), 등급 순위
    'motorway': (0, 6), 'trunk': (0, 6), 'primary': (0, 5), 'secondary': (5, 4), 'tertiary': (15, 3),
    'motorway_link': (20, 4), 'trunk_link': (20, 4), 'primary_link': (20, 3), 'secondary_link': (25, 3), 'tertiary_link': (25, 2),
    'unclassified': (30, 2), 'residential': (40, 1), 'living_street': (60, 0), 'service': (80, 0),
}
ALWAYS = {'motorway', 'motorway_link', 'trunk', 'trunk_link'}
WIDE = {'primary', 'primary_link', 'secondary', 'secondary_link', 'tertiary'}
CELL = 0.002          # 격자(도) ≈ 200m
REACH = 120.0
UP_LEN = 650.0        # 접근 경로 길이 (일반)
UP_LEN_HW = 850.0     # 고속도로·제한 90 이상 (알림을 500m 전부터)
DOWN_LEN = 60.0       # 카메라 지난 뒤 (지남 판정용)
SIDE_NEAR = 220.0     # 옆길은 카메라에서 이 거리 안에서만 들어감
MAX_SEGS = 160
TRY_ENDS = 3           # 구간 시점마다 살펴볼 종점 후보 수
# 설치장소 '(A→B)' 글자로 방향 정하기: 꺼 둠. 같은 자리 두 방향 카메라가 같은 방향으로 정해지는 등 틀린 경우가 있었음
# (2026-11-29 인천 인하대병원 앞). 형선 기준 '있는데 안 뜸'이 '없는데 뜸'보다 훨씬 나쁘므로, 방향을 모르면 두 방향 다 둠.
USE_TEXT_DIR = False


def mx(lat):
    return 111320 * math.cos(math.radians(lat))


def cell(lat, lon):
    return (int(math.floor(lat / CELL)), int(math.floor(lon / CELL)))


def dist(a, b):
    return math.hypot((a[1] - b[1]) * mx(a[0]), (a[0] - b[0]) * 110540)


def heading(a, b):
    return (math.degrees(math.atan2((b[1] - a[1]) * mx(a[0]), (b[0] - a[0]) * 110540)) + 360) % 360


def adiff(a, b):
    return abs((a - b + 180) % 360 - 180)


def norm(s):
    return (s or '').replace(' ', '').replace('(', '').replace(')', '')


class Graph(osmium.SimpleHandler):
    """필요한 격자 안의 차도만: 점, 방향 있는 간선(u→v), 길 정보"""

    def __init__(self, cells, wide=()):
        super().__init__()
        self.cells = cells
        self.wide = wide     # 구간 시점~종점 둘레 넓은 띠 (큰길만 모음)
        self.pos = {}        # id → (lat, lon)
        self.out = {}         # u → [(v, wi)]
        self.inc = {}         # v → [(u, wi)]
        self.ways = []        # (cls, name, under, oneway)
        self.speed = {}       # 길 번호 → 제한속도
        self.segs = {}        # 격자 → [(u, v, wi)]  (길에 적힌 순서, 맞추기용)
        self.names = {}       # 이름(공백 뺌) → [(lat, lon)]  — 설치장소 '(A→B)'의 B 찾기용

    def node(self, n):
        nm = n.tags.get('name')
        if nm and n.location.valid():
            self.names.setdefault(norm(nm), []).append((n.location.lat, n.location.lon))

    def way(self, w):
        t = w.tags
        cls = t.get('highway')
        if cls not in DRIVE:
            return
        if t.get('area') == 'yes' or t.get('access') in ('no', 'private') and cls == 'service':
            return
        ns = [(n.ref, n.location.lat, n.location.lon) for n in w.nodes if n.location.valid()]
        if len(ns) < 2:
            return
        # 고속도로·자동차전용 큰길은 전국을 다 모음, 그 밖의 큰길은 구간 둘레 넓은 띠까지
        # (v1.0.36까지는 시점~종점 직선 옆 800m만 모아, 휘어 가는 긴 구간은 길이 끊겨 구간 카드가 안 떴음)
        if cls not in ALWAYS and not any(cell(la, lo) in self.cells for _, la, lo in ns) \
                and not (cls in WIDE and any(cell(la, lo) in self.wide for _, la, lo in ns)):
            return
        ow = t.get('oneway', '')
        one = 1 if (ow in ('yes', 'true', '1') or (cls == 'motorway' and ow != 'no')
                    or t.get('junction') == 'roundabout') else (-1 if ow == '-1' else 0)
        layer = t.get('layer', '0')
        try:
            lv = int(layer.split(';')[0])
        except ValueError:
            lv = 0
        under = 1 if (t.get('tunnel') not in (None, 'no') or lv < 0) else 0
        wi = len(self.ways)
        self.ways.append((cls, t.get('name', ''), under, one))
        ms = t.get('maxspeed', '')[:3]
        if ms.isdigit() and 20 <= int(ms) <= 130:
            self.speed[wi] = int(ms)
        for i in range(len(ns) - 1):
            (a, la1, lo1), (b, la2, lo2) = ns[i], ns[i + 1]
            self.pos[a] = (la1, lo1)
            self.pos[b] = (la2, lo2)
            if one != -1:
                self.out.setdefault(a, []).append((b, wi))
                self.inc.setdefault(b, []).append((a, wi))
            if one != 1:
                self.out.setdefault(b, []).append((a, wi))
                self.inc.setdefault(a, []).append((b, wi))
            for c in {cell(la1, lo1), cell(la2, lo2)}:
                if c in self.cells:
                    self.segs.setdefault(c, []).append((a, b, wi))


def project(p, A, B):
    """점 p를 선분 A-B에 내린 점, 거리, 비율 t"""
    m = mx(p[0])
    ax, ay = (A[1] - p[1]) * m, (A[0] - p[0]) * 110540
    bx, by = (B[1] - p[1]) * m, (B[0] - p[0]) * 110540
    dx, dy = bx - ax, by - ay
    L2 = dx * dx + dy * dy
    t = 0.0 if L2 == 0 else max(0.0, min(1.0, -(ax * dx + ay * dy) / L2))
    qx, qy = ax + t * dx, ay + t * dy
    return (p[0] + qy / 110540, p[1] + qx / m), math.hypot(qx, qy), t


def cells_around(p, r_cells):
    a, b = cell(*p)
    return {(a + i, b + j) for i in range(-r_cells, r_cells + 1) for j in range(-r_cells, r_cells + 1)}


def cells_along(p, q, pad_cells, step=150):
    n = max(1, int(dist(p, q) / step))
    out = set()
    for k in range(n + 1):
        f = k / n
        out |= cells_around((p[0] + (q[0] - p[0]) * f, p[1] + (q[1] - p[1]) * f), pad_cells)
    return out


def load(pbf, cams):
    cells, wide = set(), set()
    for c in cams:
        cells |= cells_around(c['p'], 5)
        if c['sec'] == 2:
            for e in (c.get('end_cands') or [])[:TRY_ENDS]:
                cells |= cells_along(c['p'], e['p'], 4)
                air = dist(c['p'], e['p'])
                if air > 2500:
                    wide |= cells_along(c['p'], e['p'], int(min(0.35 * air, 6000) / 200) + 1, 600)
            if not c.get('end_cands') and c['L'] > 2500:
                wide |= cells_around(c['p'], int(min(c['L'], 8000) / 200) + 1)
    g = Graph(cells, wide)
    g.apply_file(pbf, locations=True, idx='flex_mem')
    return g


def snap(g, c):
    """카메라를 도로에 맞춤 → [(점 q, u, v, 진행방향 u→v 인 간선들)] 방향 후보 (1~2개) 또는 []"""
    p = c['p']
    a, b = cell(*p)
    want = norm(c.get('road'))
    best = None
    for da in (-1, 0, 1):
        for db in (-1, 0, 1):
            for (u, v, wi) in g.segs.get((a + da, b + db), ()):
                q, d, t = project(p, g.pos[u], g.pos[v])
                if d > REACH:
                    continue
                cls, name, under, one = g.ways[wi]
                named = bool(want and name and (want == norm(name) or norm(name) in want or want in norm(name)))
                cap = 25 if c.get('zone') in ('1', '2', '3') else (80 if named else 30)
                if d > cap:
                    continue
                score = d + DRIVE[cls][0] - (60 if named else 0)
                if best is None or score < best[0]:
                    best = (score, q, d, u, v, wi)
    if not best:
        return [], None
    _, q, d, u, v, wi = best
    cls, name, under, one = g.ways[wi]
    dirs = []
    if one != -1:
        dirs.append((q, u, v))
    if one != 1:
        dirs.append((q, v, u))
    if one != 0:
        # 중앙분리대로 나뉜 도로: 반대 방향 일방 도로가 원래 좌표 45m 안에 있으면 그쪽 방향도 (어느 쪽 차로인지 모름)
        h0 = heading(g.pos[dirs[0][1]], g.pos[dirs[0][2]])
        bestop = None
        for da in (-1, 0, 1):
            for db in (-1, 0, 1):
                for (u2, v2, wi2) in g.segs.get((a + da, b + db), ()):
                    if g.ways[wi2][3] == 0:
                        continue
                    q2, d2, _ = project(p, g.pos[u2], g.pos[v2])
                    if d2 > 45:
                        continue
                    f, t_ = (u2, v2) if g.ways[wi2][3] == 1 else (v2, u2)
                    if adiff(heading(g.pos[f], g.pos[t_]), h0) > 135 and (bestop is None or d2 < bestop[0]):
                        bestop = (d2, q2, f, t_)
        if bestop:
            dirs.append((bestop[1], bestop[2], bestop[3]))
            c['ambiguous'] = True
    if c.get('zone') in ('1', '2') and dirs:
        # 보호구역 카메라가 교차로에 있으면 어느 길을 찍는지 모름 → 20m 안의 다른 방향 길(가장 가까운 하나)도 넣음
        # (v1.0.2 실차: 양재초교 앞 카메라를 옆 길에 맞춰 실제 지나간 길에서 안 뜸. 놓치는 것보다 한 번 더 뜨는 쪽이 나음)
        h0 = heading(g.pos[u], g.pos[v])
        other = None
        for da in (-1, 0, 1):
            for db in (-1, 0, 1):
                for (u2, v2, wi2) in g.segs.get((a + da, b + db), ()):
                    if wi2 == wi:
                        continue
                    q2, d2, _ = project(p, g.pos[u2], g.pos[v2])
                    if d2 > 20:
                        continue
                    h = adiff(heading(g.pos[u2], g.pos[v2]), h0)
                    if 30 < h < 150 and (other is None or d2 < other[0]):
                        other = (d2, q2, u2, v2, wi2)
        if other:
            _, q2, u2, v2, wi2 = other
            one2 = g.ways[wi2][3]
            if one2 != -1:
                dirs.append((q2, u2, v2))
            if one2 != 1:
                dirs.append((q2, v2, u2))
            c['crossing'] = True
    c['off'] = d
    c['cls'] = cls
    c['under'] = under
    return dirs, wi


def _wayof(g, u, v):
    for (x, wi) in g.out.get(u, ()):
        if x == v:
            return wi
    return None


def upstream(g, q, u, v, total):
    """맞춘 점 q(간선 u→v 위)에서 거슬러 올라가며 조각 모음 → [(A, dA, B, dB, under)]  (A→B 가 진행 방향, d는 카메라까지 남은 거리)"""
    segs = []
    wi0 = _wayof(g, u, v)
    under0 = g.ways[wi0][2] if wi0 is not None else 0
    d0 = dist(g.pos[u], q)
    segs.append((g.pos[u], d0, q, 0.0, under0))
    # 지난 뒤: q → v → 곧게 이어지는 길
    dd, cur, nxt, pt = 0.0, u, v, q
    while dd < DOWN_LEN:
        B = g.pos[nxt]
        L = dist(pt, B)
        wi = _wayof(g, cur, nxt)
        segs.append((pt, -dd, B, -(dd + L), g.ways[wi][2] if wi is not None else 0))
        dd += L
        h = heading(g.pos[cur], B)
        cand = [(adiff(heading(B, g.pos[x]), h), x) for (x, _) in g.out.get(nxt, ()) if x != cur]
        if not cand:
            break
        ang, x = min(cand)
        if ang > 45:
            break
        cur, nxt, pt = nxt, x, B
    # 거슬러 올라가기 (깊이 우선). 곧게 이어지거나 합류하는 길은 끝까지, 옆에서 꺾여 들어오는 길은
    # 카메라 SIDE_NEAR 안에서만 150m까지
    stack = [(u, v, d0, total)]   # (x, x에서 나가는 다음 점, x까지 도로 거리, 이 갈래 한도)
    seen = {(u, v)}
    while stack and len(segs) < MAX_SEGS:
        x, nx, dx_, limit = stack.pop()
        if dx_ >= limit:
            continue
        hout = heading(g.pos[x], g.pos[nx])
        for (p, wi) in g.inc.get(x, ()):
            if p == nx or (p, x) in seen:
                continue
            cls, name, under, one = g.ways[wi]
            turn = adiff(heading(g.pos[p], g.pos[x]), hout)
            # 곧게 이어지는 길·비스듬히 합류하는 길만 (옆에서 꺾여 들어오는 길은 넣지 않음 — 넣으면 큰길을 지나가는
            # 차에게 옆길 카메라가 떴음. 꺾어 들어온 뒤에는 그 길 위라 바로 잡힘)
            if turn > 50:
                continue
            lim2 = limit
            seen.add((p, x))
            L = dist(g.pos[p], g.pos[x])
            segs.append((g.pos[p], dx_ + L, g.pos[x], dx_, under))
            if dx_ + L < lim2:
                stack.append((p, x, dx_ + L, lim2))
    return segs


def path_between(g, q1, u1, v1, targets, maxlen):
    """q1(간선 u1→v1) 에서 출발해 targets {노드: (그 노드에서 종점까지 남은 거리, 종점 점)} 중 하나까지 최단 경로 → [점], 길이"""
    start = (dist(q1, g.pos[v1]), v1)
    best = {v1: start[0]}
    prev = {v1: None}
    h = [start]
    found = None
    while h:
        d, x = heapq.heappop(h)
        if d > best.get(x, 1e18) or d > maxlen:
            continue
        if x in targets:
            tot = d + targets[x][0]
            if found is None or tot < found[0]:
                found = (tot, x)
            continue
        for (y, wi) in g.out.get(x, ()):
            nd = d + dist(g.pos[x], g.pos[y])
            if nd < best.get(y, 1e18):
                best[y] = nd
                prev[y] = x
                heapq.heappush(h, (nd, y))
    if not found:
        return None, 0
    tot, x = found
    pts = [targets[x][1]]
    while x is not None:
        pts.append(g.pos[x])
        x = prev[x]
    pts.append(q1)
    pts.reverse()
    return pts, tot


def straight_on(g, q, u, v, length):
    """q에서 곧게 이어지는 길을 length만큼"""
    pts, dd, cur, nxt = [q], 0.0, u, v
    while dd < length:
        B = g.pos[nxt]
        dd += dist(pts[-1], B)
        pts.append(B)
        h = heading(g.pos[cur], B)
        cand = [(adiff(heading(B, g.pos[x]), h), x) for (x, _) in g.out.get(nxt, ()) if x != cur]
        if not cand:
            break
        ang, x = min(cand)
        if ang > 45:
            break
        cur, nxt = nxt, x
    return pts, dd


def follow(g, dirs, end, want):
    """방향마다 곧게 이어지는 길을 따라가다 종점 좌표 옆(120m 안)을 지나면 거기까지 → (점, 길이, 방향), 없으면 None"""
    best = None
    for d in dirs:
        pts, _ = straight_on(g, *d, want * 1.25 + 300)
        acc = 0.0
        for i in range(1, len(pts)):
            q, off, t = project(end, pts[i - 1], pts[i])
            L = acc + dist(pts[i - 1], q)
            acc += dist(pts[i - 1], pts[i])
            if off <= 120 and L >= max(300, 0.75 * want) and (best is None or off < best[0]):
                best = (off, pts[:i] + [q], L, d)
    return best[1:] if best else None


def anchors_for(g, cams):
    """설치장소 '(…A→B)' 에서 B(가는 쪽) 위치 후보: OSM 이름 있는 점 + 다른 카메라 설치장소 이름"""
    import re
    byplace = {}
    for c in cams:
        k = norm(re.sub(r'\(.*', '', c.get('place') or ''))
        if len(k) >= 2:
            byplace.setdefault(k, []).append(c['p'])
    n = 0
    for c in cams:
        m = re.search(r'(?:→|->)\s*([^,)→]+)', c.get('place') or '')
        if not m:
            continue
        dst = norm(m.group(1))
        dst = re.sub(r'(방면|방향|쪽)$', '', dst)
        if len(dst) < 2:
            continue
        cand = list(g.names.get(dst, ())) + list(byplace.get(dst, ()))
        if not cand:
            for k, v in byplace.items():
                if k.startswith(dst) or dst.startswith(k) and len(k) >= 3:
                    cand += v
        cand = [q for q in cand if 80 < dist(c['p'], q) < 8000]
        if cand:
            c['anchors'] = cand
            n += 1
    return n


def pick_dir(g, c, dirs):
    """방향 후보 중 '가는 쪽'(B)으로 향하는 것만 남김 (둘 다 애매하면 그대로)"""
    a = min(c['anchors'], key=lambda q: dist(c['p'], q))
    good = []
    for d in dirs:
        q, u, v = d
        pts, L = straight_on(g, q, u, v, 300)
        if L < 30:
            continue
        h = heading(q, pts[-1])
        if adiff(h, heading(q, a)) <= 60:
            good.append(d)
    if len(good) >= 1 and len(good) < len(dirs):
        c['dir_by_text'] = True
        return good
    return dirs


def use_dir(g, c, d):
    """카메라 방향을 d 하나로 정하고 접근 경로를 다시 만듦"""
    c['dirs'] = [d]
    c['snap'] = d[0]
    c['corr'] = upstream(g, *d, UP_LEN_HW if (c['hw'] or c['lim'] >= 90) else UP_LEN)
    c['brg'] = heading(g.pos[d[1]], g.pos[d[2]])
    c['ambiguous'], c['oneway'] = False, True


def borrow_limit(g, c, wi, cams):
    """제한속도가 안 적힌 이동식 단속함: 지도에 적힌 값, 없으면 이름이 같은 길 3km 안 가장 가까운 고정식의 값"""
    c['lim'] = g.speed.get(wi, 0)
    if not c['lim'] and c['wayname']:
        near = [(dist(c['p'], x['p']), x['lim']) for x in cams
                if x.get('wayname') == c['wayname'] and x['lim'] and not x.get('mobile') and x.get('zone') not in ('1', '2')]
        near = [x for x in near if x[0] < 3000]
        c['lim'] = min(near)[1] if near else 0


def build(g, cams):
    """카메라마다 c['dirs'] (방향 후보), c['corr'] (조각 목록), 구간 시점은 c['path'] (점, 누적거리, 땅아래)"""
    matched = 0
    nanch = anchors_for(g, cams)
    for c in cams:
        dirs, wi = snap(g, c)
        for p, road in c.get('alt') or () if not dirs else ():
            c['p'], c['road'] = p, road
            dirs, wi = snap(g, c)
            if dirs:
                break
        c['dirs'] = dirs
        if not dirs:
            c['corr'] = []
            c['snap'] = c['p']
            c['brg'] = None
            continue
        c['wayname'] = norm(g.ways[wi][1])
        if not c['lim']:
            borrow_limit(g, c, wi, cams)
            if not c['lim']:
                c['dirs'], c['corr'], c['snap'], c['brg'] = [], [], c['p'], None
                continue
        matched += 1
        if USE_TEXT_DIR and len(dirs) > 1 and c.get('anchors'):
            dirs = pick_dir(g, c, dirs)
            c['dirs'] = dirs
        c['snap'] = dirs[0][0]
        total = UP_LEN_HW if (c['hw'] or c['lim'] >= 90) else UP_LEN
        corr = []
        for (q, u, v) in dirs:
            corr += upstream(g, q, u, v, total)
        c['corr'] = corr
        c['brg'] = heading(g.pos[dirs[0][1]], g.pos[dirs[0][2]])
        c['oneway'] = len(dirs) == 1
    # 구간 경로
    paths = one = 0
    count = {}
    for s in cams:
        if s['sec'] != 2 or not s['dirs']:
            continue
        best, how = None, '없음'
        raw = s.get('L0', s['L'])            # 자료에 적힌 길이 (모르면 0)
        for k, e in enumerate((s.get('end_cands') or [])[:TRY_ENDS]):
            if not e.get('dirs'):
                continue
            targets = {}
            for (qe, ue, ve) in e['dirs']:
                targets[ue] = (dist(g.pos[ue], qe), qe)
            want = (s.get('end_wants') or [0] * TRY_ENDS)[k] or raw or e.get('L') or 0
            maxlen = max(want, dist(s['p'], e['p'])) * 1.4 + 800
            for d in s['dirs']:
                pts, tot = path_between(g, *d, targets, maxlen)
                if pts and (best is None or tot < best[1]):
                    best = (pts, tot, d)
            # 도로 경로가 자료 길이(모르면 직선거리)와 크게 다르면 반대 차로로 돌아온 길 등 엉뚱한 경로
            # → 시점에서 곧게 따라가다 종점 옆을 지나는 방향이 있으면 그것, 없으면 다음 종점 후보
            air = dist(s['p'], e['p'])
            if best and (abs(best[1] - want) > max(600, 0.25 * want) if want else best[1] > air * 1.6 + 300):
                best = None
            if best is None:
                best = follow(g, s['dirs'], e['p'], want or air * 1.3)
            if best:
                s['end_cam'] = e
                how = '종점'
                break
        if best is None:
            s['end_cam'] = None
            # 종점을 모름: 자료에 길이가 적혀 있을 때만 그 길이만큼 곧게. 방향은 카메라 좌표에 가장 가까운 차로 쪽(짐작)이라
            # 시점 카드는 두 방향 다 둠. 길이도 모르면 구간으로 안 봄
            if raw > 0:
                pts, tot = straight_on(g, *s['dirs'][0], raw)
                if tot > 0.6 * raw:
                    best = (pts, tot, s['dirs'][0])
                    how = '짐작'
        elif len(s['dirs']) > 1:
            # 경로가 나가는 방향이 곧 카메라 방향 → 반대 차로에서는 시점 카드도 안 뜨게
            use_dir(g, s, best[2])
            one += 1
        if best and s.get('unverified') and s.get('end_cam') is not None and len(s['end_cam']['dirs']) > 1:
            h = heading(best[0][-2], best[0][-1])
            use_dir(g, s['end_cam'], min(s['end_cam']['dirs'], key=lambda d: adiff(heading(g.pos[d[1]], g.pos[d[2]]), h)))
        count[how] = count.get(how, 0) + 1
        e = s.get('end_cam')
        print(f"  구간 {how} {s['p'][0]:.4f},{s['p'][1]:.4f} 제한{s['lim']} {s.get('road')} {(s.get('place') or '')[:40]} 자료{raw:.0f} → "
              + (f"{(e.get('place') or '')[:40]} 자료{e['L']:.0f} 직선{dist(s['p'], e['p']):.0f}" if e else '-')
              + f" 경로{best[1]:.0f}" if best else f"  구간 {how} {s['p'][0]:.4f},{s['p'][1]:.4f} 제한{s['lim']} {s.get('road')} {(s.get('place') or '')[:40]} 자료{raw:.0f}")
        if best:
            pts = best[0]
            cum, acc = [0.0], 0.0
            for i in range(1, len(pts)):
                acc += dist(pts[i - 1], pts[i])
                cum.append(acc)
            s['path'] = (pts, cum)
            s['L'] = acc
            paths += 1
    print(f'설치장소 글자로 방향 정함: {sum(1 for c in cams if c.get("dir_by_text"))} (가는 쪽 찾은 카메라 {nanch})')
    print(f'구간 경로로 시점 방향을 하나로 정함: {one}, 구간 경로 만든 방법 {count}')
    return matched, paths
