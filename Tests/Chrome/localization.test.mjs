import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const read = path => readFileSync('ChromeExtension/' + path,'utf8');
const manifest = JSON.parse(read('manifest.json'));
const copy = locale => JSON.parse(read('_locales/' + locale + '/messages.json'));

test('English and Simplified Chinese cover every manifest and popup message', () => {
  assert.equal(manifest.default_locale, 'en');
  const keys = [...read('manifest.json').matchAll(/__MSG_(\w+)__/g),
                ...read('popup.html').matchAll(/data-msg="(\w+)"/g),
                ...read('popup.js').matchAll(/msg\('(\w+)'/g)].map(match => match[1]);
  assert.equal(new Set(keys).size, Object.keys(copy('en')).length);
  for (const locale of ['en','zh_CN']) {
    const messages = copy(locale);
    assert.deepEqual(Object.keys(messages).sort(), [...new Set(keys)].sort());
    for (const key of keys) assert.ok(messages[key].message.trim(), key);
    assert.match(messages.resets.message, /\$1/);
  }
  assert.doesNotMatch(read('popup.js') + read('popup.html'), /[\u4e00-\u9fff]/u);
});

test('native pause prevents the four background requests, then resumes on the next check', async () => {
  let paused = true, requests = 0;
  const saved = {};
  const event = () => ({addListener(listener) {this.run = listener;}});
  globalThis.chrome = {
    alarms: {get: async () => ({}), onAlarm:event()},
    runtime: {onStartup:event(), onInstalled:event(), onMessage:event(),
      sendNativeMessage: async () => ({ok:!paused,paused})},
    storage: {local:{get:async () => saved, set:async data => Object.assign(saved,data), setAccessLevel(){}}}
  };
  globalThis.fetch = async () => { requests++; return new Response('',{status:401}); };
  await import('../../ChromeExtension/worker.js');
  await chrome.runtime.onStartup.run();
  assert.equal(requests, 0);
  assert.equal(Object.keys(saved.checks).length,4);
  for (const check of Object.values(saved.checks)) {
    assert.equal(check.status, 'paused');
    check.last -= 601000;
    check.retry -= 601000;
  }
  paused = false;
  await chrome.alarms.onAlarm.run({name:'yusage-google'});
  assert.equal(requests,4);
});
