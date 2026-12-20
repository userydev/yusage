import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {decodeGemini, requestUsage} from '../../ChromeExtension/gemini.js';
const result = ")]}'\n"+JSON.stringify([{data:{viewer:{condition:{rpcs:{getUsageInfo:{pools:[
  {poolType:'GXU_WEEKLY',percentageUsed:0.213,gxu:{windowRefreshesAt:'2027-01-01T00:00:00Z'}},
  {poolType:'GXU_FIVE_HOURLY',percentageUsed:0,gxu:{windowRefreshesAt:'2026-12-30T21:15:00Z'}},
  {poolType:'OVERAGE_CREDITS',overageCredits:{creditsRemaining:'0'}}
]}}}}}}]);
test('normalize only explicitly reported measurements',()=>{
  assert.deepEqual(decodeGemini(result),{type:'gemini',shortUsed:0,weekUsed:21.3,
    shortReset:Date.parse('2026-12-30T21:15:00Z')/1000,weekReset:Date.parse('2027-01-01T00:00:00Z')/1000,value:0});
  for (const bad of [result.replace('0.213','100'),result.replace('GXU_WEEKLY','unrelated'),'<html>login</html>','[]']) {
    assert.throws(()=>decodeGemini(bad));
  }
});
test('discovery follows only trusted static URLs and reuses the query id',async()=>{
  const data = {};
  const store = {get:async()=>data, set:async x=>Object.assign(data,x), remove:async k=>delete data[k]};
  const files = ['<script src="https://www.gstatic.com/bg3/boq-bard-web/islands/assets/islands-abc.js"></script>',
    'import("./usage-123.js")', 'import("./shared-test.js")','{id:"2/abcd",metadata:{},name:"UsagePageQuery"}',result,result];
  let n=0;
  const request = async (url,opts)=>{
    assert.equal(new URL(url).hostname,n===0||n>=4 ? 'gemini.google.com':'www.gstatic.com');
    assert.equal(opts.credentials,n===0||n>=4 ? 'include':'omit');
    assert.equal(opts.redirect,'manual');
    return new Response(files[n++]);
  };
  for (let i=0;i<2;i++) assert.equal((await requestUsage(store,request)).weekUsed,21.3);
  assert.equal(n,6);
  assert.deepEqual(data,{query:'2/abcd'});
  for (const status of [401,403,429]) {
    let calls=0;
    await assert.rejects(requestUsage(store,async()=>{calls++;return new Response('',{status});}), /login|limit/);
    assert.equal(calls,1);
  }
});
test('fixed native origin, minimal privileges',()=>{
  const manifest=JSON.parse(readFileSync('ChromeExtension/manifest.json'));
  const id=createHash('sha256').update(Buffer.from(manifest.key,'base64')).digest('hex').slice(0,32)
    .replace(/./g, c=>String.fromCharCode(97+parseInt(c,16)));
  for(const f of ['scripts/install-chrome.sh','Sources/YUsage/ChromeBridge.swift']) {
    assert.ok(readFileSync(f,'utf8').includes('chrome-extension://'+id+'/'));
  }
  assert.deepEqual(manifest.permissions.sort(),['alarms','nativeMessaging','storage']);
  assert.equal(manifest.content_scripts,undefined);
});
test('alarm is 10 minutes, concurrent startup runs once, 429 is not retried manually',async()=>{
  let n=0, scheduled;
  const saved={query:'2/mock'};
  const event=()=>({addListener(fn){this.fn=fn;}});
  globalThis.chrome={alarms:{get:async()=>scheduled,create:async(name,opts)=>{scheduled=opts;},onAlarm:event()},
    runtime:{id:'mock',getURL:x=>x,onStartup:event(),onInstalled:event(),onMessage:event(),sendNativeMessage:async()=>({ok:true})},
    storage:{local:{get:async()=>saved,set:async x=>Object.assign(saved,x),setAccessLevel(){}}}};
  globalThis.fetch=async()=>{n++;return new Response('',{status:429});};
  await import('../../ChromeExtension/worker.js');
  await Promise.all([chrome.runtime.onStartup.fn(),chrome.runtime.onInstalled.fn()]);
  assert.equal(scheduled.periodInMinutes,10);
  assert.deepEqual(Object.keys(saved.checks).sort(),['colab','flow','gemini','one']);
  for (const entry of Object.values(saved.checks)) {
    assert.equal(entry.status,'limit');
    assert.ok(entry.retry>Date.now()+19*60000);
  }
  await new Promise(resolve=>chrome.runtime.onMessage.fn({type:'refresh'},{id:'mock',url:'popup.html'},resolve));
  assert.equal(n,4);
  saved.checks.colab.retry=0;
  saved.checks.colab.last=Date.now()-600000;
  globalThis.fetch=async url=>{
    assert.equal(new URL(url).pathname,'/tun/m/ccu-info');
    n++;
    return new Response('{"currentBalance":23.76}');
  };
  await chrome.alarms.onAlarm.fn({name:'yusage-google'});
  assert.equal(n,5);
  assert.equal(saved.colab.value,23.76);
  assert.equal(saved.checks.gemini.status,'limit');
});
