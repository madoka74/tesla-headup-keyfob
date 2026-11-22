# 사용: python3 tools/layout_check.py — ios/App/MainView.swift ClusterLayout·Themes.swift 링 계산을 옮겨 둔 것. 배치를 바꾸면 여기도 같이 고치고 "총 문제 0" 확인
# ClusterLayout(Swift)와 같은 계산으로 모든 테마·기기·방향의 겹침과 여백을 검사
import math, itertools
DEV = {  # 이름: (W,H, top,bottom) 세로 기준
 'iPhone 16 Pro':(402,874,62,34), 'iPhone 16 Pro Max':(440,956,62,34), 'iPhone 15/16':(393,852,59,34),
 'iPhone 13 mini':(375,812,50,34), 'iPhone SE':(375,667,20,0)}
EDGE=14; PEEK=6; PILLH=44; ICON=44
def R(x,y,w,h,name,kind='box'): return dict(x=x,y=y,w=w,h=h,n=name,k=kind)
def ov(a,b):
    return min(a['x']+a['w'],b['x']+b['w'])-max(a['x'],b['x'])>0.5 and min(a['y']+a['h'],b['y']+b['h'])-max(a['y'],b['y'])>0.5
def layout(W,H,ins,land):
    L={}
    if not land:
        top,bottom=ins['t'],H-ins['b']; size=min(W-28,420); gap=22
        bh=bottom-top-ICON-PILLH-size-gap*3
        if bh<230: size-=230-bh; bh=230
        side=round(W*0.23); bt=top+ICON+gap+PILLH/2
        body=(side,bt,W-2*side,bh); album=((W-size)/2,bt+bh+PILLH/2+gap,size,size)
        iy=top+ICON/2; icons=[(W-34,iy),(W-76,iy),(W-118,iy)]
        temp=(12,iy-22,96,44)
        peeks=[(0,top+8,PEEK,140),(W-PEEK,top+8,PEEK,140)]
        L['region']=(0,top,W,bottom-top)
    else:
        m=14; bh=H-2*m-PILLH
        sideIn=max(ins['l'],ins['r'],EDGE-8)+8; bwMax=W-2*(sideIn+17+104)
        a=min(bh-60,bwMax-120); bw=min(a+230,bwMax)
        body=((W-bw)/2,m+PILLH/2,bw,bh); album=((W-a)/2,body[1]+30,a,a)
        icons=[(W-ins['r']-22,22),(W-ins['r']-56,22),(W-ins['r']-90,22)]
        temp=(ins['l']+2,0,96,44)
        peeks=[(0,H/2-70,PEEK,140),(W-PEEK,H/2-70,PEEK,140)]
        L['region']=(ins['l'],0,W-ins['l']-ins['r'],H)
    L.update(body=body,album=album,icons=icons,peeks=peeks,land=land,W=W,H=H,temp=temp)
    return L
