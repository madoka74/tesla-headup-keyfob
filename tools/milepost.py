"""고속도로 이정(기점에서 몇 km) → 실제 위치

한국도로공사 자료(구간단속 현황, 이동식 단속함 등)는 위도·경도 없이 '○○선 △△방향 100.0km'처럼 이정만 적혀 있음.
 1) 지도의 고속도로 본선을 노선·방향마다 한 줄(사슬)로 잇고
 2) 이정을 아는 곳(이정이 적힌 고정식 카메라, 나들목·분기점 이정표)을 그 줄 위 거리와 짝지어
 3) 찾는 이정을 앞뒤 기준점 사이 비율로 옮김
기준점끼리 서로 맞지 않으면(지도 거리와 이정 차이가 다름) 그 기준점은 버리고, 앞뒤 어느 쪽 기준점도 가깝지 않으면 못 찾은 것으로 둠.
"""
import math
import re

# 도로공사 노선 이름 → 지도의 노선 번호
REF = {'경부선': '1', '남해선(영암순천)': '10', '남해선(영암~순천)': '10', '남해선(순천부산)': '10', '남해선(순천~부산)': '10', '무안광주선': '12',
       '광주대구선': '12', '무안광주 광주대구선': '12', '고창담양선': '253', '서해안선': '15', '울산선': '16', '평택파주선': '17', '익산평택선': '17',
       '새만금포항선(익산장수)': '20', '새만금포항선(대구포항)': '20', '새만금포항선(대구-포항)': '20', '새만금포항선(익산-장수)': '20', '새만금포항선': '20',
       '호남선': '25', '논산천안선': '25', '순천완주선': '27', '당진영덕선(청주영덕)': '30', '당진영덕선(당진대전)': '30', '서산영덕선(상주-영덕)': '30',
       '서산영덕선(당진-대전)': '30', '서산영덕선(청주-상주)': '30', '서산영덕선': '30', '당진영덕선': '30', '통영대전선': '35', '중부선': '35', '중부선(통영대전)': '35',
       '제2중부선': '37', '평택제천선': '40', '중부내륙선': '45', '영동선': '50', '중앙선': '55', '서울양양선': '60', '동해선(부산포항)': '65',
       '동해선(삼척속초)': '65', '동해선': '65', '수도권제1순환선': '100', '남해제1지선': '102', '남해제2지선': '104', '제2경인선': '110', '경인선': '120', '인천국제공항선': '130',
       '서천공주선': '151', '평택시흥선': '153', '오산화성선': '171', '용인서울선': '171', '호남지선': '251', '고창담양': '253', '대전남부선': '300', '상주영천선': '301',
       '당진상주선': '30', '중부내륙지선': '451', '중앙지선': '551', '부산외곽순환선': '600', '함양울산선': '14', '수도권제2순환선': '400', '세종포천선': '29'}
NEAR_KM = 30.0            # 기준점이 이보다 멀면 안 씀
SCALE = (0.97, 1.03)      # 지도 거리 / 이정 차이가 이 안이어야 서로 맞는 기준점


def refof(line):
    k = re.sub(r'\s', '', line or '')
    if k in REF:
        return REF[k]
    k2 = re.sub(r'\(.*?\)', '', k)
    return REF.get(k2)


def dist(a, b):
    return math.hypot((a[1] - b[1]) * 111320 * math.cos(math.radians(a[0])), (a[0] - b[0]) * 110540)


def heading(a, b):
    return (math.degrees(math.atan2((b[1] - a[1]) * math.cos(math.radians(a[0])) * 111320, (b[0] - a[0]) * 110540)) + 360) % 360


def adiff(a, b):
    return abs((a - b + 180) % 360 - 180)


