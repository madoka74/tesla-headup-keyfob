"""과속 카메라 자료 만들기 → ios/Resources/cameras.bin (+ cameras.json)

자료: 공공데이터포털 '전국무인교통단속카메라표준데이터' CSV (https://www.data.go.kr/data/15028200/standard.do)
     GitHub 릴리스 'data'(또는 'nodelink')에 첨부한 .csv 를 씀.

파일 형식(리틀 엔디언): 'CAM1' | u32 개수 | 기록[개수] (위도 오름차순)
 기록 12바이트: i32 위도*1e6, i32 경도*1e6, u8 제한속도, u8 플래그(1 고속도로, 2 구간단속 시작, 4 구간단속 끝), u16 구간 길이(m)
"""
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


def main(paths):
    recs, skipped, names = [], 0, set()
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
            if codes and codes <= {'3', '4'}:
                skipped += 1        # 주정차·기타 단속 전용(코드 3·4)
                continue
            if '주정차' in kind or ('신호' in kind and '과속' not in kind and '속도' not in kind):
                skipped += 1
                continue
            road = col(r, '도로종류')
            flags = 1 if ('고속' in road or road in ('1', '01') or spd >= 100) else 0
            pos = col(r, '단속구간위치구분', '구간위치')
            if '시점' in pos or pos in ('1', '01'):
                flags |= 2
            elif '종점' in pos or pos in ('2', '02'):
                flags |= 4
            length = num(col(r, '과속단속구간길이', '구간길이'))
            if 0 < length < 50:     # km로 적힌 경우
                length *= 1000
            recs.append((round(lat * 1e6), round(lon * 1e6), spd, flags, int(min(max(length, 0), 65535))))
    recs = sorted(set(recs))
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, 'cameras.bin'), 'wb') as f:
        f.write(b'CAM1' + struct.pack('<I', len(recs)))
        for r in recs:
            f.write(struct.pack('<iiBBH', *r))
    meta = {'source': '전국무인교통단속카메라표준데이터', 'cameras': len(recs), 'skipped': skipped,
            'highway': sum(1 for r in recs if r[3] & 1), 'section': sum(1 for r in recs if r[3] & 6),
            'built': datetime.date.today().isoformat()}
    json.dump(meta, open(os.path.join(OUT, 'cameras.json'), 'w'), ensure_ascii=False)
    print(meta)
    print('열 이름:', sorted(n for n in names if n))
    if not recs:
        raise SystemExit('카메라를 하나도 읽지 못함 — CSV 열 이름을 확인해야 함')


if __name__ == '__main__':
    main([p for p in sys.argv[1:] if p.lower().endswith('.csv')])
