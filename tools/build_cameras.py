"""과속 카메라 자료 만들기 → ios/Resources/cameras.bin (+ cameras.json)

자료: 공공데이터포털 '전국무인교통단속카메라표준데이터' CSV (https://www.data.go.kr/data/15028200/standard.do)
     GitHub 릴리스 'data'(또는 'nodelink')에 첨부한 .csv 를 씀.

파일 형식(리틀 엔디언): 'CAM3' | u32 개수 | 기록[개수] (위도 오름차순)
 기록 24바이트: i32 위도*1e6, i32 경도*1e6 (도로에 맞춘 위치), u8 제한속도,
               u8 플래그(1 고속도로, 2 구간단속 시작, 4 구간단속 끝, 8 OSM에서 보탠 카메라, 16 일방통행 도로 — 방향이 진행 방향,
                  32 지하차도·고가·층이 다른 도로 위 — 바로 옆 땅 위 도로와 헷갈리지 않게 옆 거리를 좁게,
                  64 보호구역(어린이·노인) 카메라 — 도로에 못 맞췄으면 옆 거리를 좁게),
               u16 구간 길이(m, 모르면 0), i32 짝지은 종점 위도*1e6, i32 종점 경도*1e6 (없으면 0),
               u16 도로 방향(일방통행 0~359°, 양방향 0~179°, 모르면 0xFFFF), u8 원래 좌표에서 옮긴 거리(m), u8 0
 도로 맞추기: OSM_PBF 환경 변수에 OpenStreetMap 한국 파일(.osm.pbf)이 있으면 tools/osm_match.py 로 (없으면 방향 모름)

정리 규칙
 - 시점·종점은 설치장소 글자('시점'·'종점')가 코드보다 우선 (코드가 반대로 적힌 자료가 있음)
 - 구간 길이: km 숫자가 보통, 100 이상이면 m로 봄
 - 같은 자리(30m 안)·같은 제한속도·같은 종류의 차로별 카메라는 하나로 합침
 - 시점마다 종점을 짝지음: 제한속도 같고, 직선거리 300m~길이×1.12, 길이 값이 비슷하고(±10%·150m), 도로 이름이 같은 것을 우선
   길이가 없으면 같은 도로 이름의 20km 안 종점 중 가장 가까운 것. 길이는 max(자료 길이, 직선거리)
"""
import math
import csv, io, sys, os, json, struct, datetime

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


