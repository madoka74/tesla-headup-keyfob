"""과속 카메라 자료 만들기 → ios/Resources/cameras.bin (+ cameras.json)

자료: 공공데이터포털 '전국무인교통단속카메라표준데이터' CSV (https://www.data.go.kr/data/15028200/standard.do)
     GitHub 릴리스 'data'(또는 'nodelink')에 첨부한 .csv 를 씀.

파일 형식(리틀 엔디언): 'CAM4' — ios/App/SpeedGuide.swift 의 CameraFile 설명 참고
 카메라마다 '그 카메라로 들어오는 실제 도로 경로'(접근 경로 조각들, 방향·땅 아래 표시)와
 구간 시점의 '시점→종점 도로 경로'를 담음 (tools/osm_graph.py). 도로에 못 맞춘 카메라는 뺌.
 도로망: OSM_PBF 환경 변수의 OpenStreetMap 한국 파일(.osm.pbf) — 없으면 만들 수 없음

정리 규칙
 - 시점·종점은 설치장소 글자('시점'·'종점')가 코드보다 우선 (코드가 반대로 적힌 자료가 있음)
 - 구간 길이: km 숫자가 보통, 100 이상이면 m로 봄. 이어진 구간(1지점→2지점→3지점)은 한 카메라에 길이가 여럿 → 짧은 짝 먼저
 - 같은 자리(30m 안)·같은 제한속도·같은 종류의 차로별 카메라는 하나로 합침
 - 시점마다 종점을 짝지음: pair_sections 설명 참고
 - 표준데이터에 없는 고속도로 구간단속·이동식 단속함은 extra_sources.py 에서 보탬
 - tools/unverified_sections.json 의 구간(자료엔 있지만 실제로 없다고 보고된 곳)은 구간으로 안 쓰고 시점·종점 일반 카메라로만
"""
import math
import csv, io, sys, os, re, json, struct, datetime, hashlib
from milepost import km_in_text

OUT = os.path.join(os.path.dirname(__file__), '..', 'ios', 'Resources')


def read_rows(path):
    raw = open(path, 'rb').read()
    text = None
    for enc in ('utf-8-sig', 'cp949', 'euc-kr'):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    if text is None:
        text = raw.decode('cp949', errors='replace')
    return list(csv.DictReader(io.StringIO(text)))


def col(row, *keys):
    for k in row:
        kk = (k or '').replace(' ', '')
        if any(key in kk for key in keys):
            return (row[k] or '').strip()
    return ''


def num(v, default=0.0):
    try:
        return float(str(v).replace(',', ''))
    except Exception:
        return default


def dist(a, c):
    mx = 111320 * math.cos(math.radians(a[0]))
    return math.hypot((a[1] - c[1]) * mx, (a[0] - c[0]) * 110540)


def norm_len(v):
    v = num(v)
    if v <= 0:
        return 0.0
    return v * 1000 if v < 100 else v


def arrow(place):
    """설치장소의 '(서울->고양)' → '서울>고양' (없으면 '')"""
    m = re.search(r'([^\s(),:]+)\s*(?:→|->|⟶)\s*([^\s(),:]+)', place or '')
    return f'{m.group(1)}>{m.group(2)}' if m else ''


def toward(place):
    """'…1,2차로(논산방향)', '회덕방향 …' → 가는 쪽 이름 (없으면 '')"""
    m = re.search(r'([가-힣]{2,})(?:IC|JC|JCT|TG)?\s*(?:방향|방면)', place or '')
    return m.group(1) if m else ''


def plausible(a, b, d, text):
    """길이를 모르는 시점·종점 짝이 그럴듯한지: 가는 쪽 이름이 같고, 이정이 적혀 있으면 이정 차이가 직선거리와 맞아야 함.
    아무 근거도 없으면 8km까지만 (엉뚱한 종점과 짝지어 긴 구간 카드가 뜨던 문제를 되풀이하지 않게)"""
    ta, tb = toward(a), toward(b)
    if ta and tb and ta != tb:
        return False
    ka, kb = km_in_text(a), km_in_text(b)
    if ka is not None and kb is not None and ka != kb:      # 같은 이정이 적힌 짝은 잘못 적은 것
        return 0.98 * d - 300 <= abs(ka - kb) * 1000 <= 1.35 * d + 800
    return text == 0 or bool(ta and tb) or d <= 8000