class Chain:
    """한 노선 한 방향 본선: 점 목록과 누적 거리"""

    def __init__(self, pts, limits):
        self.pts, self.lim = pts, limits        # lim[i] = pts[i]→pts[i+1] 제한속도
        self.cum = [0.0]
        for a, b in zip(pts, pts[1:]):
            self.cum.append(self.cum[-1] + dist(a, b))
        self.grid = {}
        for i, (a, b) in enumerate(zip(pts, pts[1:])):
            n = max(1, int(dist(a, b) / 400))
            for k in range(n + 1):
                f = k / n
                self.grid.setdefault((int((a[0] + (b[0] - a[0]) * f) * 100), int((a[1] + (b[1] - a[1]) * f) * 100)), set()).add(i)
        self.anchors = []                       # (이정 km, 사슬 거리 m, 정확도 m)

    def project(self, p, reach):
        x, y = int(p[0] * 100), int(p[1] * 100)
        best = None
        m = 111320 * math.cos(math.radians(p[0]))
        for i in {i for a in (-1, 0, 1) for b in (-1, 0, 1) for i in self.grid.get((x + a, y + b), ())}:
            A, B = self.pts[i], self.pts[i + 1]
            ax, ay, bx, by = (A[1] - p[1]) * m, (A[0] - p[0]) * 110540, (B[1] - p[1]) * m, (B[0] - p[0]) * 110540
            dx, dy = bx - ax, by - ay
            L2 = dx * dx + dy * dy
            t = 0 if L2 == 0 else max(0, min(1, -(ax * dx + ay * dy) / L2))
            d = math.hypot(ax + t * dx, ay + t * dy)
            if d <= reach and (best is None or d < best[0]):
                best = (d, self.cum[i] + t * (self.cum[i + 1] - self.cum[i]))
        return best

    def at(self, s):
        """사슬 거리 → (위치, 방향, 제한속도)"""
        import bisect
        i = max(0, min(len(self.pts) - 2, bisect.bisect_right(self.cum, s) - 1))
        L = self.cum[i + 1] - self.cum[i]
        f = 0 if L == 0 else (s - self.cum[i]) / L
        A, B = self.pts[i], self.pts[i + 1]
        return (A[0] + (B[0] - A[0]) * f, A[1] + (B[1] - A[1]) * f), heading(A, B), self.lim[i]

    def settle(self):
        """서로 맞는 기준점만 남기고, 이정이 커지는 방향인지(sign) 정함"""
        A = sorted(self.anchors)
        self.sign, self.good = 0, []
        best = (0, 0, [])
        for sign in (1, -1):
            keep = []
            for a in A:
                w = sum((3 if b[2] < 200 else 1) for b in A if b is not a and 0.5 <= abs(a[0] - b[0]) <= NEAR_KM and _fit(a, b, sign))
                bad = sum((3 if b[2] < 200 else 1) for b in A if b is not a and 0.5 <= abs(a[0] - b[0]) <= NEAR_KM and not _fit(a, b, sign))
                if w > bad:
                    keep.append(a)
            if len(keep) > best[0]:
                best = (len(keep), sign, keep)
        _, self.sign, self.good = best

    def groups(self):
        """이정 체계가 같은 기준점끼리 묶음. 한 노선 번호에 0km가 여러 번 나오는 곳(당진영덕선 = 당진~대전, 청주~영덕)을 가름"""
        if getattr(self, '_g', None) is None:
            left, self._g = list(self.good), []
            while left:
                g, todo = [], [left.pop()]
                while todo:
                    a = todo.pop()
                    g.append(a)
                    near = [b for b in left if abs(a[0] - b[0]) <= NEAR_KM and _fit(a, b, self.sign)]
                    left = [b for b in left if b not in near]
                    todo += near
                self._g.append(g)
        return self._g

    def find(self, km):
        """이정 → 묶음마다 (사슬 거리, 예상 오차 m)"""
        return [q for g in self.groups() for q in [self._find(g, km)] if q and 0 <= q[0] <= self.cum[-1]]

    @staticmethod
    def _cost(a, km):
        return a[2] + abs(a[0] - km) * 12       # 정확한 기준점(카메라)은 나들목(±수백 m)보다 멀어도 먼저

    def _find(self, g, km):
        lo = [a for a in g if a[0] <= km and km - a[0] <= NEAR_KM]
        hi = [a for a in g if a[0] >= km and a[0] - km <= NEAR_KM]
        lo, hi = (min(x, key=lambda a: self._cost(a, km)) if x else None for x in (lo, hi))
        if lo and hi and hi[0] - lo[0] > 0.3:
            f = (km - lo[0]) / (hi[0] - lo[0])
            return lo[1] + (hi[1] - lo[1]) * f, (1 - f) * lo[2] + f * hi[2] + 30
        a = lo or hi
        if not a or abs(a[0] - km) > 15:
            return None
        return a[1] + self.sign * (km - a[0]) * 1000, self._cost(a, km)


