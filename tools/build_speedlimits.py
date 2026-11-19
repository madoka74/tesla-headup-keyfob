"""제한속도 데이터 만들기 → ios/Resources/speedlimits.bin (+ speedlimits.json)

자료 우선순위
 1) 국토교통부 표준노드링크 zip (국가교통정보센터에서 받아 GitHub 릴리스 'nodelink'에 올린 파일)
    - 링크 속성 MAX_SPD(최고제한속도), 방향 있는 링크
 2) 없으면 OpenStreetMap 대한민국 자료(Geofabrik)의 maxspeed

파일 형식(리틀 엔디언)
 'SPL1' | u32 칸 수 | 칸 표[칸 수] (u32 key, u32 시작, u32 개수) | 구간[...]
 칸: 0.01도 격자, key = (floor(lat*100)-3300)*1000 + (floor(lon*100)-12400)
 구간 10바이트: i16 lat1, lon1, lat2, lon2 (칸 원점에서 1e-6도 단위) | u8 제한속도 | u8 플래그(1=양방향)
"""
import sys, os, io, json, math, struct, zipfile, glob, datetime, subprocess

OUT = os.path.join(os.path.dirname(__file__), '..', 'ios', 'Resources')
CELL = 0.01
MAXSEG = 0.02  # 한 구간 최대 길이(도) — i16 범위(±0.0327) 안에 들도록

cells = {}  # key -> list of bytes
count = 0


def cell_key(lat, lon):
    return (math.floor(lat * 100) - 3300) * 1000 + (math.floor(lon * 100) - 12400)


def add_seg(a, b, spd, flags):
    """a, b = (lat, lon). 구간 중점이 속한 칸 + 끝점이 걸친 칸에 넣음."""
    global count
    (la1, lo1), (la2, lo2) = a, b
    d = max(abs(la2 - la1), abs(lo2 - lo1))
    if d > MAXSEG:
        n = int(math.ceil(d / MAXSEG))
        prev = a
        for i in range(1, n + 1):
            t = i / n
            p = (la1 + (la2 - la1) * t, lo1 + (lo2 - lo1) * t)
            add_seg(prev, p, spd, flags)
            prev = p
        return
    keys = {cell_key(la1, lo1), cell_key(la2, lo2), cell_key((la1 + la2) / 2, (lo1 + lo2) / 2)}
    for k in keys:
        ky, kx = divmod(k, 1000)
        olat = (ky + 3300) / 100
        olon = (kx + 12400) / 100
        vals = [round((la1 - olat) * 1e6), round((lo1 - olon) * 1e6), round((la2 - olat) * 1e6), round((lo2 - olon) * 1e6)]
        if any(v < -32768 or v > 32767 for v in vals):
            continue
        cells.setdefault(k, []).append(struct.pack('<4hBB', *vals, min(int(spd), 255), flags))
        count += 1


def simplify(pts, tol_m=4.0):
    """더글러스-포이커 단순화 (미터 기준, 근사 평면)."""
    if len(pts) < 3:
        return pts
    lat0 = math.radians(pts[0][0])
    kx = 111320 * math.cos(lat0)
    ky = 110540
    xy = [(p[1] * kx, p[0] * ky) for p in pts]
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        i, j = stack.pop()
        (x1, y1), (x2, y2) = xy[i], xy[j]
        dx, dy = x2 - x1, y2 - y1
        L = dx * dx + dy * dy
        best, bi = 0, -1
        for k in range(i + 1, j):
            px, py = xy[k]
            if L == 0:
                dist = math.hypot(px - x1, py - y1)
            else:
                t = max(0, min(1, ((px - x1) * dx + (py - y1) * dy) / L))
                dist = math.hypot(px - (x1 + t * dx), py - (y1 + t * dy))
            if dist > best:
                best, bi = dist, k
        if best > tol_m and bi > 0:
            keep[bi] = True
            stack += [(i, bi), (bi, j)]
    return [p for p, k in zip(pts, keep) if k]


def add_line(pts, spd, flags):
    pts = simplify(pts)
    for a, b in zip(pts, pts[1:]):
        if a != b:
            add_seg(a, b, spd, flags)


