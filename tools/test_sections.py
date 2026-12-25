"""구간 짝짓기·방향 회귀 확인 (꾸민 도로·카메라, 지도 파일 필요 없음): python3 tools/test_sections.py
실제로 겪은 문제: 길이가 빈 시점이 다른 도로 종점과 짝지어짐, 길이가 다른 반대 방향 종점과 짝지어짐,
반대 차로에서 시점 카드가 뜸 (12/26 기록)"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cameras as B
import osm_graph as G

LAT, LON = 36.0, 128.0


def ll(x, y):
    return (LAT + y / 110540, LON + x / G.mx(LAT))


def cam(x, y, sec, place, road='가로', lim=70, L=0.0):
    return dict(ids={place}, p=ll(x, y), lim=lim, hw=False, sec=sec, zone='99', L=L, road=road, end=None, place=place)


def graph(cams, length=12000):
    """남북 분리 도로 '가로': 동쪽 차로는 북행(x=+10), 서쪽 차로는 남행(x=-10), 양 끝에서 이어짐"""
    g = G.Graph(set())
    n = length // 100
    for k, (x, order) in enumerate(((10, range(n + 1)), (-10, range(n, -1, -1)))):
        ids = [(k, i) for i in order]
        g.ways.append(('trunk', '가로', 0, 1))
        for i in ids:
            g.pos[i] = ll(x, i[1] * 100)
        for a, b in zip(ids, ids[1:]):
            link(g, a, b, k)
    g.ways.append(('trunk_link', '', 0, 1))
    link(g, (0, n), (1, n), 2)
    link(g, (1, 0), (0, 0), 2)
    return g


def link(g, a, b, wi):
    g.out.setdefault(a, []).append((b, wi))
    g.inc.setdefault(b, []).append((a, wi))
    for c in {G.cell(*g.pos[a]), G.cell(*g.pos[b])}:
        g.segs.setdefault(c, []).append((a, b, wi))


def run(cams):
    B.pair_sections(cams)
    g = graph(cams)
    G.build(g, cams)
    return cams


def ok(name, cond):
    print(('통과 ' if cond else '실패 ') + name)
    return cond


res = []
# 1) 길이가 빈 시점: 멀리 있는 다른 도로 종점(길이가 적힘) 말고 같은 도로·같은 방향 종점
c = run([cam(-10, 9000, 2, '시점(북->남)'), cam(-10, 5300, 4, '종점(북->남)'), cam(10, 9050, 4, '종점(남->북)'),
         cam(10, 5250, 2, '시점(남->북)'), cam(3000, 1000, 4, '다른 길 끝', road='나로', L=7990.0)])
s, n = c[0], c[3]
res.append(ok('길이 모름: 같은 도로 종점 (3.7km)', s['end_cam'] is c[1] and abs(s['path'][1][-1] - 3700) < 30))
res.append(ok('반대 방향 시점도 자기 종점', n['end_cam'] is c[2] and abs(n['path'][1][-1] - 3800) < 30))
# 2) 시점 방향은 경로 방향 하나만 (분리 도로라 처음엔 둘 다였음)
res.append(ok('시점 방향 하나', len(s['dirs']) == 1 and abs(s['brg'] - 180) < 1 and len(n['dirs']) == 1 and n['brg'] < 1))
res.append(ok('반대 차로 접근 경로 없음', all(b[0] <= a[0] for a, _, b, _, _ in s['corr'] if G.dist(a, b) > 40)))
# 3) 길이가 같은 종점이 비슷한 길이의 반대 방향 종점보다 먼저
c = run([cam(10, 1000, 2, '시점', L=6446.0), cam(10, 7446, 4, '맞는 종점', L=6446.0), cam(-10, 7750, 4, '반대쪽 종점', L=7035.0)])
res.append(ok('길이가 같은 종점', c[0]['end_cam'] is c[1]))
# 4) 도로 이름이 바뀌어도 길이가 같으면 짝 (터널 앞뒤)
c = run([cam(10, 1000, 2, '터널 입구', L=4000.0), cam(10, 5000, 4, '터널 출구', road='다로', L=4050.0)])
res.append(ok('이름이 바뀐 도로', c[0].get('path') is not None))
# 5) 종점도 길이도 모르면 긴 구간을 짐작하지 않음. 길이를 알면 그 길이만큼만, 시점 카드는 두 방향 다
c = run([cam(0, 1000, 2, '외톨이')])
res.append(ok('종점·길이 모르면 구간 없음', c[0].get('path') is None and len(c[0]['dirs']) == 2))
c = run([cam(9, 1000, 2, '길이만 앎', L=5000.0)])
res.append(ok('길이만 알면 그 길이만큼', abs(c[0]['path'][1][-1] - 5000) < 150 and len(c[0]['dirs']) == 2))
# 6) 종점이 옆 도로에 맞춰져 경로가 멀리 돌면, 곧게 따라가다 종점 옆을 지나는 곳까지
c = run([cam(10, 1000, 2, '시점', L=3000.0), cam(-12, 4000, 4, '종점', L=3000.0)])
res.append(ok('돌아가는 경로 대신 곧은 경로', abs(c[0]['path'][1][-1] - 3000) < 60 and c[0]['brg'] < 1))
# 7) 확인 안 된 구간 목록을 읽을 수 있음
res.append(ok('확인 안 된 구간 목록', len(B.unverified()) >= 1))
print(f'{sum(res)}/{len(res)} 통과')
sys.exit(0 if all(res) else 1)