def pair_sections(cams):
    """구간 시점마다 종점 후보를 그럴듯한 순서로 → s['end_cands'] (첫째가 s['end_cam']), 짝지은 시점 수

    - 제한속도가 같아야 함. 길이를 둘 다 알면 차이가 150m(또는 10%) 안이어야 함
    - 길이를 하나라도 모르면 도로 이름이나 '(가→나)' 글자가 같은 종점만
      (12/26 기록: 길이가 빈 권율대로 시점이 다른 도로인 내부순환로 종점과 짝지어져 3.7km 구간이 8.6km로 늘었음)
    - 도로 이름이 달라도 길이를 둘 다 알고 150m 안으로 같으면 됨 (터널 앞뒤로 도로 이름이 바뀌는 곳)
    - 순서: '(가→나)' 글자가 반대면 뺌, 길이가 거의 같은 것·같은 도로·글자가 같은 것 먼저
    """
    ends = [c for c in cams if c['sec'] == 4]
    n = 0
    for s in (c for c in cams if c['sec'] == 2):
        L, sa, cand = s['L'], arrow(s['place']), []
        s['L0'] = L                     # 자료에 적힌 길이 (모르면 0)
        Ls = sorted(s.get('Ls') or ([L] if L > 0 else [0.0]))
        for e in ends:
            if e['lim'] != s['lim']:
                continue
            # 길이가 여럿 적힌 카메라(이어진 구간)는 가장 잘 맞는 길이끼리
            eLs = sorted(e.get('Ls') or ([e['L']] if e['L'] > 0 else [0.0]))
            L, eL = min(((x, y) for x in Ls for y in eLs), key=lambda t: (abs(t[0] - t[1]) if t[0] and t[1] else 0, t))
            d = dist(s['p'], e['p'])
            both = L > 0 and eL > 0
            same = bool(s['road'] and e['road'] and norm_road(s['road']) == norm_road(e['road']))
            if not 300 < d <= (max(L, eL) * 1.12 if L > 0 or eL > 0 else 20000):
                continue
            dl = abs(eL - L) if both else 0.0
            if both and dl > max(150, 0.1 * L):
                continue
            ea = arrow(e['place'])
            if not same and not (both and dl <= 150) and not (sa and sa == ea):
                continue
            if sa and ea and sa == '>'.join(reversed(ea.split('>'))):
                continue                # 반대 방향 종점
            text = 0 if sa and sa == ea else 1
            if not both and not plausible(s['place'], e['place'], d, text):
                continue
            near = abs(d - 0.95 * L) if L > 0 else d
            cand.append(((text, 0 if same else 1, round(dl / 50), round(L / 1000) if len(Ls) > 1 else 0, near), e, L or eL))
        L = s['L0']
        if not any(k[1] == 0 for k, _, _ in cand) and L <= 0:
            # 같은 도로 종점이 없고 길이도 모르면, 종점 쪽 길이가 직선거리와 거의 맞는 것만 (이순신대교 ↔ 이순신대로)
            for e in ends:
                d = dist(s['p'], e['p'])
                if e['lim'] == s['lim'] and e['L'] > 0 and 0.85 * e['L'] <= d <= 1.06 * e['L'] \
                        and not (sa and arrow(e['place']) and sa != arrow(e['place'])):
                    cand.append(((2, 2, 0, 0, abs(d - 0.95 * e['L'])), e, e['L']))
        cand.sort(key=lambda x: x[0])
        if cand:
            s['end_cands'] = [e for _, e, _ in cand[:6]]
            s['end_wants'] = [w for _, _, w in cand[:6]]      # 종점 후보마다 기대하는 길이 (모르면 0)
            s['end_cam'] = s['end_cands'][0]
            s['sure'] = bool(s['L0'] and s['end_cam']['L'] and cand[0][0][2] <= 3)   # 양쪽 길이가 서로 맞음
            s['end_raw'] = s['end_cam']['p']
            s['L'] = max(s['end_wants'][0], dist(s['p'], s['end_raw']))
            n += 1
        if len(Ls) > 1:
            s['L0'] = Ls[0]             # 종점을 못 찾으면 가장 짧은 구간만
    return n


