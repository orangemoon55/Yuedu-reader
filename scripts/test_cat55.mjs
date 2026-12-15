// Run with `node scripts/test_cat55.mjs`. Do not import the host entry point:
// it installs process hooks, starts listeners and loads bundle workers.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { EventEmitter } from 'node:events';
import { test } from 'node:test';
import vm from 'node:vm';

const base = new URL('../Packages/YingxiaFilmUI/', import.meta.url);
const read = path => readFileSync(new URL(path, base), 'utf8');
const main = read('Sources/YingxiaFilmCore/RuntimeResources/NodeHost/main.mjs');
assert.equal(main, read('Runtime/NodeHost/main.mjs'), 'NodeHost mirrors differ');
function section(from, to) {
    const start = main.indexOf(from), end = main.indexOf(to, start);
    assert.ok(start >= 0 && end > start, `Missing host code after ${from}`);
    return main.slice(start, end);
}
// Execute the shipped route dispatch, body, retry, status and decoding logic.
// Only synthetic objects reach the in-memory transport. No socket or bundle.
const dispatch = new vm.Script(section('function withPage(', '// Starts take turns') +
    section('async function sendFresh(', 'async function relocate(') + '\ncall', { filename: 'NodeHost/main.mjs' });
const api = '/spider/example/4', video = { vod_id: 'a', vod_name: '样片' };
const classes = [{ type_id: '2', type_name: '电视剧' }];
function source(handler) {
    const requests = [], deadlines = [];
    const instance = { context: { pageWatchers: new Set() }, controller: new AbortController(),
        started: new Set(), port: 12001, ports: [12001], alive: pending => pending };
    const call = dispatch.runInNewContext({
        AbortSignal: {
            any: signals => AbortSignal.any(signals),
            timeout(ms) {
                const controller = new AbortController();
                deadlines.push({ controller, ms });
                return controller.signal;
            },
        },
        bindDanmaku() {}, rememberTitles() {}, loopbackPage: page => page, log() {},
        pushSupportResult: JSON.parse,
        async request(url, options) {
            const path = new URL(url).pathname;
            const req = { ...options, path, body: options.body ? JSON.parse(options.body) : undefined };
            requests.push(req);
            if (path === api + '/init') return { status: 404, text: '' };
            return handler(req, deadlines);
        },
    });
    const run = async (params, signal) => JSON.parse((await call(instance, { catPawOpen: api, ...params }, signal)).result);
    return { requests, deadlines, run };
}
const ok = body => ({ status: 200, text: JSON.stringify(body) });
const browse = { t: '2', pg: '1', ac: 'detail' };

test('home, category, pagination and reset send both Cat dialects', async () => {
    const filters = { by: 'time' };
    const home = { class: classes, filters: { 2: [{ key: 'by', init: 'time', value: [{ n: '最新', v: 'time' }] }] } };
    const { requests, run } = source(({ path, method, body, maximumBytes }) => {
        assert.equal(method, 'POST');
        assert.equal(maximumBytes, 8 * 1024 * 1024);
        if (path === api + '/home') {
            assert.deepEqual(body, { filter: true });
            return ok({ code: 200, data: home });
        }
        assert.equal(path, api + '/category');
        assert.equal(body.tid, body.id);
        assert.equal(body.pg, body.page);
        assert.deepEqual(body.extend, body.filters);
        return ok({ code: 1, data: { videos: body.extend.by ? [video] : [], page_count: 3 } });
    });
    assert.deepEqual(await run({}), homeWithStatus(home));
    const result = await run({ ...browse, pg: '2', filters: JSON.stringify(filters) });
    assert.deepEqual(requests[2].body, { id: '2', tid: '2', page: 2, pg: 2, filters, extend: filters, filter: true });
    assert.deepEqual(result.list, [video]);
    assert.equal(result.pagecount, 3);
    assert.deepEqual((await run(browse)).list, []);
    assert.deepEqual(requests[3].body.filters, {});
    assert.equal(requests.length, 4); // one optional init; no implicit retry on an empty result
});
function homeWithStatus(home) { return { code: 200, ...home }; }

test('one data wrapper, one JSON string, arrays and directories', async () => {
    for (const body of [[video], { list: [video] }, { data: [video] }, { videos: [video] },
        { data: { list: [video] } }, { data: JSON.stringify({ videos: [video] }) },
        JSON.stringify({ data: { list: [video] } }), { error: {}, status: 'ok', list: [video] }]) {
        const { run } = source(() => ok(body));
        assert.deepEqual((await run(browse)).list, [video]);
    }
    const response = { dirs: [video], filters: { 2: [] }, pagecount: '5' };
    assert.deepEqual(await source(() => ok(response)).run(browse), response);
    const wrapped = { pages: 9, filters: { 2: [] }, data: { list: [video] } };
    const page = await source(() => ok(wrapped)).run(browse);
    assert.equal(page.pagecount, 9);
    assert.deepEqual(page.filters, wrapped.filters);
    assert.deepEqual((await source(() => ok({ type: classes })).run({})).class, classes);
});

