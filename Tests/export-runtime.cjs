// Run with: node --unhandled-rejections=strict Tests/export-runtime.cjs
// No DOM or network dependency: execute the raw JS from the actual Swift template
// against a deterministic frame clock and a minimal HTMLMediaElement stand-in.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');

const source = fs.readFileSync(path.join(__dirname, '../Animuse/Core/HTMExport.swift'), 'utf8');
const match = source.match(/\/\*ANIMUSE-RUNTIME-BEGIN\*\/([\s\S]*?)\/\*ANIMUSE-RUNTIME-END\*\//);
assert(match, 'missing exported runtime markers');

function demo({ withAudio = true, loop = false, spread = false, play = () => Promise.resolve() } = {}) {
  let now = 0, counter = 0, plays = 0;
  const events = {}, nodes = {}, rafs = new Map();
  function el(name) {
    if (!withAudio && name === 'voice') return null;
    if (!nodes[name]) {
      nodes[name] = {
        hidden: true, style: {}, attrs: {},
        setAttribute(key, value) { this.attrs[key] = value; },
        addEventListener(key, fn) { events[name + '_' + key] = fn; }
      };
    }
    return nodes[name];
  }
  const audio = el('voice');
  if (audio) {
    Object.assign(audio, {
      paused: true, ended: false, readyState: 0, duration: 6, currentTime: 0,
      pause() { this.paused = true; },
      play() { plays++; this.paused = false; this.ended = false; return play(); }
    });
  }
  // The layer's opacity doubles as a frame index, avoiding any dependence on rasterization.
  el('animuse-data').textContent = JSON.stringify({
    n: spread ? 3 : 121, d: 4, fps: 30, loop, spread,
    layers: [{ id: 'L1', o: Array.from({ length: 121 }, (_, i) => i) }]
  });
  const ctx = {
    document: { getElementById: el, hidden: false, addEventListener(key, fn) { events[key] = fn; } },
    window: { addEventListener(key, fn) { events[key] = fn; } },
    performance: { now: () => now },
    requestAnimationFrame(cb) { rafs.set(++counter, cb); return counter; },
    cancelAnimationFrame(id) { rafs.delete(id); }
  };
  vm.runInNewContext(match[1], ctx);
  function tick(ms) {
    now += ms;
    const calls = [...rafs.values()];
    rafs.clear();
    calls.forEach(fn => fn());
  }
  return {
    el, audio, events, tick, ctx, player: ctx.window.Animuse,
    frame: () => el('L1').attrs.opacity, pending: () => rafs.size, plays: () => plays
  };
}

async function run() {
  // Hold during loading and buffering; continue after a short track ends.
  let a = demo();
  a.player.start();
  a.tick(500); assert.equal(a.frame(), 0);
  a.audio.readyState = 3;
  a.audio.currentTime = 1;
  a.tick(500); assert.equal(a.frame(), 30);
  a.audio.readyState = 1;
  a.tick(1500); assert.equal(a.frame(), 30);
  Object.assign(a.audio, { readyState: 3, currentTime: 2, ended: true });
  a.tick(100); assert.equal(a.frame(), 60);
  a.tick(1000); assert.equal(a.frame(), 90);
  a.tick(1200); assert.equal(a.frame(), 120);
  assert(a.audio.paused); assert.equal(a.pending(), 0);

  // A long track must stop at the clip boundary. Replaying starts at zero.
  a = demo();
  a.player.start();
  Object.assign(a.audio, { readyState: 3, currentTime: 4.01 });
  a.tick(4010); assert(a.audio.paused); assert.equal(a.frame(), 120);
  a.player.start(); assert.equal(a.audio.currentTime, 0); assert.equal(a.frame(), 0);

  for (const play of [() => Promise.reject(Error('blocked')), () => { throw Error('sync'); }]) {
    a = demo({ play });
    a.player.start();
    await Promise.resolve();
    assert(!a.el('sound-status').hidden);
    a.tick(1000); assert.equal(a.frame(), 30);
  }

  a = demo({ loop: true });
  a.player.start();
  Object.assign(a.audio, { readyState: 3, currentTime: 4 });
  a.tick(4000);
  assert.equal(a.plays(), 2); assert.equal(a.pending(), 1); assert.equal(a.frame(), 0);

  a = demo({ withAudio: false });
  a.player.start();
  a.tick(1000); assert.equal(a.frame(), 30);
  a.ctx.document.hidden = true;
  a.events.visibilitychange(); assert.equal(a.pending(), 0);
  a.tick(10000); assert.equal(a.frame(), 30);
  a.ctx.document.hidden = false;
  a.events.play_click(); a.tick(500); assert.equal(a.frame(), 45);
  a.events.pagehide(); assert.equal(a.pending(), 0);

  // Three poses sampled over four seconds must not finish after 2/30 s.
  a = demo({ withAudio: false, spread: true });
  a.player.start();
  a.tick(2000); assert.equal(a.frame(), 1);
  a.tick(2000); assert.equal(a.frame(), 2);

  // A rejected Promise from a previous replay should not mute the current run.
  let fail;
  a = demo({ play: () => fail ? Promise.resolve() : new Promise((_, reject) => { fail = reject; }) });
  a.player.start(); a.player.start();
  fail(Error('old playback'));
  await Promise.resolve();
  assert(a.el('sound-status').hidden); assert.equal(a.pending(), 1);

  a = demo(); a.player.start();
  a.tick(5100); assert(!a.el('sound-status').hidden);
  a.tick(1000); assert.equal(a.frame(), 30);
  console.log('PASS: HTML export playback, timing, lifecycle, error handling and replay');
}
run().catch(err => { console.error(err); process.exitCode = 1; });
