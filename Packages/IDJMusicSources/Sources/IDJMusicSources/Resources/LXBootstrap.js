// Derived from iDuanJu STV/Music/MusicLXSource.swift @8c7bea88f4dc6c8352c81f448fd6e86efa079bd5 (GPL-3.0).
// See THIRD_PARTY_NOTICES.md for exact transformations.
(function(g) {
  const EVENT_NAMES = { request: 'request', inited: 'inited', updateAlert: 'updateAlert' };
  let _requestHandler = null;
  let _initedData = null;
  let _updateAlert = null;
  let _dispatching = false;
  let _readyResolve = null;
  const nativeHost = g.__host;
  function lxCall(name, args) {
    return JSON.parse(nativeHost(name, JSON.stringify(args || {})));
  }
  function bytesFromAny(obj) {
    if (obj instanceof Uint8Array) return obj;
    if (ArrayBuffer.isView(obj)) return new Uint8Array(obj.buffer, obj.byteOffset, obj.byteLength);
    if (obj instanceof ArrayBuffer) return new Uint8Array(obj);
    if (Array.isArray(obj)) return new Uint8Array(obj);
    return new Uint8Array(0);
  }
  function toBase64(data) {
    if (typeof data === 'string') return lxCall('b64.enc', { text: data, enc: 'utf8' });
    const u8 = bytesFromAny(data);
    let bin = '';
    for (let i = 0; i < u8.length; i++) bin += String.fromCharCode(u8[i]);
    return lxCall('b64.enc', { text: bin, enc: 'latin1' });
  }
  function fromBase64(b64) {
    const bin = lxCall('b64.dec', { b64: String(b64 || ''), enc: 'latin1' });
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i) & 0xff;
    out.toString = (fmt) => lxBufToString(out, fmt);
    return out;
  }
  function lxBufFrom(data, encoding) {
    if (data instanceof Uint8Array) {
      const c = new Uint8Array(data);
      c.toString = (fmt) => lxBufToString(c, fmt);
      return c;
    }
    if (data instanceof ArrayBuffer || ArrayBuffer.isView(data)) {
      const c = new Uint8Array(bytesFromAny(data));
      c.toString = (fmt) => lxBufToString(c, fmt);
      return c;
    }
    if (Array.isArray(data)) {
      const c = new Uint8Array(data);
      c.toString = (fmt) => lxBufToString(c, fmt);
      return c;
    }
    const enc = String(encoding || 'utf8').toLowerCase();
    const b64 = lxCall('b64.enc', { text: String(data || ''), enc: enc === 'utf-8' ? 'utf8' : enc });
    return fromBase64(b64);
  }
  function lxBufToString(buf, format) {
    const enc = String(format || 'utf8').toLowerCase();
    const b64 = toBase64(buf);
    if (enc === 'base64') return b64;
    return lxCall('b64.dec', { b64: b64, enc: enc === 'utf-8' ? 'utf8' : enc });
  }
  if (typeof g.Buffer === 'undefined') {
    g.Buffer = {
      from: (data, enc) => lxBufFrom(data, enc),
      alloc: (size, fill) => {
        const out = new Uint8Array(Number(size) || 0);
        if (fill !== undefined) out.fill(typeof fill === 'number' ? fill : 0);
        out.toString = (fmt) => lxBufToString(out, fmt);
        return out;
      },
      byteLength: (data, enc) => lxBufFrom(data, enc).length,
      isBuffer: (x) => x instanceof Uint8Array,
      concat: (list) => {
        const total = list.reduce((a, b) => a + b.length, 0);
        const out = new Uint8Array(total);
        let off = 0;
        for (const b of list) { out.set(b, off); off += b.length; }
        out.toString = (fmt) => lxBufToString(out, fmt);
        return out;
      },
    };
  }
  if (typeof g.window === 'undefined') g.window = g;
  if (typeof g.self === 'undefined') g.self = g;
  if (typeof g.global === 'undefined') g.global = g;
  const _scriptInfo = Object.freeze(__IDJ_SCRIPT_INFO__);
  const _rawScript = _scriptInfo.rawScript || '';
  if (typeof g.URLSearchParams === 'undefined') {
    g.URLSearchParams = function URLSearchParams(init) {
      this._p = [];
      if (typeof init === 'string') {
        const s = init.startsWith('?') ? init.slice(1) : init;
        if (s) for (const part of s.split('&')) {
          const idx = part.indexOf('=');
          const k = decodeURIComponent((idx >= 0 ? part.slice(0, idx) : part).replace(/\+/g, ' '));
          const v = decodeURIComponent((idx >= 0 ? part.slice(idx + 1) : '').replace(/\+/g, ' '));
          this._p.push([k, v]);
        }
      } else if (init && typeof init === 'object') {
        for (const k of Object.keys(init)) this._p.push([k, String(init[k])]);
      }
    };
    g.URLSearchParams.prototype.append = function(k, v) { this._p.push([String(k), String(v)]); };
    g.URLSearchParams.prototype.set = function(k, v) { this.delete(k); this._p.push([String(k), String(v)]); };
    g.URLSearchParams.prototype.get = function(k) { const f = this._p.find((x) => x[0] === String(k)); return f ? f[1] : null; };
    g.URLSearchParams.prototype.has = function(k) { return this._p.some((x) => x[0] === String(k)); };
    g.URLSearchParams.prototype.delete = function(k) { this._p = this._p.filter((x) => x[0] !== String(k)); };
    g.URLSearchParams.prototype.forEach = function(cb) { this._p.forEach(([k, v]) => cb(v, k, this)); };
    g.URLSearchParams.prototype.toString = function() { return this._p.map(([k, v]) => encodeURIComponent(k) + '=' + encodeURIComponent(v)).join('&'); };
  }
  if (typeof g.URL === 'undefined') {
    g.URL = function URL(input) {
      const str = String(input || '');
      const m = /^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^\/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/.exec(str);
      this.href = str;
      this.protocol = m ? m[1] : 'https:';
      this.host = m ? m[2] : '';
      const hp = this.host.split(':');
      this.hostname = hp[0] || '';
      this.port = hp[1] || '';
      this.origin = this.protocol + '//' + this.host;
      this.pathname = m && m[3] ? m[3] : '/';
      this.search = m && m[4] ? m[4] : '';
      this.hash = m && m[5] ? m[5] : '';
      this.searchParams = new g.URLSearchParams(this.search);
    };
    g.URL.prototype.toString = function() {
      const q = this.searchParams.toString();
      return this.origin + this.pathname + (q ? '?' + q : '') + this.hash;
    };
  }
  if (typeof g.process === 'undefined') g.process = { env: {}, versions: {}, platform: 'darwin', nextTick: (fn) => Promise.resolve().then(fn) };
  if (typeof g.TextEncoder === 'undefined') {
    g.TextEncoder = function TextEncoder() {};
    g.TextEncoder.prototype.encode = (s) => lxBufFrom(String(s || ''), 'utf8');
  }
  if (typeof g.TextDecoder === 'undefined') {
    g.TextDecoder = function TextDecoder(enc) { this.encoding = enc || 'utf-8'; };
    g.TextDecoder.prototype.decode = (b) => lxBufToString(b, this.encoding);
  }
  if (typeof g.crypto === 'undefined') {
    g.crypto = {
      getRandomValues: (arr) => {
        const rnd = fromBase64(lxCall('crypto.randomBytes', { size: arr.byteLength || arr.length || 16 }));
        const u8 = new Uint8Array(arr.buffer, arr.byteOffset, arr.byteLength);
        u8.set(rnd.subarray(0, u8.length));
        return arr;
      },
    };
  }
  if (typeof g.atob === 'undefined') g.atob = (s) => lxCall('b64.dec', { b64: String(s || ''), enc: 'latin1' });
  if (typeof g.btoa === 'undefined') g.btoa = (s) => lxCall('b64.enc', { text: String(s || ''), enc: 'latin1' });
  // Timers are pumped by the C job-drain hook only while an operation is active.
  let timerID = 1;
  const timers = new Map();
  function scheduleTimer(fn, ms, repeat, args) {
    if (typeof fn !== 'function') throw new TypeError('timer callback must be a function');
    if (timers.size >= 64) throw new Error('timer limit exceeded');
    const delay = Math.min(600000, Math.max(repeat ? 1 : 0, Number(ms) || 0));
    const id = timerID++;
    timers.set(id, {fn, args, delay, repeat, due: Date.now() + delay});
    return id;
  }
  g.setTimeout = (fn, ms, ...args) => scheduleTimer(fn, ms, false, args);
  g.setInterval = (fn, ms, ...args) => scheduleTimer(fn, ms, true, args);
  g.clearTimeout = g.clearInterval = id => { timers.delete(id); };
  g.__idjRunNextTimer = () => {
    let selected = null, id = null;
    for (const [key, timer] of timers) {
      if (!selected || timer.due < selected.due) { selected = timer; id = key; }
    }
    if (!selected) return false;
    lxCall('timer.wait', {ms: Math.max(0, selected.due - Date.now())});
    if (selected.repeat) selected.due = Date.now() + selected.delay;
    else timers.delete(id);
    selected.fn(...selected.args);
    return true;
  };
  if (typeof g.queueMicrotask === 'undefined') g.queueMicrotask = fn => Promise.resolve().then(fn);
  if (typeof g.console === 'undefined') g.console = { log: () => {}, warn: () => {}, error: () => {}, info: () => {}, debug: () => {}, table: () => {}, trace: () => {} };
  function httpOptions(url, options) {
    options = options || {};
    let address = String(url || '');
    if (options.qs && typeof options.qs === 'object') {
      const parsed = new URL(address);
      for (const key of Object.keys(options.qs)) parsed.searchParams.append(key, String(options.qs[key]));
      address = String(parsed);
    }
    const payload = {url:address, method:String(options.method || 'GET').toUpperCase(),
      headers:options.headers || {}, hasBody:Object.prototype.hasOwnProperty.call(options,'body'),
      body:options.body, form:options.form, formData:options.formData,
      binary:options.binary === true || options.encoding === null,
      timeout:typeof options.timeout === 'number' ? options.timeout : 15000};
    if (payload.hasBody && (options.body instanceof ArrayBuffer || ArrayBuffer.isView(options.body))) {
      payload.bodyBase64 = toBase64(options.body); delete payload.body;
    }
    return payload;
  }
  function httpResponse(resp, options) {
    if (resp && resp.error) throw new Error(resp.error);
    resp = resp || {}; options = options || {};
    const text = typeof resp.body === 'string' ? resp.body : '';
    let body = text, json;
    try { json = JSON.parse(text); } catch (_) {}
    if (options.binary === true || options.encoding === null) body = fromBase64(resp.bodyBase64 || '');
    else if (options.json !== false && json !== undefined) body = json;
    return {statusCode:resp.statusCode || 0, statusMessage:resp.statusMessage || '',
      headers:resp.headers || {}, body, raw:text, text, json};
  }
  if (typeof g.fetch === 'undefined') {
    g.fetch = async (url, init) => {
      const resp = httpResponse(lxCall('http', httpOptions(url,init)), {json:false});
      return {ok:resp.statusCode >= 200 && resp.statusCode < 300, status:resp.statusCode,
        headers:resp.headers, text:async()=>resp.text, json:async()=>JSON.parse(resp.text)};
    };
  }
  const lx = {
    EVENT_NAMES,
    version: '2.0.0',
    env: 'mobile',
    currentScriptInfo: _scriptInfo,
    on(eventName, handler) {
      if (eventName === EVENT_NAMES.request && typeof handler === 'function') _requestHandler = handler;
    },
    send(eventName, data) {
      if (eventName === EVENT_NAMES.inited) { _initedData = data || {}; if (_readyResolve) _readyResolve(); }
      else if (eventName === EVENT_NAMES.updateAlert) _updateAlert = data || null;
      return Promise.resolve();
    },
    request(url, options, callback) {
      if (typeof options === 'function') { callback = options; options = {}; }
      options = options || {};
      let cancelled = false;
      Promise.resolve().then(() => {
        if (cancelled) return;
        try {
          const response = httpResponse(lxCall('http', httpOptions(url, options)), options);
          if (!cancelled && typeof callback === 'function') callback(null,response,response.body);
        } catch (error) {
          if (!cancelled && typeof callback === 'function') callback(error,null,null);
        }
      });
      // Upstream synchronous host is serialized on the VM thread. Cancellation
      // suppresses pending callbacks; session.close cancels native in-flight I/O.
      return () => { cancelled = true; };
    },
    utils: {
      buffer: {
        from: (data, encoding) => lxBufFrom(data, encoding),
        bufToString: (buf, format) => lxBufToString(buf, format),
      },
      crypto: {
        md5: (s) => lxCall('crypto.md5', { text: String(s || '') }),
        randomBytes: (n) => fromBase64(lxCall('crypto.randomBytes', { size: n === undefined ? 16 : Number(n) })),
        aesEncrypt: (buf, mode, key, iv) => fromBase64(lxCall('crypto.aes', {
          op: 'encrypt', mode: String(mode || 'aes-128-ecb'), data: toBase64(buf),
          key: toBase64(typeof key === 'string' ? lxBufFrom(key, 'utf8') : key),
          iv: iv ? toBase64(typeof iv === 'string' ? lxBufFrom(iv, 'utf8') : iv) : '',
        })),
        aesDecrypt: (buf, mode, key, iv) => fromBase64(lxCall('crypto.aes', {
          op: 'decrypt', mode: String(mode || 'aes-128-ecb'), data: toBase64(buf),
          key: toBase64(typeof key === 'string' ? lxBufFrom(key, 'utf8') : key),
          iv: iv ? toBase64(typeof iv === 'string' ? lxBufFrom(iv, 'utf8') : iv) : '',
        })),
        rsaEncrypt: (buf, key) => fromBase64(lxCall('crypto.rsa', { data: toBase64(buf), key: String(key || '') })),
      },
      zlib: Object.fromEntries(['gzip','gunzip','deflate','inflate','deflateRaw','inflateRaw'].flatMap(operation => {
        const run = buf => fromBase64(lxCall('zlib.'+operation,{data:toBase64(buf)}));
        return [[operation,run],[operation+'Sync',run]];
      })),
    },
  };
  g.lx = lx;
  g.globalThis = g;
  g.__idjWaitInit = async () => {
    if (!_initedData) await new Promise(resolve => { _readyResolve = resolve; });
    if (typeof _requestHandler !== 'function') throw new Error('LX source missing request handler');
    return {inited: _initedData, hasHandler: true, updateAlert: _updateAlert};
  };
  g.__lxGetInited = () => ({ inited: _initedData, hasHandler: typeof _requestHandler === 'function', updateAlert: _updateAlert });
  g.__lxDispatch = async (payload) => {
    if (typeof _requestHandler !== 'function') throw new Error('LX source missing request handler');
    _dispatching = true;
    try { return await _requestHandler(payload); } finally { _dispatching = false; }
  };
  g.__lxDispatchFirst = async (items) => {
    if (typeof _requestHandler !== 'function') throw new Error('LX source missing request handler');
    _dispatching = true;
    try {
      for (const item of items || []) {
        try {
          const res = await _requestHandler(item.payload);
          const s = typeof res === 'string' ? res.trim()
            : (res && typeof res === 'object' ? String(res.url || res.musicUrl || res.data || '').trim() : '');
          if (s.startsWith('http://') || s.startsWith('https://')) {
            return { quality: item.quality, result: res };
          }
        } catch (_) {}
      }
      return null;
    } finally {
      _dispatching = false;
    }
  };
})(globalThis);
