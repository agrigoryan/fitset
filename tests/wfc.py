import ctypes as C
from native_api import Host,lib,bind,check,U,Q,P,Allocator
class Variant(C.Structure):_fields_=[('tile',U),('rotation',U),('weight',U),('sockets',U*6)]
class Grid(C.Structure):_fields_=[(x,U) for x in ['width','height','depth','dimensions','periodic']]
class Rule(C.Structure):_fields_=[(x,U) for x in ['axis','source','destination']]
bind('wfc_compile',[C.POINTER(Allocator),C.POINTER(Variant),Q,C.POINTER(Grid),C.POINTER(Rule),Q,U,C.POINTER(P)])
bind('wfc_variants',[P,C.POINTER(Variant),Q,C.POINTER(Q)])
h=Host(); variants=(Variant*2)(Variant(10,0,1,(U*6)(*([0]*6))),Variant(20,1,2,(U*6)(*([1]*6))))
rules=(Rule*6)(*(Rule(axis,x,1-x) for axis in range(3) for x in range(2)))
for w,height,d,dim,periodic in [(8,8,1,2,0),(4,4,4,3,7),(1,1,1,2,1),(3,1,1,2,1),(1,8,1,2,0)]:
    g=Grid(w,height,d,dim,periodic);m=P()
    used_rules=(Rule*(dim*2))(*list(rules)[:dim*2])
    for sockets in [0,1]:
        check(lib.fitset_wfc_compile(C.byref(h.cb),variants,2,C.byref(g),used_rules,len(used_rules),sockets,C.byref(m)))
        try:
            metrics,values=h.solve(m,w*height*d)
            impossible=bool(periodic&1 and w%2)
            assert metrics.state==(3 if impossible else 2)
            if not impossible:
                sizes=[w,height,d];strides=[1,w,w*height]
                for i,value in enumerate(values):
                    for axis in range(dim):
                        coord=i//strides[axis]%sizes[axis]
                        if coord+1<sizes[axis]:j=i+strides[axis]
                        elif periodic&(1<<axis):j=i-(sizes[axis]-1)*strides[axis]
                        else:continue
                        assert value!=values[j]
                mapping=(Variant*2)();required=Q()
                check(lib.fitset_wfc_variants(m,mapping,2,C.byref(required)))
                assert [(v.tile,v.rotation) for v in mapping]==[(10,0),(20,1)]
        finally:lib.fitset_model_destroy(m)
m=h.build([2]*3,[[0,1]]*3,[(0,1,{(0,1),(1,0)}),(1,2,{(0,1),(1,0)}),(2,0,{(0,1),(1,0)})])
try:
    for retries in [0,2]:
        metrics,_=h.solve(m,3,mode=2,restarts=retries)
        assert metrics.state==(4 if retries==0 else 5)
        assert metrics.restarts==retries
finally:lib.fitset_model_destroy(m)
assert not h.live
print('WFC 2D/3D adjacency, sockets, periodic/self edges, mappings and greedy retries: PASS')
