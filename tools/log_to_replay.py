import re,sys
L=open(sys.argv[1]).read().splitlines()
rx=re.compile(r'^(\d\d):(\d\d):(\d\d) 위치\((차|폰|없음)\) (?:([\d.]+),([\d.]+) ±(\d+)|없음) 방향 (\S+) 속도 (\S+)')
out=[]; seen=set()
for l in L:
    m=rx.match(l)
    if not m: continue
    h,mi,s=map(int,m.group(1,2,3)); t=h*3600+mi*60+s
    if t<12*3600: t+=86400
    src=m.group(4)
    sp='' if m.group(9)=='-' else m.group(9)
    crs='' if m.group(8)=='-' else m.group(8)
    if src=='없음': out.append(f"{t},,,,,{sp}")
    else: out.append(f"{t},{m.group(5)},{m.group(6)},{m.group(7)},{crs},{sp}")
print("# t,lat,lon,acc,course,speed  ("+sys.argv[2]+")")
print("\n".join(out))