def _fit(a, b, sign):
    dk, ds = (b[0] - a[0]) * 1000, (b[1] - a[1]) * sign
    slack = a[2] + b[2] + 120
    return SCALE[0] * abs(dk) - slack <= (ds if dk > 0 else -ds) <= SCALE[1] * abs(dk) + slack


def chains(ways):
    """ways: (등급, 이름, 노선 번호, 제한속도, [(점 id, 위도, 경도)]) 일방통행 본선 → {노선 번호: [Chain]}"""
    byref = {}
    for w in ways:
        for r in (w[2] or '').split(';'):
            if r.strip():
                byref.setdefault(r.strip(), []).append(w)
    res = {}
    for r, W in byref.items():
        pos, out, inc = {}, {}, {}
        for _, _, _, ms, ns in W:
            m = re.match(r'\d+', ms or '')
            m = int(m.group()) if m else 0
            for (a, la, lo), (b, lb, lob) in zip(ns, ns[1:]):
                pos[a], pos[b] = (la, lo), (lb, lob)
                out.setdefault(a, []).append((b, m))
                inc.setdefault(b, 0)
                inc[b] += 1
        used, L = set(), []
        for s in [x for x in out if not inc.get(x)] + list(out):
            if s in used:
                continue
            pts, lim, cur, h = [pos[s]], [], s, None
            used.add(s)
            while True:
                c = [(adiff(heading(pos[cur], pos[b]), h) if h is not None else 0, b in used, b, m) for b, m in out.get(cur, ()) if pos[b] != pos[cur]]
                c = [x for x in c if x[0] < 60 and not x[1]]
                if not c:
                    break
                _, _, b, m = min(c)
                h = heading(pos[cur], pos[b])
                pts.append(pos[b])
                lim.append(m)
                used.add(b)
                cur = b
            if len(pts) > 2:
                ch = Chain(pts, lim)
                if ch.cum[-1] > 2000:
                    L.append(ch)
        res[r] = L
    return res


def name_key(s):
    return re.sub(r'(나들목|분기점|IC|JCT|JC|TG|하이패스|\s|\(.*?\))', '', s or '', flags=re.I)


def km_in_text(t):
    """'영동고속도로 42.9km 종점' → 42.9 (없으면 None)"""
    m = re.search(r'(\d{1,3}(?:\.\d{1,3})?)\s*(?:km|k|㎞)(?![a-z/])', t or '', re.I)
    return float(m.group(1)) if m else None


class Mileposts:
    def __init__(self, ways, junctions, ics, points):
        """junctions: (이름, (위도, 경도)) / ics: (노선 이름, 교차로명, km) / points: (노선 번호, km, (위도, 경도)) 이정이 적힌 카메라"""
        self.ch = chains(ways)
        J = self.junction = {}
        for n, p in junctions:
            for x in re.split('[;/]', n or ''):
                if len(name_key(x)) >= 2:
                    J.setdefault(name_key(x), []).append(p)
        for r, km, p in points:
            for c in self.ch.get(r, ()):
                q = c.project(p, 60)
                if q:
                    c.anchors.append((km, q[1], 80))
        for line, nm, km in ics:
            r = refof(line)
            for c in self.ch.get(r, ()) if r else ():
                q = [x for x in (c.project(p, 40) for p in J.get(name_key(nm), ())) if x]
                if q:
                    s = sorted(x[1] for x in q)
                    if s[-1] - s[0] < 4000:
                        c.anchors.append((km, sum(s) / len(s), 500))
        for L in self.ch.values():
            for c in L:
                c.settle()

    def find(self, ref, km, up):
        """up: 이정이 커지는 쪽으로 달리면 True → [(위치, 방향, 제한속도, 예상 오차, 사슬, 사슬 거리)] 오차가 작은 것부터"""
        L = [c.at(s) + (err, c, s) for c in self.ch.get(ref, ()) if c.sign == (1 if up else -1) for s, err in c.find(km)]
        return sorted(L, key=lambda x: x[3])

    def place(self, name):
        """'○○IC 인근' → 그 이름의 나들목·분기점 위치들"""
        return self.junction.get(name_key(re.sub(r'인근|부근', '', name or '')), [])
