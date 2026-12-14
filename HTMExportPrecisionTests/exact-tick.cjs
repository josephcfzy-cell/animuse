// Drive the shipped playback clock at chosen wall-clock instants with a
// constrained fake DOM, then rasterize the resulting SVG separately.
'use strict';
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const assert=require('node:assert/strict');
const file=process.argv[2];
const payload=fs.readFileSync(file,'utf8');
const trusted=fs.readFileSync(path.join(__dirname,'../Animuse/Core/HTMExport.swift'),'utf8');
function runtime(text) {
  return text.match(/\/\*ANIMUSE-RUNTIME-BEGIN\*\/([\s\S]*?)\/\*ANIMUSE-RUNTIME-END\*\//)[1]
    .trim().split('\n').map(line=>line.trim()).join('\n');
}
const source=runtime(trusted);
assert.equal(runtime(payload),source);
const data=JSON.parse(payload.match(/<script type="application\/json" id="animuse-data">([\s\S]*?)<\/script>/)[1]);
assert(data.n>=2 && data.n<=3601);
const state=Object.create(null),nodes=new Map();
let now=0,last=0,waiting=new Map();
const node=id=>{
  if(id==='voice')return null;
  if(!nodes.has(id)){
    const a=state[id]=Object.create(null);
    nodes.set(id,{style:{},hidden:false,addEventListener(){},setAttribute(k,v){a[k]=String(v);}});
  }
  return nodes.get(id);
};
node('animuse-data').textContent=JSON.stringify(data);
const context=vm.createContext({
  document:{getElementById:node,hidden:false,addEventListener(){}},
  window:{addEventListener(){}},performance:{now:()=>now},
  requestAnimationFrame(fn){waiting.set(++last,fn);return last;},cancelAnimationFrame(i){waiting.delete(i);}
},{codeGeneration:{strings:false,wasm:false}});
new vm.Script(source).runInContext(context,{timeout:3000});
context.window.Animuse.start();
for(const [i,t] of process.argv.slice(3).map(Number).entries()){
  assert(Number.isFinite(t) && t>=now && t*0.001 < data.d);
  now=t;
  const running=[...waiting.values()];
  assert.equal(running.length,1);
  waiting.clear(); running[0](now);
  console.log(JSON.stringify([i,state]));
}
