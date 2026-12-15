// Re-evaluate the project's own exported HTML timeline at stepped time. Use
// only the vendored, reviewed Swift runtime; never eval arbitrary HTML input.
'use strict';
const fs = require('node:fs'), vm = require('node:vm'), path = require('node:path');
const {once} = require('node:events');
const assert = require('node:assert/strict');
const html = fs.readFileSync(process.argv[2], 'utf8');
const exporter = fs.readFileSync(path.join(__dirname, '../../Animuse/Core/HTMExport.swift'), 'utf8');
function runtime(s) {
  const result = s.match(/\/\*ANIMUSE-RUNTIME-BEGIN\*\/([\s\S]*?)\/\*ANIMUSE-RUNTIME-END\*\//);
  assert(result, 'Missing Animuse runtime');
  return result[1].trim().split('\n').map(line => line.trim()).join('\n');
}
const encoded = html.match(/<script type="application\/json" id="animuse-data">([\s\S]*?)<\/script>/);
assert(encoded, 'No project data');
// Only select between trusted, repository-owned player variants.
// The supplied page never contributes JavaScript to the VM. A non-expanded
// movie still needs to match the original player exactly.
let source = runtime(exporter);
const dataBox = JSON.parse(encoded[1]);
const expanded = dataBox.layers.some(layer =>
  (layer.stencils || [layer]).some(step => step.expandPixel === true));
if (expanded) {
  const patch = exporter.match(/let afterAlpha = "([^"]+)"\s+let adjustment = #"""([\s\S]*?)"""#/);
  assert(patch && source.includes(patch[1]), 'Missing reviewed mask expansion template');
  const update = patch[2].trim().split('\n').map(line => line.trim()).join('\n');
  source = source.replace(patch[1], () => patch[1] + '\n' + update);
}
const embeddedRuntime = runtime(html);
if (embeddedRuntime !== source) {
  // Reproduce the app's two fixed substitutions from the trusted Swift
  // template. The document still cannot supply any executable text.
  const patch = exporter.match(/player = player\.replacingOccurrences\(of:"([^"]+)",\s*with:"([^"]+)"\)\s*let clamp = "([^"]+)"\s*player = player\.replacingOccurrences\(of:clamp,with:clamp \+\s*"([^"]+)"\)/);
  assert(patch && source.includes(patch[1]) && source.includes(patch[3]),
    'Missing reviewed composite-alpha runtime template');
  source = source.split(patch[1]).join(patch[2]).split(patch[3]).join(patch[3] + patch[4]);
}
assert.equal(embeddedRuntime, source, 'Regenerate HTML with this checkout before rendering');
const attributes = Object.create(null), nodes = new Map();
// The SVG runtime only moves a sorted slot among its own siblings. Record
// those moves for the offline XML compositor without evaluating input HTML.
let paintOrder = 0;
function byId(id) {
  if (id === 'voice') return null; // Video stepping is off-line; WAV is muxed exactly once.
  if (!nodes.has(id)) {
    const state = attributes[id] = Object.create(null);
    nodes.set(id, {
      parentNode: {appendChild(node) { node.setAttribute('data-paint-order', ++paintOrder); }},
      style: {}, textContent: '', hidden: false, addEventListener() {},
      setAttribute(k, v) { state[k] = String(v); }
    });
  }
  return nodes.get(id);
}
byId('animuse-data').textContent = encoded[1];
const context = vm.createContext({
  document: { getElementById: byId, hidden: false, addEventListener() {} },
  window: { addEventListener() {} },
  performance: { now: () => 0 },
  requestAnimationFrame() { return 1; }, cancelAnimationFrame() {}
}, {codeGeneration:{strings:false,wasm:false}});
new vm.Script(source).runInContext(context, {timeout:3000});
const {data, render} = context.window.Animuse;
const physical = data.fpsNumerator ? data.d * data.fpsNumerator / data.fpsDenominator : data.d * data.fps;
assert(!data.spread && data.n === Math.ceil(physical - 1e-8) + 1);
assert(data.n > 1 && data.n <= 3601);
async function run() {
  // The endpoint sample belongs to the HTML player, not a duplicate movie frame.
  const requested = process.argv.length > 3 ? process.argv.slice(3).map(Number) :
    Array.from({length:data.n-1}, (_,i) => i);
  for (const f of requested) {
    assert(Number.isInteger(f) && f >= 0 && f < data.n-1);
    render(f);
    if (!process.stdout.write(JSON.stringify([f, attributes]) + '\n'))
      await once(process.stdout, 'drain');
  }
}
run().catch(err => {console.error(err); process.exitCode = 1;});
