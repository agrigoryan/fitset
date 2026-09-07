"""Random tiny models checked against a separate exhaustive enumerator."""
import random
from native_api import Host,lib
from oracle import solutions
r=random.Random(20260906)
h=Host(); checked=0
for case in range(300):
    n=r.randrange(0,7);sizes=[r.randrange(1,6) for _ in range(n)]
    domains=[[v for v in range(k) if r.random()<.85] for k in sizes]
    binaries=[]
    for _ in range(r.randrange(n*3+1)):
        x,y=r.randrange(n),r.randrange(n)
        pairs={(a,b) for a in range(sizes[x]) for b in range(sizes[y]) if r.random()<.6}
        binaries.append((x,y,pairs))
    expected=set(solutions(domains,binaries))
    weights=[[r.randrange(1,100) for _ in range(k)] for k in sizes]
    m=h.build(sizes,domains,binaries,weights)
    try:
        baseline=None
        for q in [1,7,257]:
            metrics,assignment=h.solve(m,n,q,flags=3,seed=case)
            assert metrics.state==(2 if expected else 3),(case,domains,binaries,metrics.state)
            if expected: assert assignment in expected,(case,assignment,expected)
            trace=(metrics.state,assignment,metrics.work,metrics.decisions,metrics.failures)
            if baseline is None:baseline=trace
            else:assert trace==baseline,(case,trace,baseline)
        checked+=1
    finally:lib.fitset_model_destroy(m)
    assert not h.live
# Odd cycle: arc-consistent but impossible; requires complementary branches.
m=h.build([2]*3,[[0,1]]*3,[(0,1,{(0,1),(1,0)}),(1,2,{(0,1),(1,0)}),(2,0,{(0,1),(1,0)})])
try:
    metrics,_=h.solve(m,3);assert metrics.state==3 and metrics.failures>0
    metrics,_=h.solve(m,3,trail_capacity=0);assert metrics.state==6
    metrics,_=h.solve(m,3,frame_capacity=0);assert metrics.state==6
    metrics,_=h.solve(m,3,work_limit=1);assert metrics.state==5
finally:lib.fitset_model_destroy(m)
assert not h.live
print(f'{checked} random models x 3 quanta: exact oracle/status/work agreement; limits PASS')
# Satisfiable trap: X=0 forces Y!=Z, but another relation requires Y=Z.
m=h.build([2]*3,[[0,1]]*3,[(0,1,{(0,0),(1,0),(1,1)}),(0,2,{(0,1),(1,0),(1,1)}),(1,2,{(0,0),(1,1)})],weights=[[2**32-1,1]]*3)
try:
    metrics,assignment=h.solve(m,3,flags=2,seed=42)
    assert metrics.state==2 and assignment[0]==1 and assignment[1]==assignment[2] and metrics.failures>0
    states={h.solve(m,3,mode=2,seed=seed)[0].state for seed in range(20)}
    assert states=={2,4},states
finally:lib.fitset_model_destroy(m)
assert not h.live
print('Satisfiable greedy failures and complete recovery to a low-weight value: PASS')
