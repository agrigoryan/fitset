"""ctypes fixture for independent semantic tests, with tracked host allocations."""
import ctypes as C
import pathlib,os,sys
root=pathlib.Path(__file__).resolve().parents[1]
U=C.c_uint32; Q=C.c_uint64; P=C.c_void_p
ALLOC=C.CFUNCTYPE(P,P,Q,U); FREE=C.CFUNCTYPE(None,P,P,Q,U)
class Allocator(C.Structure): _fields_=[('context',P),('allocate',ALLOC),('release',FREE)]
class Options(C.Structure):
    _fields_=[(x,U) for x in ['struct_size','abi_version','mode','flags']]+[(x,Q) for x in ['seed','work_limit','decision_limit']]+[(x,U) for x in ['trail_capacity','frame_capacity','restarts','restriction_capacity','value_capacity','reserved']]
class Metrics(C.Structure):
    _fields_=[(x,U) for x in ['struct_size','abi_version','state','reason']]+[(x,Q) for x in ['work','decisions','failures','trail_peak']]+[(x,U) for x in ['restarts','reserved']]
Pair=U*2
lib=C.CDLL(os.environ.get('FITSET_LIBRARY',str(root/('zig-out/shared/lib/libfitset.dylib' if sys.platform=='darwin' else ('zig-out/shared/bin/fitset.dll' if sys.platform=='win32' else 'zig-out/shared/lib/libfitset.so')))))
def bind(name,args,ret=U):
    f=getattr(lib,'fitset_'+name);f.argtypes=args;f.restype=ret;return f
bind('builder_create',[C.POINTER(Allocator),C.POINTER(P)])
for name in ['builder_destroy','model_destroy','solver_destroy']: bind(name,[P],None)
bind('add_universe',[P,U,C.POINTER(U),C.POINTER(U)])
bind('add_variable',[P,U,C.POINTER(U),Q,U,C.POINTER(U)])
bind('add_relation',[P,U,U,C.POINTER(Pair),Q,C.POINTER(U)])
bind('add_count',[P,U,C.POINTER(U),Q,C.POINTER(U),Q,U,U]);
bind('model_bytes',[P,C.POINTER(Q)]);
bind('add_binary',[P,U,U,U]);bind('compile',[P,C.POINTER(P)])
bind('options_default',[C.POINTER(Options)],None)
bind('workspace_size',[P,C.POINTER(Options),C.POINTER(Q),C.POINTER(U)])
bind('solver_init',[P,C.POINTER(Options),P,Q,C.POINTER(P)])
bind('step',[P,Q,C.POINTER(Q)]);bind('metrics',[P,C.POINTER(Metrics)])
bind('read_values',[P,U,Q,C.POINTER(U),Q,C.POINTER(Q)])
bind('read_domain',[P,U,C.POINTER(Q),Q,C.POINTER(Q)])
bind('cancel',[P])
crt=C.CDLL('ucrtbase') if sys.platform=='win32' else C.CDLL(None)
if sys.platform=='win32':
    crt._aligned_malloc.argtypes=[C.c_size_t,C.c_size_t];crt._aligned_malloc.restype=P;crt._aligned_free.argtypes=[P]
else:
    crt.posix_memalign.argtypes=[C.POINTER(P),C.c_size_t,C.c_size_t];crt.free.argtypes=[P]
class Host:
    def __init__(self,fail_at=None):
        self.live={};self.calls=0;self.attempts=0
        def alloc(_,n,a):
            ordinal=self.attempts;self.attempts+=1
            if ordinal==fail_at:return None
            p=P()
            if sys.platform=='win32':
                p=P(crt._aligned_malloc(n,max(a,C.sizeof(P))));
                if not p:return None
            elif crt.posix_memalign(C.byref(p),max(a,C.sizeof(P)),n):return None
            self.live[p.value]=(n,a);self.calls+=1;return p.value
        def free(_,p,n,a):
            assert self.live.pop(p)==(n,a);(crt._aligned_free if sys.platform=="win32" else crt.free)(p)
        self.allocate=ALLOC(alloc);self.release=FREE(free);self.cb=Allocator(None,self.allocate,self.release)
    def build(self,sizes,domains,binaries,weights=None,counts=None):
        b=P();check(lib.fitset_builder_create(C.byref(self.cb),C.byref(b)))
        try:
            id=U()
            for i,n in enumerate(sizes):
                w=(U*n)(*weights[i]) if weights else None
                check(lib.fitset_add_universe(b,n,w,C.byref(id)))
            for i,d in enumerate(domains):
                check(lib.fitset_add_variable(b,0 if counts is not None else i,(U*len(d))(*d),len(d),0,C.byref(id)))
            for x,y,pairs in binaries:
                rows=(Pair*len(pairs))(*(Pair(*p) for p in sorted(pairs)))
                check(lib.fitset_add_relation(b,0 if counts is not None else x,0 if counts is not None else y,rows,len(pairs),C.byref(id)))
                check(lib.fitset_add_binary(b,x,y,id.value))
            for scope,members,lo,hi in counts or []:
                check(lib.fitset_add_count(b,0,(U*len(scope))(*scope),len(scope),(U*len(members))(*sorted(members)),len(members),lo,hi))
            m=P();check(lib.fitset_compile(b,C.byref(m)));return m
        finally:lib.fitset_builder_destroy(b)
    def solve(self,m,n,quantum=257,mode=1,**changes):
        o=Options();lib.fitset_options_default(C.byref(o));o.mode=mode
        for key,value in changes.items():setattr(o,key,value)
        size=Q();align=U();check(lib.fitset_workspace_size(m,C.byref(o),C.byref(size),C.byref(align)))
        workspace=self.allocate(None,size.value,align.value)
        try:
            s=P();check(lib.fitset_solver_init(m,C.byref(o),workspace,size,C.byref(s)))
            metrics=Metrics();metrics.struct_size=C.sizeof(metrics);used=Q();calls=self.calls
            while True:
                check(lib.fitset_step(s,quantum,C.byref(used)));assert used.value<=quantum
                check(lib.fitset_metrics(s,C.byref(metrics)))
                assert self.calls==calls
                if metrics.state:break
                assert metrics.work<5000000,'test work watchdog'
            values=None
            if metrics.state==2:
                out=(U*n)();needed=Q();check(lib.fitset_read_values(s,0,n,out,n,C.byref(needed)));values=tuple(out)
            lib.fitset_solver_destroy(s)
            return metrics,values
        finally:self.release(None,workspace,size.value,align.value)
def check(code): assert code==0, f'Fitset API status {code}'
