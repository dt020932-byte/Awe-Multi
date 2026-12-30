// SPDX-License-Identifier: GPL-3.0-only
// Run the actual embedded scripts against local fixtures. No network or account required.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const source = ['DYWebScripts', 'DYChatPage'].map(name => readFileSync(new URL(
  '../Packages/AweCore/Sources/AweCore/Message/' + name + '.swift', import.meta.url), 'utf8')).join('\n');
const scripts = Object.fromEntries([...source.matchAll(/static let (\w+) = (?:officialRuntime \+ )?#"""\n([\s\S]*?)\n    """#/g)]
  .map(([, name, code]) => [name, code.replace(/^    /gm, '')]));
const AsyncFunction = (async () => {}).constructor;
const run = (js, args = {}) => new AsyncFunction(...Object.keys(args), js)(...Object.values(args));
const noop = () => {};
const schedule = globalThis.setTimeout;
globalThis.setTimeout = (fn, ms) => schedule(fn, ms === 20000 ? 10 : 0);
globalThis.window = {};
globalThis.location = {hostname: 'www.douyin.com', pathname: '/video/123'};
const calls = [];
let success = true;
const props = {
  shareStore: {awemeInfo: {awemeId: '123'}},
  value: {mixedList: [{uid:'999888777666555444', nickname:'甲'}, {uid:'42', type:'2', nickname:'群'}]},
  closeBoard: noop, handleShareSuccess: noop, handleShareError: noop,
  confirmSharee(user, type, list, callback) {
    calls.push([user.uid, type]);
    if (success !== undefined) callback({success});
    return Promise.resolve();
  },
};
const panel = {textContent:'分享', __reactFiber: {memoizedProps: props}};
globalThis.document = {querySelector: () => panel};
const openSharePanel = () => JSON.parse(new Function('return ' + scripts.openSharePanel)()).state;
assert.equal(openSharePanel(), 'ready');
panel.textContent = '扫码登录';
assert.equal(openSharePanel(), 'login');
panel.textContent = '分享';
location.pathname = '/chat';
assert.equal(openSharePanel(), 'wrong-page');
location.pathname = '/video/123';
await run(scripts.officialRuntime + scripts.shareBridge);
const forward = window.__ddNativeForward;
const send = (recipient, note) => forward.send('123', recipient, note).then(r => r.state);
const user = '1|999888777666555444';
assert.equal((await forward.send('321', user)).state, 'wrong-work');
assert.equal(await send('1|42'), 'missing-recipient');
assert.equal(await send(user, '留言'), 'note-unavailable');
assert.equal(calls.length, 0);
assert.equal(await send(user), 'sent');
assert.equal(await send('2|42'), 'sent');
assert.deepEqual(calls, [['999888777666555444', 'user'], ['42', 'group']]);
success = false;
assert.equal(await send(user), 'rejected');
success = undefined;
assert.equal(await send(user), 'unconfirmed');
success = true;
window.__ddOfficialIM = () => ({buildText: o => ({content:JSON.stringify(o)}),
  adapter:{sendMessage: ({options}) => options.afterSend([[{res:{success:false}}]])}});
assert.equal(await send(user, '留言'), 'note-rejected');
assert.equal(calls.length, 5);
console.log('PASS 视频分享对象、群聊、作品校验、超时、拒绝与附言失败');

let draft = '', clicks = 0;
const zone = {length: () => 1, offsetToPoint: offset => ({line:0, offset}),
  getLine: () => ({hasLineMarker: () => false, getOps: () => [{insert: draft + '\n'}]})};
const editor = {getContentState: () => ({getZoneState: () => zone, replaceText: (_, text) => { draft = text; }}),
  getText: () => draft + '\n', modulesContainer: {get: () => class Range {}}};
const element = {isConnected:true, __reactFiber:{memoizedProps:{editor}}, setAttribute:noop, addEventListener:noop};
const button = {getAttribute:noop, __reactProps:{onClick() { clicks++; draft = ''; }}};
const row = {setAttribute:noop, querySelector: s => s === '[contenteditable]' ? element : {querySelector: () => button}};
document.documentElement = {dataset:{}};
document.querySelector = s => s.endsWith(' [contenteditable]') ? element : row;
globalThis.getComputedStyle = () => ({opacity:'1'});
const conv = {conversationId:'c', toParticipantUserId:'99'};
const store = window.conversationStore = {conversationMap:new Map([['c', conv]]), setCurConversation(c) { this.curConversation = c; }};
const id = 'conversation:c';
const open = (uid, cid = 'c') => run(scripts.officialRuntime + scripts.openJS, {cid, uid, id});
assert.equal(await open('98'), 'wrong-conversation');
assert.equal(await open('99'), 'ok');
const text = '你好 👋';
const edit = () => run(scripts.editorHelpers + scripts.edit, {id, previous:'', text, isDraftWrite:true});
const submit = () => run(scripts.editorHelpers + scripts.send, {id, action:'send', expected:text});
assert.equal(JSON.parse(await edit()).text, text);
store.curConversation = {conversationId:'other'};
assert.equal(await edit(), 'conversationChanged');
assert.equal(await submit(), 'sendUnavailable');
assert.equal(await run(scripts.sendImage, {id}), 'conversationChanged');
assert.equal(clicks, 0);
assert.equal(await open('99'), 'ok');
assert.equal(JSON.parse(await submit()).text, '');
await submit();
assert.equal(clicks, 1);
window.__ddOfficialIM = () => ({adapter:{openConversation({uid}) { store.curConversation = {toParticipantUserId:uid}; }}});
assert.equal(await open('101', ''), 'ok');
assert.equal(await open('', ''), 'no-conversation');
console.log('PASS 切错联系人拦截、文字输入与单次提交、首次会话');

assert.equal(await open('99'), 'ok');
let uploads = 0, confirmed = 0;
const input = {isConnected:true, dispatchEvent() { uploads++; }};
const confirm = {isConnected:true, click() { confirmed++; this.isConnected = false; }};
document.querySelectorAll = () => [];
document.querySelector = s => s.includes('btnSure') ? confirm : s.includes('Modalbox') ? null : {querySelector: () => input};
globalThis.DataTransfer = class {items = {add:noop}; files = []};
globalThis.File = class {};
assert.equal(await run(scripts.sendImage, {id, name:'sample.jpg', mime:'image/jpeg', b64:'AA=='}), 'sent');
assert.deepEqual([uploads, confirmed], [1, 1]);
console.log('PASS 图片选择与单次确认');
