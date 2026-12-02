"""주행 기록(drive-v*.txt) → 시뮬레이션 다시 돌리기 자료(sim/replays/*.csv)
열: t(초), 위도, 경도, 정확도, 방향, 속도(km/h), 출처(c 차 / p 폰 / n 없음), 터널(1: 기록에 [터널] 표시)
사용: python3 tools/log_to_replay.py drive-v1.0.0.txt "설명" > sim/replays/날짜-이름.csv
"""
import re
import sys

L = open(sys.argv[1], encoding='utf-8', errors='replace').read().splitlines()
rx = re.compile(r'^(\d\d):(\d\d):(\d\d) 위치\((차|폰|없음)\)(\[터널\])? (?:([\d.]+),([\d.]+) ±(\d+)(?: 앞당김\d+)?|없음) 방향 (\S+) 속도 (\S+)')
out = []
day, prev = 0, None
for l in L:
    m = rx.match(l)
    if not m:
        continue
    h, mi, s = map(int, m.group(1, 2, 3))
    t = h * 3600 + mi * 60 + s + day
    if prev is not None and t < prev - 3600:     # 자정 넘김·다음 날 기록
        day += 86400
        t += 86400
    prev = t
    src = {'차': 'c', '폰': 'p', '없음': 'n'}[m.group(4)]
    tun = '1' if m.group(5) else '0'
    sp = '' if m.group(10) == '-' else m.group(10)
    crs = '' if m.group(9) == '-' else m.group(9)
    if src == 'n':
        out.append(f"{t},,,,,{sp},n,{tun}")
    else:
        out.append(f"{t},{m.group(6)},{m.group(7)},{m.group(8)},{crs},{sp},{src},{tun}")
print("# t,lat,lon,acc,course,speed,src,tunnel  (" + (sys.argv[2] if len(sys.argv) > 2 else '') + ")")
print("\n".join(out))
