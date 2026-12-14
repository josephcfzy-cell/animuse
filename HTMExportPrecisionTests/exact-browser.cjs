const { chromium } = require('playwright');
const fs = require('node:fs'), path = require('node:path');
const { pathToFileURL } = require('node:url');
const assert = require('node:assert/strict');
(async () => {
  const folder=path.resolve(process.argv[2]);
  const clock=JSON.parse(fs.readFileSync(path.join(folder,'clock.json')));
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM||'/usr/bin/chromium',headless:true,args:['--no-sandbox']});
  try {
    const page=await browser.newPage({viewport:{width:480,height:256},offline:true});
    await page.addInitScript(() => {
      let now=0,id=1,callbacks=new Map();
      Object.defineProperty(performance,'now',{value:()=>now});
      window.requestAnimationFrame=f=>{callbacks.set(id,f);return id++;};
      window.cancelAnimationFrame=key=>callbacks.delete(key);
      window.advanceMS=next=>{now=next;const a=[...callbacks.values()];callbacks.clear();for(let f of a) f(now);};
    });
    const failed=[];
    page.on('pageerror',e=>failed.push(e.toString()));
    for (const [label,n,spread] of [['exact',1801,false],['compact',1200,true]]) {
      await page.goto(pathToFileURL(path.join(folder,label==='exact'?'Exact.html':'Compact.html')).href);
      const timing=await page.evaluate(() => { window.Animuse.start();
        let d=Animuse.data;return [d.n,!!d.spread,d.fpsNumerator,d.fpsDenominator]; });
      assert.deepEqual(timing,[n,spread,clock.numerator,clock.denominator]);
      for (let k of [-1,0,1]) {
        let m=(clock.cut+k)*1000*clock.denominator/clock.numerator+0.007;
        await page.evaluate(ms=>window.advanceMS(ms),m);
        await page.screenshot({path:path.join(folder,label+'-'+(k+1)+'.png')});
      }
    }
    assert.deepEqual(failed,[]);
    console.log('PASS O06 offline Chromium tick: source clock and real playback traversed one-frame signals and the sampled baseline.');
  } finally { await browser.close(); }
})().catch(e=>{console.error(e);process.exit(1);});
