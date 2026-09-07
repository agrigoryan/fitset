import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {Fitset,State} from '../bindings/web/fitset.mjs';
const wasm=readFileSync('zig-out/bin/fitset.wasm');const engine=await Fitset.create(wasm);
const input={universes:[{size:2}],variables:[{universe:0},{universe:0}],relations:[{x:0,y:0,pairs:[[0,1],[1,0]]}],binaries:[{x:0,y:1,relation:0}]};
for(let i=0;i<100;i++){
  const model=engine.compile(input),s=engine.createSolver(model,{restrictionCapacity:1,valueCapacity:1});
  let result;do{result=engine.step(s,1);}while(result.state===State.RUNNING);
  assert.equal(result.state,State.SOLVED);const values=engine.values(s);assert.notEqual(values[0],values[1]);
  assert.throws(()=>engine.disposeModel(model));
  engine.reset(s,[{variable:0,values:[1]}]);do{result=engine.step(s,7);}while(result.state===State.RUNNING);assert.deepEqual([...engine.values(s)],[1,0]);
  engine.disposeSolver(s);assert.throws(()=>engine.step(s));engine.disposeModel(model);
}
const other=await Fitset.create(wasm),model=engine.compile(input);
assert.throws(()=>other.createSolver(model));engine.disposeModel(model);other.dispose();
const m=engine.compile(input),s=engine.createSolver(m);engine.cancel(s);assert.equal(engine.step(s).state,State.CANCELLED);engine.dispose();engine.dispose();assert.throws(()=>engine.compile(input));
console.log('Web ownership, copied outputs, reset, cancellation and 100 disposal cycles: PASS');
