"""헤드업 키 아이콘 — 블랭키씨 웍스 b 마크(기둥 + 원) 패밀리룩.
b 의 둥근 몸통이 운전대(테두리 + 가운데 허브 + 세 살)가 되고, 오른쪽 위에 파란 블루투스 신호(차와 연결) 강조.
바탕·마크 색과 b 모양은 어나더 팸 등 다른 서비스 아이콘과 같음.
사용: python3 tools/icon.py → ios/App/Assets.xcassets/AppIcon.appiconset/icon.png (+ tools/icon_preview.png)"""
import os, math, json
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 1024; K = 2; W = S * K
BG = (30, 31, 33); MK = (242, 242, 242); BLUE = (76, 141, 255)


def bez(p0, p1, p2, p3, n=60):
    return [((1-t)**3*p0[0] + 3*(1-t)**2*t*p1[0] + 3*(1-t)*t*t*p2[0] + t**3*p3[0],
             (1-t)**3*p0[1] + 3*(1-t)**2*t*p1[1] + 3*(1-t)*t*t*p2[1] + t**3*p3[1]) for t in (i / n for i in range(n + 1))]


def main():
    sc = .27
    w, h = 1600 * sc, 2000 * sc
    tx = (S - w) / 2 + 6; ty = (S - h) / 2 + 8
    P = lambda x, y: ((tx + x * sc) * K, (ty + y * sc) * K)
    stem = bez(P(0, 0), P(300, 0), P(533, 250), P(533, 530)) + [P(533, 2000)] + bez(P(533, 2000), P(220, 2000), P(0, 1780), P(0, 1480))
    cx, cy, r = (tx + 888 * sc) * K, (ty + 1290 * sc) * K, 712 * sc * K

    img = Image.new('RGBA', (W, W), BG + (255,)); d = ImageDraw.Draw(img)
    d.polygon(stem, fill=MK)
    # 운전대: 흰 원 → 안쪽을 비워 테두리만 남기고 허브·살을 다시 채움
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=MK)
    ri = r * .74
    d.ellipse([cx - ri, cy - ri, cx + ri, cy + ri], fill=BG)
    hub = r * .27
    sw = r * .2
    d.rectangle([cx - ri - 4, cy - sw / 2 - r * .04, cx + ri + 4, cy + sw / 2 - r * .04], fill=MK)   # 좌우 살
    d.rectangle([cx - sw / 2, cy, cx + sw / 2, cy + ri + 4], fill=MK)                               # 아래 살
    d.ellipse([cx - hub, cy - hub - r * .04, cx + hub, cy + hub - r * .04], fill=MK)
    d.ellipse([cx - hub * .42, cy - hub * .42 - r * .04, cx + hub * .42, cy + hub * .42 - r * .04], fill=BG)
    # 오른쪽 위 파란 신호 ((•))
    bx, by = W * .80, W * .21
    dot = W * .022
    d.ellipse([bx - dot, by - dot, bx + dot, by + dot], fill=BLUE)
    for k, rr in enumerate((W * .055, W * .092)):
        lw = int(W * .016)
        d.arc([bx - rr, by - rr, bx + rr, by + rr], -50, 50, fill=BLUE, width=lw)
        d.arc([bx - rr, by - rr, bx + rr, by + rr], 130, 230, fill=BLUE, width=lw)
    out = img.convert('RGB').resize((S, S), Image.LANCZOS)
    pd = os.path.join(ROOT, 'ios', 'App', 'Assets.xcassets', 'AppIcon.appiconset')
    out.save(os.path.join(pd, 'icon.png'))
    out.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, 'tools', 'icon_preview.png'))


main()
