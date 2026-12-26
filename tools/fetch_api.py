"""공공데이터포털 오픈API로 '전국무인교통단속카메라표준데이터' 전체를 받아 CSV로 저장

 사용: DATA_GO_KR_KEY=... python3 tools/fetch_api.py 저장할.csv
 - 키는 포털의 인코딩/디코딩 키 어느 쪽이든 됨 (인코딩 키면 풀어서 씀)
 - CSV 열 이름은 포털에서 내려받는 표준데이터 CSV와 같게 씀 → tools/build_cameras.py 가 그대로 읽음
 - 받은 개수가 너무 적으면(30,000 미만) 실패로 끝냄 → 워크플로가 릴리스 CSV로 대신 만듦
"""
import csv, json, os, sys, time, urllib.parse, urllib.request

URL = 'http://api.data.go.kr/openapi/tn_pubr_public_unmanned_traffic_camera_api'
ROWS = 1000
MIN_TOTAL = 30000

# API 영문 항목 → 표준데이터 CSV 열 이름
FIELDS = [
    ('mnlssRegltCameraManageNo', '무인교통단속카메라관리번호'),
    ('ctprvnNm', '시도명'),
    ('signguNm', '시군구명'),
    ('roadKnd', '도로종류'),
    ('roadRouteNo', '도로노선번호'),
    ('roadRouteNm', '도로노선명'),
    ('roadRouteDrc', '도로노선방향'),
    ('rdnmadr', '소재지도로명주소'),
    ('lnmadr', '소재지지번주소'),
    ('latitude', '위도'),
    ('longitude', '경도'),
    ('itlpc', '설치장소'),
    ('regltSe', '단속구분'),
    ('lmttVe', '제한속도'),
    ('regltSctnLcSe', '단속구간위치구분'),
    ('ovrspdRegltSctnLt', '과속단속구간길이'),
    ('prtcareaType', '보호구역구분'),
    ('installationYear', '설치연도'),
    ('institutionNm', '관리기관명'),
    ('phoneNumber', '관리기관전화번호'),
    ('referenceDate', '데이터기준일자'),
    ('insttCode', '제공기관코드'),
    ('insttNm', '제공기관명'),
]


def page(key, no):
    q = urllib.parse.urlencode({'serviceKey': key, 'pageNo': no, 'numOfRows': ROWS, 'type': 'json'})
    last = None
    for attempt in range(6):
        try:
            with urllib.request.urlopen(URL + '?' + q, timeout=60) as r:
                j = json.loads(r.read().decode('utf-8'))
            head = j.get('response', j).get('header', {})
            if head.get('resultCode') not in ('00', '0'):
                raise RuntimeError(f"결과 코드 {head.get('resultCode')} {head.get('resultMsg')}")
            body = j.get('response', j)['body']
            items = body.get('items') or []
            if isinstance(items, dict):
                items = items.get('item') or []
            if isinstance(items, dict):
                items = [items]
            return int(body.get('totalCount') or 0), items
        except Exception as e:
            last = e
            msg = str(e).replace(key, '<키>')
            print(f'  {no}쪽 실패 ({attempt + 1}/6): {msg}')
            time.sleep(3 + attempt * 5)
    raise SystemExit(f'{no}쪽을 받지 못함')


def main(out):
    key = urllib.parse.unquote(os.environ.get('DATA_GO_KR_KEY', '').strip())
    if not key:
        raise SystemExit('DATA_GO_KR_KEY 없음')
    total, rows = page(key, 1)
    pages = (total + ROWS - 1) // ROWS
    print(f'전체 {total}건, {pages}쪽')
    for no in range(2, pages + 1):
        _, items = page(key, no)
        rows += items
    # 같은 관리번호가 두 쪽에 걸쳐 나오는 경우 대비
    seen, uniq = set(), []
    for r in rows:
        # 구간 위치(시점·종점)·길이까지 같아야 같은 줄. 이어진 구간의 가운데 카메라는 한 번호로 종점·시점 두 줄이 있음
        # (v1.0.36까지는 이걸 안 봐서 이런 종점 줄이 빠졌음)
        k = (r.get('mnlssRegltCameraManageNo'), r.get('latitude'), r.get('longitude'), r.get('lmttVe'), r.get('regltSe'),
             r.get('regltSctnLcSe'), r.get('ovrspdRegltSctnLt'))
        if k in seen:
            continue
        seen.add(k)
        uniq.append(r)
    if len(uniq) < MIN_TOTAL:
        raise SystemExit(f'받은 건수가 너무 적음: {len(uniq)} (전체 {total})')
    with open(out, 'w', newline='', encoding='utf-8-sig') as f:
        w = csv.writer(f)
        w.writerow([k for _, k in FIELDS])
        for r in uniq:
            w.writerow([(r.get(e) or '').strip() if isinstance(r.get(e), str) else (r.get(e) or '') for e, _ in FIELDS])
    dates = sorted({r.get('referenceDate') or '' for r in uniq} - {''})
    print(f'저장: {out} — {len(uniq)}건, 기준일 {dates[0] if dates else "-"} ~ {dates[-1] if dates else "-"}')


if __name__ == '__main__':
    main(sys.argv[1])
