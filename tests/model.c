#include "fitset.h"
#include <assert.h>
#include <stdlib.h>
static unsigned live;
static void *allocate(void *ctx,uint64_t n,uint32_t align) {
    (void)ctx; void *p=0;
    if(posix_memalign(&p,align<sizeof(void*)?sizeof(void*):align,(size_t)n)) return 0;
    live++; return p;
}
static void release(void *ctx,void *p,uint64_t n,uint32_t align) {
    (void)ctx;(void)n;(void)align; if(p){live--;free(p);}
}
int main(void) {
    fitset_allocator a={0,allocate,release}; fitset_builder *b=0; fitset_model *m=0;
    assert(!fitset_builder_create(&a,&b)); uint32_t id;
    assert(!fitset_add_universe(b,65,0,&id)); assert(id==0);
    uint32_t values[]={0,64};
    assert(!fitset_add_variable(b,0,values,2,0,&id));
    uint32_t pairs[][2]={{0,64},{64,0}};
    assert(!fitset_add_relation(b,0,0,pairs,2,&id));
    assert(!fitset_add_binary(b,0,0,0));
    assert(!fitset_compile(b,&m)); fitset_builder_destroy(b);
    assert(fitset_model_variables(m)==1);
    fitset_options options; fitset_options_default(&options); options.mode=FITSET_PROPAGATE;
    uint64_t bytes; uint32_t alignment;
    assert(!fitset_workspace_size(m,&options,&bytes,&alignment));
    void *workspace=allocate(0,bytes,alignment); fitset_solver *solver=0;
    assert(!fitset_solver_init(m,&options,workspace,bytes,&solver));
    fitset_metrics_record metrics={.struct_size=sizeof(metrics)};
    const unsigned before=live;
    do { uint64_t used; assert(!fitset_step(solver,1,&used)); assert(used<=1);
         assert(!fitset_metrics(solver,&metrics)); } while(metrics.state==FITSET_RUNNING);
    assert(metrics.state==FITSET_UNSAT); assert(live==before);
    fitset_solver_destroy(solver); release(0,workspace,bytes,alignment);
    fitset_model_destroy(m); assert(live==0);
}
