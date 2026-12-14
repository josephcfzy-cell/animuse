// Validate a generated .animuse and its actual self-contained HTML export without a browser.
'use strict';
const fs = require('node:fs'), vm = require('node:vm'), path = require('node:path'), assert = require('node:assert/strict');
const dir = process.argv[2] || path.join(__dirname, 'Generated');
const read = name => fs.readFileSync(path.join(dir, name), 'utf8');
const plan = JSON.parse(read('Robot-and-Star.storyboard.json'));
const project = JSON.parse(read('Robot-and-Star.animuse'));
const html = read('Robot-and-Star.preview.html');
const source = html.match(/\/\*ANIMUSE-RUNTIME-BEGIN\*\/([\s\S]*?)\/\*ANIMUSE-RUNTIME-END\*\//);
const documentData = html.match(/<script type="application\/json" id="animuse-data">([\s\S]*?)<\/script>/);
assert(source && documentData, 'The preview must contain the actual Animuse exporter runtime and timeline');
const frames = JSON.parse(documentData[1]);
assert.equal(project.duration, 20);
assert.equal(frames.d, 20);
assert.ok(plan.shots.length >= 3 && plan.shots.length <= 6);
assert.ok(Array.isArray(project.layers) && project.layers.length > 8);
assert.ok(project.markers.length >= plan.shots.length);
assert.ok(frames.n > 1);

const nodes = new Map();
const el = k => {
  if (k === 'voice') return null;
  if (!nodes.has(k)) nodes.set(k, {
    hidden: false, style: {}, attrs: {}, textContent: '',
    setAttribute(k, v) { this.attrs[k] = v; },
    addEventListener() {}
  });
  return nodes.get(k);
};
el('animuse-data').textContent = documentData[1];
const context = {
  window: { addEventListener() {} },
  document: { getElementById: el, hidden: false, addEventListener() {} },
  performance: { now: () => 0 },
  requestAnimationFrame() { return 1; },
  cancelAnimationFrame() {}
};
vm.runInNewContext(source[1], context, { timeout: 2000 });
let start = 0;
const signatures = plan.shots.map(shot => {
  const f = Math.round(((start + shot.duration / 2) / frames.d) * (frames.n - 1));
  start += shot.duration;
  // Supply only bounded numeric data to the generated runtime.
  vm.runInNewContext('window.Animuse.render(' + f + ')', context, { timeout: 1000 });
  const signature = frames.layers.map(layer => {
    const a = el(layer.id).attrs;
    return [a.opacity ?? 1, a.transform ?? null];
  });
  return JSON.stringify(signature);
});
assert.ok(Math.abs(start - 20) < 1e-6, 'Every second belongs to the storyboard');
assert.equal(new Set(signatures).size, plan.shots.length, 'Shot midpoint render states must be distinct');
console.log('Demo OK: editable 20s project, ' + plan.shots.length + ' shots, and distinct frames from the actual HTML exporter.');