def main(paths):
    cams, skipped, names = [], 0, set()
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
            # - 99(기타)는 구간단속(시점·종점 표시가 있는 것)만
            pos0 = col(r, '단속구간위치구분', '구간위치').strip()
            zone0 = col(r, '보호구역구분').strip().lstrip('0')
            if codes and kind.strip().isdigit() or '+' in kind:
                ok = '1' in codes or ('99' in codes and pos0) or ('2' in codes and spd >= 50 and zone0 not in ('1', '2'))
                if not ok:
                    skipped += 1
                    continue
                signal_only = '1' not in codes and '2' in codes
            else:
                signal_only = False
            if '주정차' in kind or ('신호' in kind and '과속' not in kind and '속도' not in kind):
                skipped += 1
                continue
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
            cams.append(dict(p=(lat, lon), lim=spd, hw=hw, sec=sec, zone=zone, L=norm_len(col(r, '과속단속구간길이', '구간길이')) if sec else 0.0,
                             road=col(r, '도로노선명'), end=None))
    # 차로별 중복 합치기 (30m 안, 같은 제한속도·종류)
    cams.sort(key=lambda c: c['p'])
    merged = []
    for c in cams:
        dup = None
        for m in merged[-40:]:
            if m['lim'] == c['lim'] and m['sec'] == c['sec'] and dist(m['p'], c['p']) < 30:
                dup = m
                break
        if dup:
            dup['L'] = max(dup['L'], c['L'])
        else:
            merged.append(c)
    cams = merged
    # OpenStreetMap: 공공데이터에 없는 카메라 보태기 + 모든 카메라를 실제 도로에 맞추기
    pbf = os.environ.get('OSM_PBF', '')
    osm_added = osm_total = matched = 0
    if pbf and os.path.exists(pbf):
        import osm_match
        extra, osm_total = osm_match.osm_cameras(pbf, cams)
        cams += extra
        osm_added = len(extra)
        matched = osm_match.match(cams, pbf)
        print(f'OSM: 과속 카메라 {osm_total}곳 중 {osm_added}곳 보탬, 도로에 맞춘 카메라 {matched}/{len(cams)}, '
              f'분리 도로라 방향 모름 {sum(1 for c in cams if c.get("ambiguous"))}')
        # 실제 주행에서 문제됐던 자리 확인용
        for la, lo in [(37.46387, 127.0406), (37.504725, 127.013629), (37.506675, 127.000436), (37.519222, 126.994236),
                       (37.516737, 126.974716), (37.517753, 126.991476), (37.524213, 126.955229), (37.506039, 127.002665)]:
            for c in cams:
                if dist(c['p'], (la, lo)) < 15:
                    print('  확인', c['p'], c['lim'], c.get('road'), '→', c.get('way'), c.get('cls'), round(c.get('brg') or -1), '일방' if c.get('oneway') else '', '층다름' if c.get('grade') else '', '방향모름' if c.get('ambiguous') else '', round(c['off']))
    for c in cams:
        c.setdefault('snap', c['p']); c.setdefault('brg', None); c.setdefault('off', 0.0)
    # 시점 ↔ 종점 짝짓기
    ends = [c for c in cams if c['sec'] == 4]
    paired = 0
    for s in (c for c in cams if c['sec'] == 2):
        L = s['L']
        cand = [e for e in ends if e['lim'] == s['lim'] and 300 < dist(s['p'], e['p']) <= max(L, e['L'], 1) * 1.12
                and (L <= 0 or e['L'] <= 0 or abs(e['L'] - L) <= max(150, 0.1 * L))]
        if s['road']:
            cand = [e for e in cand if e['road'] == s['road']] or cand
        if not cand and L <= 0 and s['road']:
            cand = [e for e in ends if e['lim'] == s['lim'] and e['road'] == s['road'] and 300 < dist(s['p'], e['p']) <= 20000]
        if cand:
            target = L * 0.95 if L > 0 else 0
            e = min(cand, key=lambda e: abs(dist(s['p'], e['p']) - target))
            s['end'] = e['snap']
            s['L'] = max(L, dist(s['p'], e['p']))
            paired += 1
    recs = []
    for c in cams:
        flags = (1 if c['hw'] else 0) | c['sec'] | (8 if c.get('osm') else 0) | (16 if c.get('oneway') else 0) | (32 if c.get('grade') else 0) | (64 if c.get('zone') in ('1', '2', '3') else 0)
        el, eo = (round(c['end'][0] * 1e6), round(c['end'][1] * 1e6)) if c['end'] else (0, 0)
        brg = 0xFFFF if c['brg'] is None else int(round(c['brg'])) % 360
        recs.append((round(c['snap'][0] * 1e6), round(c['snap'][1] * 1e6), c['lim'], flags, int(min(c['L'], 65535)), el, eo,
                     brg, int(min(255, round(c['off']))), 0))
    recs.sort()
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, 'cameras.bin'), 'wb') as f:
        f.write(b'CAM3' + struct.pack('<I', len(recs)))
        for r in recs:
            f.write(struct.pack('<iiBBHiiHBB', *r))
    starts = sum(1 for r in recs if r[3] & 2)
    meta = {'source': '전국무인교통단속카메라표준데이터', 'cameras': len(recs), 'skipped': skipped,
            'highway': sum(1 for r in recs if r[3] & 1), 'sectionStart': starts,
            'sectionEnd': sum(1 for r in recs if r[3] & 4), 'sectionPaired': paired,
            'osmAdded': osm_added, 'roadMatched': matched,
            'built': datetime.date.today().isoformat()}
    json.dump(meta, open(os.path.join(OUT, 'cameras.json'), 'w'), ensure_ascii=False)
    print(meta)
    print('열 이름:', sorted(n for n in names if n))
    if not recs:
        raise SystemExit('카메라를 하나도 읽지 못함 — CSV 열 이름을 확인해야 함')


if __name__ == '__main__':
    main([p for p in sys.argv[1:] if p.lower().endswith('.csv')])