test('business errors at either layer and malformed responses are distinct from empty lists', async () => {
    for (const body of [{ code: 403, msg: '请登录', data: { list: [video] } },
        { status: 'error', list: [] }, { status_code: 400 }, { error: { message: '站点维护' } },
        { success: false, list: [] }, { data: { errno: 1, list: [] } }, { data: { success: 'false' } }]) {
        await assert.rejects(source(() => ok(body)).run(browse), /猫源返回错误/);
    }
    for (const body of [{}, { list: 'not an array' }, { data: { data: { list: [video] } } },
        { class: classes }, null, 'bad json']) {
        await assert.rejects(source(() => ok(body)).run(browse), /格式异常/);
    }
    await assert.rejects(source(() => ({ status: 200, text: '' })).run({}), /格式异常/);
    await assert.rejects(source(() => ok({ code: 403, msg: '请登录' })).run(browse), /403.*请登录/);
    await assert.rejects(source(() => ok({ error: 'https://example.invalid/private' })).run(browse),
        err => err.code === 'ERR_CAT_CATALOG' && !err.message.includes('private'));
    assert.deepEqual(await source(() => ok({ list: [] })).run(browse), { list: [] });
});

test('bounded catalog transport, caller cancellation and retries share one deadline', async () => {
    let count = 0;
    const slow = source(({ signal }, deadlines) => {
        if (++count === 1) return { status: 500, text: 'socket hang up' };
        assert.equal(deadlines.length, 1);
        assert.equal(deadlines[0].ms, 15_000);
        deadlines[0].controller.abort(new Error('timer'));
        signal.throwIfAborted();
    });
    await assert.rejects(slow.run(browse), /响应超时/);
    assert.equal(count, 2);
    const caller = new AbortController();
    const cancel = source(({ signal }) => {
        caller.abort(new Error('user cancellation'));
        signal.throwIfAborted();
    });
    await assert.rejects(cancel.run({}, caller.signal), /user cancellation/);
    const tooLarge = source(() => { throw Object.assign(new Error('oversize'), { code: 'ERR_RESPONSE_TOO_LARGE' }); });
    await assert.rejects(tooLarge.run(browse), /8 MB/);
    await assert.rejects(tooLarge.run({ catConfig: '1' }), /16 MB/);
});

test('config, sign-in, search, detail and push support keep their own response shapes', async () => {
    const raw = { code: 403, data: { videos: [video] }, list: [{ ...video, vod_play_url: 'line' }] };
    const { run, requests, deadlines } = source(() => ok(raw));
    for (const params of [{ catConfig: '1' }, { catLogin: 'poll', taskId: 'T' },
        { wd: 'example', pg: '3' }, { ids: 'a' }, { pushSupport: 'clip' }]) {
        assert.deepEqual(await run(params), raw);
    }
    assert.equal(deadlines.length, 0);
    assert.equal(requests[0].path, '/config');
    assert.equal(requests[0].maximumBytes, 16 * 1024 * 1024);
    assert.equal(requests[1].path, '/website/api/login/poll');
    assert.equal(requests[1].body.taskId, 'T');
    assert.deepEqual(requests[3].body, { wd: 'example', page: 3, quick: false });
    assert.deepEqual(requests[4].body, { id: 'a' });
    assert.deepEqual(requests[5].body, { id: 'clip', clip: 'clip' });
    assert.deepEqual(await source(() => ({ status: 404, text: '' })).run({ wd: 'nothing' }), { list: [] });
});

test('the production HTTP reader rejects excessive declared and streamed lengths before buffering', async () => {
    const sourceText = read('Sources/YingxiaFilmCore/RuntimeResources/NodeHost/http-request.mjs');
    const code = sourceText.slice(sourceText.indexOf('export function request(')).replace(/^export /, '');
    for (const declared of [true, false]) {
        let stopped = false;
        const http = { request(_url, _options, accept) {
            const req = new EventEmitter();
            req.destroy = error => { stopped = true; req.emit('error', error); };
            req.end = () => {
                const res = Object.assign(new EventEmitter(), { statusCode: 200, headers: declared ? { 'content-length': '9' } : {} });
                accept(res);
                if (!declared) {
                    assert.equal(stopped, false);
                    res.emit('data', Buffer.alloc(8));
                    assert.equal(stopped, false);
                    res.emit('data', Buffer.alloc(1));
                }
                assert.equal(stopped, true);
            };
            return req;
        } };
        const request = vm.runInNewContext(`${code}\nrequest`, { http, URL, Buffer });
        await assert.rejects(request('http://example.invalid/', { maximumBytes: 8 }), { code: 'ERR_RESPONSE_TOO_LARGE' });
        assert.equal(stopped, true);
    }
});
