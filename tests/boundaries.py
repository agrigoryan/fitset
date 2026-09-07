"""Addressable malformed inputs, prefix compatibility and propagation soundness."""
import ctypes as C,random
from native_api import Host,lib,check,bind,P,Q,U,Options,Metrics,Allocator,Pair
from oracle import solutions
h=Host();out=P(123)
assert lib.fitset_builder_create(None,C.byref(out))==1 and not out.value
b=P();check(lib.fitset_builder_create(C.byref(h.cb),C.byref(b)));id=U()
assert lib.fitset_add_universe(b,0,None,C.byref(id))==1
assert lib.fitset_add_universe(b,2,(U*2)(1,0),C.byref(id))==1
check(lib.fitset_add_universe(b,2,None,C.byref(id)))
assert lib.fitset_add_variable(b,1,None,0,1,C.byref(id))==1
assert lib.fitset_add_variable(b,0,(U*1)(2),1,0,C.byref(id))==1
assert lib.fitset_add_variable(b,0,None,1,0,C.byref(id))==1
assert lib.fitset_add_relation(b,0,0,None,2**64-1,C.byref(id))==4
check(lib.fitset_add_variable(b,0,None,0,1,C.byref(id)))
m=P();check(lib.fitset_compile(b,C.byref(m)));lib.fitset_builder_destroy(b)
measured=Q();check(lib.fitset_model_bytes(m,C.byref(measured)));assert measured.value==sum(n for n,a in h.live.values())
o=Options();lib.fitset_options_default(C.byref(o));size=Q();alignment=U()
for field,value in [('abi_version',2),('mode',3),('flags',4),('reserved',1),('struct_size',7)]:
    old=getattr(o,field);setattr(o,field,value)
    assert lib.fitset_workspace_size(m,C.byref(o),C.byref(size),C.byref(alignment))==1
    setattr(o,field,old)
o.struct_size=8;check(lib.fitset_workspace_size(m,C.byref(o),C.byref(size),C.byref(alignment)))
o.struct_size=C.sizeof(o)
p=h.allocate(None,size.value+16,alignment.value);s=P(123)
assert lib.fitset_solver_init(m,C.byref(o),p+1,size,C.byref(s))==1 and not s.value
assert lib.fitset_solver_init(m,C.byref(o),p,size.value-1,C.byref(s))==5 and not s.value
check(lib.fitset_solver_init(m,C.byref(o),p,size,C.byref(s)))
needed=Q();sentinel=(U*2)(0x12345678,0xabcdef01)
assert lib.fitset_read_values(s,0,1,sentinel,1,C.byref(needed))==6
met=Metrics();met.struct_size=8;assert lib.fitset_metrics(s,C.byref(met))==5
used=Q();met.struct_size=C.sizeof(met)
while True:
    check(lib.fitset_step(s,257,C.byref(used)));check(lib.fitset_metrics(s,C.byref(met)))
    if met.state:break
assert lib.fitset_read_values(s,0,1,sentinel,0,C.byref(needed))==5
assert tuple(sentinel)==(0x12345678,0xabcdef01) and needed.value==1
assert lib.fitset_read_values(s,2,1,sentinel,2,C.byref(needed))==1
check(lib.fitset_read_values(s,1,0,None,0,C.byref(needed)))
lib.fitset_solver_destroy(s);h.release(None,p,size.value+16,alignment.value);lib.fitset_model_destroy(m)
# Propagation must preserve every value participating in an enumerated solution.
r=random.Random(94391)
for case in range(100):
    n=4;sizes=[3]*n;domains=[[v for v in range(3) if r.random()<.9] for _ in sizes]
    binaries=[(r.randrange(n),r.randrange(n),{(a,b) for a in range(3) for b in range(3) if r.random()<.7}) for _ in range(4)]
    expected=list(solutions(domains,binaries));m=h.build(sizes,domains,binaries)
    o=Options();lib.fitset_options_default(C.byref(o));o.mode=0
    check(lib.fitset_workspace_size(m,C.byref(o),C.byref(size),C.byref(alignment)))
    p=h.allocate(None,size.value,alignment.value);check(lib.fitset_solver_init(m,C.byref(o),p,size,C.byref(s)))
    while True:
        check(lib.fitset_step(s,1,C.byref(used)));check(lib.fitset_metrics(s,C.byref(met)))
        if met.state:break
    assert met.state in (1,2,3)
    if met.state==3:assert not expected
    else:
        for v in range(n):
            bits=(Q*1)();check(lib.fitset_read_domain(s,v,bits,1,C.byref(needed)))
            assert all(bits[0] & (1<<assignment[v]) for assignment in expected)
    lib.fitset_solver_destroy(s);h.release(None,p,size.value,alignment.value);lib.fitset_model_destroy(m)
assert not h.live
print('ABI invalid inputs/prefixes/short buffers and 100 propagation-oracle fixtures: PASS')

for ordinal in range(200):
    failing=Host(fail_at=ordinal)
    try:
        model=failing.build([65,65],[[0,64],[0,64]],[(0,1,{(0,64),(64,0)})])
    except AssertionError as error:
        assert str(error)=='Fitset API status 2',error
    else:
        lib.fitset_model_destroy(model)
        assert not failing.live
        print(f'C callback allocation failure injection: {ordinal} allocation positions PASS')
        break
    assert not failing.live,(ordinal,failing.live)
else:raise AssertionError('allocation failure loop did not reach success')