def from_nodelink(zpath):
    import shapefile
    from pyproj import CRS, Transformer
    work = '/tmp/nodelink'
    os.makedirs(work, exist_ok=True)

    def unzip(zf, dest):
        with zipfile.ZipFile(zf) as z:
            z.extractall(dest)
        for inner in glob.glob(os.path.join(dest, '**', '*.zip'), recursive=True):
            sub = inner[:-4]
            os.makedirs(sub, exist_ok=True)
            with zipfile.ZipFile(inner) as z:
                z.extractall(sub)
    unzip(zpath, work)
    shp = [p for p in glob.glob(os.path.join(work, '**', '*.shp'), recursive=True) if 'LINK' in os.path.basename(p).upper()]
    if not shp:
        raise SystemExit('LINK shp 파일을 찾지 못함: ' + str(glob.glob(os.path.join(work, '**', '*'), recursive=True)[:30]))
    path = shp[0]
    prj = path[:-4] + '.prj'
    crs = CRS.from_wkt(open(prj, encoding='utf-8', errors='ignore').read()) if os.path.exists(prj) else CRS.from_epsg(5186)
    tr = Transformer.from_crs(crs, CRS.from_epsg(4326), always_xy=True)
    r = shapefile.Reader(path, encoding='cp949')
    names = [f[0].upper() for f in r.fields[1:]]
    si = names.index('MAX_SPD')
    n = 0
    for sr in r.iterShapeRecords():
        try:
            spd = int(float(sr.record[si] or 0))
        except Exception:
            continue
        if spd <= 0 or spd > 150:
            continue
        pts = [(lat, lon) for lon, lat in (tr.transform(x, y) for x, y in sr.shape.points)]
        add_line(pts, spd, 0)
        n += 1
    return {'source': '국토교통부 표준노드링크', 'file': os.path.basename(zpath), 'links': n}


def osm_speed(v):
    v = (v or '').strip().lower()
    if not v:
        return 0
    if v.isdigit():
        return int(v)
    if v.endswith('mph') and v[:-3].strip().isdigit():
        return round(int(v[:-3].strip()) * 1.609)
    table = {'kr:urban': 50, 'kr:rural': 60, 'kr:motorway': 100, 'kr:living_street': 30}
    return table.get(v, 0)


def from_osm():
    import osmium
    url = 'https://download.geofabrik.de/asia/south-korea-latest.osm.pbf'
    pbf = '/tmp/kr.osm.pbf'
    if not os.path.exists(pbf):
        subprocess.check_call(['curl', '-fsSL', '-o', pbf, url])
    stats = {'ways': 0}

    class H(osmium.SimpleHandler):
        def way(self, w):
            t = w.tags
            if 'highway' not in t:
                return
            spd = osm_speed(t.get('maxspeed'))
            fw = osm_speed(t.get('maxspeed:forward'))
            bw = osm_speed(t.get('maxspeed:backward'))
            if not (spd or fw or bw):
                return
            try:
                pts = [(n.lat, n.lon) for n in w.nodes]
            except Exception:
                return
            oneway = t.get('oneway') in ('yes', '1', 'true') or t.get('highway') in ('motorway', 'motorway_link') or t.get('junction') == 'roundabout'
            if t.get('oneway') == '-1':
                pts = pts[::-1]
                oneway = True
            if fw or bw:
                if fw or spd:
                    add_line(pts, fw or spd, 0)
                if bw or spd:
                    add_line(pts[::-1], bw or spd, 0)
            else:
                add_line(pts, spd, 0 if oneway else 1)
            stats['ways'] += 1
    H().apply_file(pbf, locations=True)
    return {'source': 'OpenStreetMap (ODbL, © OpenStreetMap contributors)', 'ways': stats['ways']}


def write(meta):
    os.makedirs(OUT, exist_ok=True)
    keys = sorted(cells)
    table, body, off = [], [], 0
    for k in keys:
        segs = cells[k]
        table.append(struct.pack('<3I', k, off, len(segs)))
        body.extend(segs)
        off += len(segs)
    with open(os.path.join(OUT, 'speedlimits.bin'), 'wb') as f:
        f.write(b'SPL1' + struct.pack('<I', len(keys)))
        f.write(b''.join(table))
        f.write(b''.join(body))
    meta.update({'segments': off, 'cells': len(keys), 'built': datetime.date.today().isoformat()})
    json.dump(meta, open(os.path.join(OUT, 'speedlimits.json'), 'w'), ensure_ascii=False)
    print(meta, os.path.getsize(os.path.join(OUT, 'speedlimits.bin')) // 1024, 'KB')


if __name__ == '__main__':
    z = sys.argv[1] if len(sys.argv) > 1 and os.path.exists(sys.argv[1]) else None
    meta = from_nodelink(z) if z else from_osm()
    write(meta)
