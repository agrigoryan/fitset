#!/usr/bin/env python3
"""100 fixed seeds/fixture; host-observed times include ctypes call overhead."""
import csv,ctypes as C,hashlib,json,pathlib,platform,statistics,sys,time
root=pathlib.Path(__file__).resolve().parents[1];sys.path.insert(0,str(root/'tests'))
from native_api import Host,lib,bind,check,Allocator,Options,Metrics,U,Q,P
class Variant(C.Structure):_fields_=[('tile',U),('rotation',U),('weight',U),('sockets',U*6)]
class Grid(C.Structure):_fields_=[(x,U) for x in ['width','height','depth','dimensions','periodic']]
class Rule(C.Structure):_fields_=[(x,U) for x in ['axis','source','destination']]
class Quota(C.Structure):_fields_=[('scope',C.POINTER(U)),('scope_len',Q),('members',C.POINTER(U)),('member_len',Q),('lo',U),('hi',U)]
class Restriction(C.Structure):_fields_=[('variable',U),('offset',U),('len',U)]
bind('wfc_compile_quotas',[C.POINTER(Allocator),C.POINTER(Variant),Q,C.POINTER(Grid),C.POINTER(Rule),Q,U,C.POINTER(Quota),Q,C.POINTER(P)])
bind('reset',[P,C.POINTER(Restriction),Q,C.POINTER(U),Q,Q])
fixtures=[('checkerboard-16',16,16,1,2,'different',False,1),('dense-8',8,8,1,8,'all',False,1),('3d-4',4,4,4,4,'different',False,1),('odd-greedy',3,1,1,2,'different',False,2),('exact-quota',8,8,1,2,'all',True,1),('contradictory-pins',8,8,1,2,'different',False,1)]
h=Host();rows=[]
for name,w,height,depth,k,kind,quota,mode in fixtures:
 n=w*height*depth;dim=3 if depth>1 else 2;g=Grid(w,height,depth,dim,1 if name=='odd-greedy' else 0)
 variants=(Variant*k)(*(Variant(i,0,i+1,(U*6)()) for i in range(k)))
 pairs=[(a,b) for a in range(k) for b in range(k) if kind=='all' or a!=b]
 rules=(Rule*(len(pairs)*dim))(*(Rule(axis,a,b) for axis in range(dim) for a,b in pairs))
 scope=(U*n)(*range(n));members=(U*1)(1);quotas=(Quota*1)(Quota(scope,n,members,1,n//2,n//2)) if quota else None
 for seed in range(100):
  start=time.perf_counter_ns();m=P();check(lib.fitset_wfc_compile_quotas(C.byref(h.cb),variants,k,C.byref(g),rules,len(rules),0,quotas,1 if quota else 0,C.byref(m)));prepare=(time.perf_counter_ns()-start)/1000
  model_bytes=sum(n for n,a in h.live.values());o=Options();lib.fitset_options_default(C.byref(o));o.seed=seed;o.flags=3;o.mode=mode;o.work_limit=500000;o.restarts=2;o.restriction_capacity=2;o.value_capacity=2
  if mode==2:o.trail_capacity=0;o.frame_capacity=1
  size=Q();alignment=U();check(lib.fitset_workspace_size(m,C.byref(o),C.byref(size),C.byref(alignment)))
  start=time.perf_counter_ns();workspace=h.allocate(None,size.value,alignment.value);s=P();check(lib.fitset_solver_init(m,C.byref(o),workspace,size,C.byref(s)));init=(time.perf_counter_ns()-start)/1000
  reset_start=time.perf_counter_ns()
  if name=='contradictory-pins':check(lib.fitset_reset(s,(Restriction*2)(Restriction(0,0,1),Restriction(1,1,1)),2,(U*2)(0,0),2,seed))
  else:check(lib.fitset_reset(s,None,0,None,0,seed))
  reset=(time.perf_counter_ns()-reset_start)/1000
  durations=[];met=Metrics();met.struct_size=C.sizeof(met);used=Q();calls=h.calls;start=time.perf_counter_ns()
  while True:
   step_start=time.perf_counter_ns();check(lib.fitset_step(s,257,C.byref(used)));durations.append((time.perf_counter_ns()-step_start)/1000)
   check(lib.fitset_metrics(s,C.byref(met)))
   if met.state:break
  solve=(time.perf_counter_ns()-start)/1000;assert calls==h.calls
  values=(U*n)();needed=Q();start=time.perf_counter_ns()
  if met.state==2:check(lib.fitset_read_values(s,0,n,values,n,C.byref(needed)))
  copy=(time.perf_counter_ns()-start)/1000;start=time.perf_counter_ns()
  if met.state==2:
   strides=[1,w,w*height];sizes=[w,height,depth]
   for i in range(n):
    assert values[i]<k
    for axis in range(dim):
     coord=i//strides[axis]%sizes[axis]
     if coord+1<sizes[axis]:j=i+strides[axis]
     elif g.periodic&(1<<axis):j=i-(sizes[axis]-1)*strides[axis]
     else:continue
     assert (values[i],values[j]) in pairs
   if quota:assert sum(v==1 for v in values)==n//2
  validate=(time.perf_counter_ns()-start)/1000
  start=time.perf_counter_ns();check(lib.fitset_reset(s,None,0,None,0,seed));check(lib.fitset_cancel(s));cancel=(time.perf_counter_ns()-start)/1000
  start=time.perf_counter_ns();lib.fitset_solver_destroy(s);h.release(None,workspace,size.value,alignment.value);lib.fitset_model_destroy(m);destroy=(time.perf_counter_ns()-start)/1000
  assert not h.live
  rows.append(dict(fixture=name,seed=seed,state=met.state,prepare_us=prepare,workspace_allocate_init_us=init,reset_us=reset,solve_including_init_validation_us=solve,copy_us=copy,independent_validate_us=validate,reset_cancel_us=cancel,destroy_us=destroy,quantum_max_us=max(durations),model_bytes=model_bytes,workspace_bytes=size.value,trail_peak=met.trail_peak,work=met.work,decisions=met.decisions,failures=met.failures,restarts=met.restarts))
 print(name,'100 seeds',flush=True)
def stats(values):
 v=sorted(values);return {'median':statistics.median(v),'p95':v[(95*len(v)+99)//100-1],'max':max(v)}
summary=[]
for fixture in fixtures:
 group=[r for r in rows if r['fixture']==fixture[0]]
 summary.append({'fixture':fixture[0],'samples':100,'status_counts':{str(s):sum(r['state']==s for r in group) for s in sorted({r['state'] for r in group})},'cold_first_solve_us':group[0]['solve_including_init_validation_us'],'measurements':{key:stats([r[key] for r in group]) for key in group[0] if key not in ['fixture','seed','state']}})
evidence=root/'docs/evidence'
with (evidence/'runtime.csv').open('w') as f:
 writer=csv.DictWriter(f,fieldnames=rows[0]);writer.writeheader();writer.writerows(rows)
(evidence/'runtime.json').write_text(json.dumps({'platform':platform.platform(),'library_sha256':hashlib.sha256(pathlib.Path(lib._name).read_bytes()).hexdigest(),'profile':'wfc-count','mode':'ReleaseSafe','zig':'0.16.0','quantum':257,'notes':'Host-observed microseconds include ctypes overhead; bulk preparation and output checking measured separately. Incremental init and solver final validation included in solve. Desktop warm/cold samples, no thermal/mobile or hard-real-time guarantee. Default limits: 500000 work, 65536 trail entries, 1024 frames; greedy 0 trail/1 frame/2 retries.','fixtures':summary},indent=2)+'\n')
