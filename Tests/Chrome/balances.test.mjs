import assert from 'node:assert/strict';
import {test} from 'node:test';
import {decodeOne, decodeFlow, requestFlow, decodeColab, requestColab, requestOne} from '../../ChromeExtension/balances.js';

test('Colab returns paid balance, not a rate, a count or free time',()=>{
  for (const input of [0, 512.55, '512.55']) {
    assert.deepEqual(decodeColab(")]}'\n"+JSON.stringify({currentBalance:input,consumptionRateHourly:9,assignmentsCount:3})),
      [{type:'colab',value:Number(input)}]);
  }
  for (const bad of [null, false, {}, [], '', '-2', -1, 1e12]) {
    assert.throws(()=>decodeColab(JSON.stringify({currentBalance:bad,consumptionRateHourly:0})),/layout/);
  }
});
test('Google One keeps dedicated credits separate, ignoring transaction history and scripts',()=>{
  assert.deepEqual(decodeOne('<script>AI credits remaining: 55</script><p>2,150 Google Flow credits remaining</p> <b>0 AI credits left</b>'),
    [{type:'ai',value:0}]);
  assert.throws(()=>decodeOne('Total credits: 200. Flow spent 20 AI credits'),/layout/);
});
test('no redirects or runtime connections on missing session',async()=>{
  for(const call of [requestColab,requestOne]){
    const urls=[];
    await assert.rejects(call(async(url,options)=>{
      urls.push(new URL(url).pathname);
      assert.equal(options.credentials,'include');
      assert.equal(options.redirect,'manual');
      return {type:'opaqueredirect'};
    }),/login/);
    assert.deepEqual(urls,[call===requestColab?'/tun/m/ccu-info':'/ai/activity']);
  }
});
test('Google One summary uses the balance before Add, not activity amounts or plan limits',()=>{
  for (const balance of ['0','4,200']) {
    assert.deepEqual(decodeOne('<h1>AI credits activity</h1>Plan usage 20,000 AI credits <b>AI credits</b><div>'+balance+
      '</div><button>add Add</button> Your credit activity 185 AI credits remaining'),
      [{type:'ai',value:Number(balance.replace(',',''))}]);
  }
  assert.throws(()=>decodeOne('AI credits activity Your credit activity AI credits 33 add Add'),/layout/);
});
test('Flow accepts measured zero shape, validates reset, rejects incomplete frames',()=>{
  const now = Date.now(), reset = Math.floor(now/1000)+7200;
  assert.deepEqual(decodeFlow([null,null,1,2,null,null,[reset,0]],now),[{type:'flow',value:0,reset}]);
  assert.deepEqual(decodeFlow([43,1,1,2,null,40,[reset+40*86400]],now),[{type:'flow',value:43}]);
  for (const data of [[],[null], [null,null,1,2,null,42,[reset]], [false,null,1,2,null,null,[reset]]]) {
    assert.throws(()=>decodeFlow(data),/layout/);
  }
});
test('Flow sends one balance RPC to the same origin, discards form data and unrelated fields',async()=>{
  let calls=0;
  const reset=Math.floor(Date.now()/1000)+3600;
  const got=await requestFlow(async(url,options)=>{
    const target=new URL(url);
    assert.equal(target.origin,'https://flow.google.com');
    assert.equal(options.redirect,'manual');
    if (++calls===1) {
      assert.equal(options.method,'GET');
      return new Response('<script>{"SNlM0e":"formValue","cfb2h":"v1"}</script>');
    }
    assert.equal(target.searchParams.get('rpcids'),'nzlxg');
    assert.equal(options.method,'POST');
    assert.deepEqual(JSON.parse(options.body.get('f.req')),[[['nzlxg','[]',null,'generic']]]);
    assert.equal(options.body.get('at'),'formValue');
    return new Response(")]}'\n\n123\n"+JSON.stringify([['wrb.fr','nzlxg',JSON.stringify([55,1,2,3,null,55,[reset,0]])]]));
  });
  assert.deepEqual(got,[{type:'flow',value:55,reset}]);
  assert.equal(calls,2);
  await assert.rejects(requestFlow(async()=>new Response('<html>sign in</html>')),/login/);
});
