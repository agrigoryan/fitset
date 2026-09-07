import random
from native_api import Host,lib
from oracle import solutions
r=random.Random(76543);h=Host()
for case in range(250):
    n=r.randrange(1,7);size=r.choice([2,3,4]);domains=[[v for v in range(size) if r.random()<.9] for _ in range(n)]
    counts=[]
    for _ in range(r.randrange(1,5)):
        scope=sorted(r.sample(range(n),r.randrange(n+1)));members={v for v in range(size) if r.random()<.5}
        lo=r.randrange(n+2);hi=r.randrange(lo,n+3);counts.append((scope,members,lo,hi))
    binaries=[]
    for _ in range(r.randrange(n+1)):
        x,y=r.randrange(n),r.randrange(n);pairs={(a,b) for a in range(size) for b in range(size) if r.random()<.8};binaries.append((x,y,pairs))
    expected=set(solutions(domains,binaries,counts));m=h.build([size]*n,domains,binaries,counts=counts)
    try:
        previous=None
        for q in [1,7,257]:
            metrics,values=h.solve(m,n,q,flags=3,seed=case)
            assert metrics.state==(2 if expected else 3),(case,domains,binaries,counts,metrics.state)
            if values is not None:assert values in expected
            result=(metrics.state,values,metrics.work,metrics.failures)
            if previous is not None:assert previous==result
            previous=result
    finally:lib.fitset_model_destroy(m)
    assert not h.live
print('250 mixed count/binary models x 3 quanta agree with enumeration')
# WFC quota compiles into the same generic count constraint.
import ctypes as C
from native_api import bind,check,U,Q,P,Allocator
from wfc import Variant,Grid,Rule
class Quota(C.Structure):
    _fields_=[('scope',C.POINTER(U)),('scope_len',Q),('members',C.POINTER(U)),('member_len',Q),('lo',U),('hi',U)]
bind('wfc_compile_quotas',[C.POINTER(Allocator),C.POINTER(Variant),Q,C.POINTER(Grid),C.POINTER(Rule),Q,U,C.POINTER(Quota),Q,C.POINTER(P)])
variants=(Variant*2)(Variant(1,0,1,(U*6)()),Variant(2,0,1,(U*6)()))
rules=(Rule*8)(*(Rule(axis,a,b) for axis in range(2) for a in range(2) for b in range(2)))
scope=(U*4)(0,1,2,3);members=(U*1)(1);quota=Quota(scope,4,members,1,2,2);g=Grid(2,2,1,2,0);m=P()
check(lib.fitset_wfc_compile_quotas(C.byref(h.cb),variants,2,C.byref(g),rules,8,0,C.byref(quota),1,C.byref(m)))
try:
    metrics,values=h.solve(m,4);assert metrics.state==2 and sum(values)==2
finally:lib.fitset_model_destroy(m)
assert not h.live
print('WFC exact tile quota: PASS')
