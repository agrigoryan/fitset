import json,random,pathlib
from native_api import Host,lib
r=random.Random(54321);h=Host();vectors=[]
for i in range(40):
    seed=[0, 42, 2**32+1, 2**63+17, 2**64-1][i%5]
    n=5;sizes=[3]*n;domains=[list(range(3)) for _ in range(n)]
    binaries=[(r.randrange(n),r.randrange(n),{(a,b) for a in range(3) for b in range(3) if r.random()<.7}) for _ in range(5)]
    weights=[[2**32-1,2**31+1,1] for _ in sizes]
    m=h.build(sizes,domains,binaries,weights=weights)
    try:
        metrics,values=h.solve(m,n,flags=3,seed=seed)
        model={'universes':[{'size':x,'weights':w} for x,w in zip(sizes,weights)],'variables':[{'universe':i,'values':v} for i,v in enumerate(domains)],'relations':[{'x':x,'y':y,'pairs':sorted(p)} for x,y,p in binaries],'binaries':[{'x':x,'y':y,'relation':i} for i,(x,y,_) in enumerate(binaries)]}
        vectors.append({'model':model,'seed':str(seed),'state':metrics.state,'values':values,'work':str(metrics.work)})
    finally:lib.fitset_model_destroy(m)
assert not h.live
pathlib.Path('zig-out/vectors.json').write_text(json.dumps(vectors))