def norm_road(r):
    return (r or '').replace(' ', '')


def unverified():
    """tools/unverified_sections.json: 자료에는 있지만 실제로 없다고 확인·보고된 구간 → 관리번호 집합"""
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'unverified_sections.json'), encoding='utf-8') as f:
        return {i for x in json.load(f)['sections'] for i in x['start'] + x['end']}


def main(paths):
    cams, skipped, names, dates = [], 0, set(), set()
    for path in paths:
        rows = read_rows(path)
        if rows:
            names.update(rows[0].keys())
        for r in rows:
            lat, lon = num(col(r, '위도')), num(col(r, '경도'))
            spd = int(num(col(r, '제한속도')))
            kind = col(r, '단속구분')
            if not (33 <= lat <= 39 and 124 <= lon <= 132) or spd <= 0 or spd > 150:
                skipped += 1
                continue
            codes = {c.strip().lstrip('0') for c in kind.split('+') if c.strip()}
            # 단속구분: 1 속도, 2 신호, 3 통행위반, 4 불법주정차, 99 기타 / 보호구역구분: 1 노인, 2 어린이, 99 기타
            # - 속도(1)가 들어 있는 것: 씀
            # - 신호(2)만: 제한 50 이상 큰길·보호구역 아님만 씀 — 서울 큰길 교차로 카메라는 실제로 과속도 찍는 다기능이
            #   많은데 자료엔 '신호'로만 적힌 경우가 많음(v0.9.1 실차에서 형선이 '있는데 안 뜸'으로 표시한 곳들).
            #   제한 30·40 신호 카메라(골목 옆 교차로·보호구역)는 뺌 (v0.9.2 실차: '없는데 뜸'으로 표시한 곳들)
            #   단, 어린이 보호구역의 제한 30 신호 카메라는 씀 — 보호구역 카메라는 대부분 과속도 찍는 다기능
            #   (v1.0.2 실차: 양재초교·천사유치원·양재도서관 앞 '있는데 안 뜸' 표시. v1.0.0부터 도로 경로로만 잡아 골목 옆 오알림은 줄었음)
            # - 99(기타)는 구간단속(시점·종점 칸이나 설치장소 글자)과 고속도로·제한 80 이상만
            #   (v1.0.36까지는 칸만 봐서 세종포천·수원광명·남해 등 글자로만 적힌 고속도로 시점·종점이 통째로 빠졌음)
            pos0 = col(r, '단속구간위치구분', '구간위치').strip()
            zone0 = col(r, '보호구역구분').strip().lstrip('0')
            place0 = col(r, '설치장소')
            if codes and kind.strip().isdigit() or '+' in kind:
                ok = '1' in codes or ('99' in codes and (pos0 or '시점' in place0 or '종점' in place0
                                                         or '고속' in col(r, '도로종류') or spd >= 80)) or ('2' in codes and spd >= 50 and zone0 not in ('1', '2')) \
                    or ('2' in codes and zone0 == '2' and 0 < spd <= 30)
                if not ok:
                    skipped += 1
                    continue
                signal_only = '1' not in codes and '2' in codes
            else:
                signal_only = False
            if '주정차' in kind or ('신호' in kind and '과속' not in kind and '속도' not in kind):
                skipped += 1
                continue
            d0 = col(r, '데이터기준일자').replace('.', '-').replace('/', '-')[:10]
            if len(d0) == 10 and d0[:2] == '20':
                dates.add(d0)
            road = col(r, '도로종류')
            place = col(r, '설치장소')
            hw = ('고속' in road or road in ('1', '01') or spd >= 100)
            pos = col(r, '단속구간위치구분', '구간위치')
            sec = 0
            if '시점' in place:
                sec = 2
            elif '종점' in place:
                sec = 4
            elif '시점' in pos or pos in ('1', '01'):
                sec = 2
            elif '종점' in pos or pos in ('2', '02'):
                sec = 4
            zone = col(r, '보호구역구분').strip().lstrip('0')
            L = norm_len(col(r, '과속단속구간길이', '구간길이')) if sec else 0.0
            cams.append(dict(ids={col(r, '관리번호')}, p=(lat, lon), lim=spd, hw=hw, sec=sec, zone=zone, L=L, Ls={L} if L > 0 else set(),
                             road=col(r, '도로노선명'), no=col(r, '도로노선번호') if '고속' in road else '', end=None, place=place))
    # 차로별 중복 합치기 (30m 안, 같은 제한속도·종류)
    cams.sort(key=lambda c: c['p'])
    merged = []
    for c in cams:
        dup = None
        for m in merged[-40:]:
            # 같은 번호의 같은 시점·종점이 기관마다 조금 다른 좌표로 두 번 있으면 150m까지
            near = 150 if c['sec'] and m['ids'] & c['ids'] else 30
            if m['lim'] == c['lim'] and m['sec'] == c['sec'] and dist(m['p'], c['p']) < near:
                dup = m
                break
        if dup:
            dup['L'] = max(dup['L'], c['L'])
            dup['Ls'] = dup['Ls'] | c['Ls']
            dup['ids'] |= c['ids']
            if dist(dup['p'], c['p']) >= 30:
                dup.setdefault('alt', []).append((c['p'], c['road']))    # 도로에 못 맞추면 다음 좌표로
        else:
            merged.append(c)
    cams = merged
    # 시점 ↔ 종점 짝짓기 (원래 좌표로). 마지막 고르기는 도로 경로 길이로 osm_graph.build 가 함
    paired = pair_sections(cams)
    unv = unverified()
    for c in cams:
        c['unverified'] = bool(c['sec'] and c['ids'] & unv)
    # OpenStreetMap: 공공데이터에 없는 카메라 보태기 + 도로망에서 접근 경로·구간 경로 만들기
    pbf = os.environ.get('OSM_PBF', '')
    osm_added = osm_total = matched = npaths = 0
    if pbf and os.path.exists(pbf):
        import osm_match, osm_graph, extra_sources
        # 표준데이터에 없는 고속도로 구간단속(도로공사)과 이동식 단속함(시도경찰청)
        mp = extra_sources.load(pbf, cams)
        ex = extra_sources.add_sections(cams, mp, dist)
        print('도로공사 구간단속:', ex)
        extra, osm_total = osm_match.osm_cameras(pbf, cams)
        for c in extra:
            c.setdefault('zone', '')
        cams += extra
        osm_added = len(extra)
        mob, how = extra_sources.mobile(cams, mp, dist)
        cams += mob                          # 맨 뒤 (제한속도를 앞의 고정식에서 빌리므로)
        print('이동식 단속함:', len(mob), how)
        g = osm_graph.load(pbf, cams)
        print(f'도로망: 점 {len(g.pos)} 길 {len(g.ways)}')
        matched, npaths = osm_graph.build(g, cams)
        print(f'OSM: 과속 카메라 {osm_total}곳 중 {osm_added}곳 보탬, 도로에 맞춘 카메라 {matched}/{len(cams)}, '
              f'방향 모름 {sum(1 for c in cams if c.get("ambiguous") or (c.get("dirs") and len(c["dirs"]) > 1))}, '
              f'구간 경로 {npaths}/{sum(1 for c in cams if c["sec"] == 2)}')
        for la, lo in [(37.46387, 127.0406), (37.526364, 126.840346), (37.462129, 126.632458), (37.505433, 127.011123)]:
            for c in cams:
                if dist(c['p'], (la, lo)) < 40:
                    print('  확인', c['p'], c['lim'], c['sec'], c.get('road'), '방향', len(c.get('dirs') or []), '조각', len(c.get('corr') or []),
                          '경로', round(c['path'][1][-1]) if c.get('path') else '-', '땅아래' if c.get('under') else '')
    # 확인 안 된 구간: 긴 구간 카드 대신 시점·종점에서 짧은 일반 카드만 (방향은 구간 경로에서 이미 정함)
    for c in cams:
        if c.get('unverified'):
            c['sec'], c['L'], c['path'], c['end_cam'] = 0, 0.0, None, None
    # 쓰기
    recs, segs, paths, pts = [], [], [], []
    no_corr = 0
    for c in cams:
        corr = c.get('corr') or []
        if not corr:
            no_corr += 1
            continue                       # 도로에 못 맞춘 카메라는 뺌 (어느 길 카메라인지 모름)
        sx, sy = c['snap']
        m = 111320 * math.cos(math.radians(sx))
        seg0 = len(segs)
        for (A, dA, B, dB, under) in corr:
            q = lambda P: (int(round((P[1] - sy) * m * 4)), int(round((P[0] - sx) * 110540 * 4)))
            ax, ay = q(A); bx, by = q(B)
            if max(abs(ax), abs(ay), abs(bx), abs(by)) > 32000:
                continue
            segs.append((ax, ay, bx, by, int(round(max(-32000, min(32000, dA)))), int(round(max(-32000, min(32000, dB)))), 1 if under else 0))
        pidx = 0xFFFFFFFF
        if c.get('path'):
            pp, cum = c['path']
            pidx = len(paths)
            paths.append((len(pts), len(pp), float(cum[-1])))
            for P, d in zip(pp, cum):
                pts.append((round(P[0] * 1e6), round(P[1] * 1e6), int(round(d * 10))))
        e = c.get('end_cam')
        el, eo = (round(e['snap'][0] * 1e6), round(e['snap'][1] * 1e6)) if e is not None and e.get('snap') else (0, 0)
        flags = ((1 if c['hw'] else 0) | c['sec'] | (8 if c.get('osm') else 0) | (16 if len(c.get('dirs') or []) == 1 else 0)
                 | (32 if c.get('under') else 0) | (64 if c.get('zone') in ('1', '2', '3') else 0) | (128 if c.get('mobile') else 0))
        brg = 0xFFFF if c.get('brg') is None else int(round(c['brg'])) % 360
        recs.append([round(sx * 1e6), round(sy * 1e6), c['lim'], flags, int(min(c['L'], 65535)), seg0, len(segs) - seg0, brg, el, eo, pidx])
    order = sorted(range(len(recs)), key=lambda i: (recs[i][0], recs[i][1]))
    recs = [recs[i] for i in order]
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, 'cameras.bin'), 'wb') as f:
        f.write(b'CAM4' + struct.pack('<IIII', len(recs), len(segs), len(paths), len(pts)))
        for r in recs:
            f.write(struct.pack('<iiBBHIHHiiI', *r))
        for sg in segs:
            f.write(struct.pack('<hhhhhhB', *sg))
        for pa in paths:
            f.write(struct.pack('<IIf', *pa))
        for pt in pts:
            f.write(struct.pack('<iiI', *pt))
    print(f'기록: 카메라 {len(recs)} (도로 못 맞춰 뺀 것 {no_corr}), 조각 {len(segs)}, 구간 경로 {len(paths)} 점 {len(pts)}, '
          f'파일 {os.path.getsize(os.path.join(OUT, "cameras.bin")) // 1024}KB')
    recs = [tuple(r) for r in recs]
    starts = sum(1 for r in recs if r[3] & 2)
    meta = {'source': '전국무인교통단속카메라표준데이터', 'format': 'CAM4', 'cameras': len(recs), 'skipped': skipped,
            'highway': sum(1 for r in recs if r[3] & 1), 'sectionStart': starts,
            'sectionEnd': sum(1 for r in recs if r[3] & 4), 'sectionPaired': paired, 'sectionPaths': len(paths),
            'osmAdded': osm_added, 'mobile': sum(1 for r in recs if r[3] & 128), 'exSections': sum(1 for c in cams if c['sec'] == 2 and c.get('ex') and c.get('path')), 'roadMatched': matched, 'segments': len(segs),
            'built': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%MZ'),  # 같은 날 다시 만들어도 새 것으로 보이게 시각까지
            'dataDate': max(dates) if dates else '',
            'size': os.path.getsize(os.path.join(OUT, 'cameras.bin')),
            'sha256': hashlib.sha256(open(os.path.join(OUT, 'cameras.bin'), 'rb').read()).hexdigest()}
    json.dump(meta, open(os.path.join(OUT, 'cameras.json'), 'w'), ensure_ascii=False)
    print(meta)
    print('열 이름:', sorted(n for n in names if n))
    if not recs:
        raise SystemExit('카메라를 하나도 읽지 못함 — CSV 열 이름을 확인해야 함')


if __name__ == '__main__':
    main([p for p in sys.argv[1:] if p.lower().endswith('.csv')])