def elems(L,theme):
    bx,by,bw,bh=L['body']; land=L['land']; W=L['W']
    E=[]
    for (x,y) in L['icons']: E.append(R(x-22,y-22,44,44,'아이콘(누름 영역)'))
    for i,p in enumerate(L['peeks']): E.append(R(*p,'접힌 카드 탭'))
    E.append(R(*L['temp'],'온도'))
    cy=[by+bh*0.17,by+bh*0.83]; wh=round(bh*0.15)
    ts=(104,82) if land else (58,60)
    tc=[]
    for i in range(4):
        left=i%2==0; off=17+ts[0]/2
        tc.append((bx-off if left else bx+bw+off, cy[i//2]))
    if theme!='링':
        E.append(R(*L['album'],'자켓'))
        pw=168 if land else 140
        E.append(R(bx+bw/2-pw/2,by-PILLH/2,pw,PILLH,'프렁크 버튼'))
        E.append(R(bx+bw/2-pw/2,by+bh-PILLH/2,pw,PILLH,'트렁크 버튼'))
        for i,(x,y) in enumerate(tc): E.append(R(x-ts[0]/2,y-ts[1]/2,ts[0],ts[1],f'공기압{i}'))
        dh=bh*0.17; y0=by+bh*0.32
        for i in range(4):
            left=i%2==0; top_=y0 if i<2 else y0+dh+8; ex=bx if left else bx+bw
            cx=ex-30 if left else ex+30
            E.append(R(cx-12,top_+dh/2-12,24,24,f'문{i} 화살표'))
            E.append(R(ex-9,top_,18,dh,f'문{i} 막대','door'))
        # 차 몸통·바퀴(경계 검사용)
        E.append(R(bx-11,by,bw+22,bh,'차 몸통+바퀴','body'))
        if not land: pass
    else:
        if land: Rr=bh/2-4-6; sw=36
        else:
            gx=W/2-EDGE-34*1.12; gy=bh*0.33; mo=math.hypot(gx,gy)-34*1.12-6
            Rr=min(W/2-82,bh/2-12,mo-17); sw=34
        c=(bx+bw/2,by+bh/2); ro=Rr+sw/2
        rg=R(c[0]-ro,c[1]-ro,2*ro,2*ro,'링','ring'); rg['c']=c; rg['ro']=ro; E.append(rg)
        if land:
            d=(Rr-sw/2-12)*2; E.append(R(c[0]-d/2,c[1]-d/2,d,d,'자켓(원)','inring'))
        else: E.append(R(*L['album'],'자켓'))
        gr=40 if land else 34; f=gr*2.24
        for i,(x,y) in enumerate(tc):
            left=i%2==0
            if not land: x = EDGE+gr*1.12 if left else W-EDGE-gr*1.12
            else:
                fy=max(cy[0],ICON+4+gr*1.12); y = fy if i<2 else 2*(by+bh/2)-fy
            e=R(x-f/2,y-f/2,f,f,f'게이지{i}','gauge'); e['c']=(x,y); e['r']=f/2; E.append(e)
    return E
def cabin(r,circle=False):
    x,y,w,h=r
    if circle:
        gap=6; rho=w/2-2; d=64
        while d>36 and math.hypot(d/2,1.5*d+gap)>rho: d-=1
    else:
        gap=16 if h>230 else 10; d=min(64,(h-2*gap-4)/3)
    step=d+gap
    return d,[(x+w/2,y+h/2+k*step) for k in (-1,0,1)]
def cabin_issues(L,theme,E):
    bx,by,bw,bh=L['body']; land=L['land']; W=L['W']
    if theme=='링':
        if land: Rr=bh/2-4-6; sw=36
        else:
            gx=W/2-EDGE-34*1.12; gy=bh*0.33; mo=math.hypot(gx,gy)-34*1.12-6
            Rr=min(W/2-82,bh/2-12,mo-17); sw=34
        dd=(Rr-sw/2-4)*2; c=(bx+bw/2,by+bh/2); r=(c[0]-dd/2,c[1]-dd/2,dd,dd); circ=True
    elif land: r=L['album']; circ=False
    else: r=(bx+30,by+PILLH/2+2,bw-60,bh-PILLH-4); circ=False
    d,cs=cabin(r,circ); out=[]
    cx,cy=r[0]+r[2]/2,r[1]+r[3]/2
    others=[e for e in E if e['k'] in ('door',) or '버튼' in e['n'] or '화살표' in e['n']]
    for (x,y) in cs:
        bb=R(x-d/2,y-d/2,d,d,'실내 버튼')
        if circ:
            far=max(math.hypot(x+sx*d/2-cx,y+sy*d/2-cy) for sx in(-1,1) for sy in(-1,1))
            if far>r[2]/2-2+0.5: out.append(f'실내 버튼이 원 밖 ({far:.0f}>{r[2]/2-4:.0f})')
        elif y-d/2<r[1]-0.5 or y+d/2>r[1]+r[3]+0.5: out.append('실내 버튼이 자리 밖')
        for o in others:
            if ov(bb,o): out.append(f"실내 버튼 ↔ {o['n']}")
    if d<40: out.append(f'실내 버튼 작음 {d:.0f}')   # 미니·SE 세로 링은 41 (링 안 원이 작음)
    L.setdefault('cab',{})[theme]=round(d)
    return out
def ring_hit(ring,g):
    d=math.hypot(g['c'][0]-ring['c'][0],g['c'][1]-ring['c'][1]); return d-g['r']<ring['ro']
OK_PAIRS={('door','body'),('body','door')}
def check(dev,orient,theme,L):
    E=elems(L,theme); issues=[]
    ring=[e for e in E if e['k']=='ring']
    for a,b in itertools.combinations(E,2):
        if (a['k'],b['k']) in OK_PAIRS: continue
        if a['n']==b['n']=='아이콘(누름 영역)': continue
        if {a['n'],b['n']}<={'차 몸통+바퀴','자켓'} and L['land']: continue
        if 'body' in (a['k'],b['k']) and ('버튼' in a['n'] or '버튼' in b['n'] or '화살표' in a['n']+b['n']): continue
        if 'ring' in (a['k'],b['k']) or 'inring' in (a['k'],b['k']):
            o=a if a['k']=='ring' else b; g=b if o is a else a
            if g['k']=='inring': continue
            if g['k']=='gauge':
                if ring_hit(o,g): issues.append(f"{g['n']} ↔ 링")
                continue
            if g['n']=='자켓' and not L['land'] and not ov(o,g): continue
        if ov(a,b): issues.append(f"{a['n']} ↔ {b['n']}")
    rx,ry,rw,rh=L['region']
    for e in E:
        if e['k']=='door' or e['n']=='접힌 카드 탭': continue
        if e['x']<rx-0.5 or e['x']+e['w']>rx+rw+0.5 or e['y']<ry-0.5 or e['y']+e['h']>ry+rh+0.5:
            issues.append(f"{e['n']} 영역 밖 ({e['x']:.0f},{e['y']:.0f},{e['w']:.0f}x{e['h']:.0f})")
    return issues,E
tot=0
for dev,(W,H,t,b) in DEV.items():
    for orient in ('세로','가로'):
        if orient=='세로': L=layout(W,H,dict(t=t,b=b,l=0,r=0),False)
        else:
            side = t if t>40 else 0
            L=layout(H,W,dict(t=0,b=21 if b else 0,l=side,r=side),True)
        for th in ('글래스','네온','링'):
            iss,E=check(dev,orient,th,L); iss+=cabin_issues(L,th,E); tot+=len(iss)
            # 여백 보고
            bx,by,bw,bh=L['body']
            if orient=='세로':
                top=L['region'][1]; icb=top+ICON; ft=by-PILLH/2; tb=by+bh+PILLH/2; al=L['album']
                gaps=f"아이콘↔차 {ft-icb:.0f} 차↔자켓 {al[1]-tb:.0f} 자켓↔아래 {L['region'][1]+L['region'][3]-al[1]-al[3]:.0f}"
            else:
                gaps=f"위 {by-PILLH/2:.0f} 아래 {L['H']-(by+bh+PILLH/2):.0f} 자켓 {L['album'][2]:.0f} 차폭 {bw:.0f}"
            print(f"{dev:18s} {orient} {th:3s} {'OK' if not iss else '문제 '+str(len(iss))} | {gaps} | 실내버튼 {L['cab'][th]}" + ('' if not iss else '\n    '+'\n    '.join(iss)))
print('총 문제', tot)
