import json,time,urllib.request,pathlib
base='http://127.0.0.1:4445'
def call(path,data=None,method=None):
    body=None if data is None else json.dumps(data).encode()
    request=urllib.request.Request(base+path,data=body,headers={'Content-Type':'application/json'},method=method)
    with urllib.request.urlopen(request) as r:return json.load(r)['value']
result={}
try:
    session=call('/session',{'capabilities':{'alwaysMatch':{'browserName':'safari'}}})['sessionId']
    try:
        call('/session/'+session+'/url',{'url':'http://127.0.0.1:8765/tests/browser.html'})
        for _ in range(100):
            result=call('/session/'+session+'/execute/sync',{'script':'return window.testResult','args':[]})
            if result and result.get('status')!='running':break
            time.sleep(.1)
    finally:call('/session/'+session,method='DELETE')
except Exception as e:
    result={'status':'blocked','error':str(e)}
    if hasattr(e,'read'):result['detail']=e.read().decode()
pathlib.Path('docs/evidence/safari.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
