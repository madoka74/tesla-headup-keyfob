import sys, re, requests
UA={'User-Agent':'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15'}
BASE='https://www.its.go.kr'
def probe():
    for path in ['/nodelink/nodelinkRef','/opendata/opendataList?service=nodelink']:
        r=requests.get(BASE+path,headers=UA,timeout=60)
        print('==',path,r.status_code,len(r.text))
        t=r.text
        for m in re.finditer(r'(?i)(down|zip|file|nodelink)[^<>]{0,200}',t):
            s=t[max(0,m.start()-150):m.end()+50].replace('\n',' ')
            if 'zip' in s.lower() or 'down' in s.lower(): print('  ..',s[:400])
if '--probe' in sys.argv: probe(); sys.exit(0)
