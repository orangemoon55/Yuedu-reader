import Foundation

/// The entire pinned official LXHostPreload is evaluated; only these documented
/// protocol adaptations are applied for WebKit and the existing search action.
enum CodaSourceBootstrap {
    static let maximumInfoJSONSize = 2 * 1024 * 1024

    /// The raw script is data here, never interpolated as executable JavaScript.
    /// Keep actual header values (not host placeholders); reject oversized JSON.
    static func scriptInfo(script: String, fallbackName: String = "") throws -> [String: String] {
        try CodaMediaPolicy.validateScript(script)
        guard fallbackName.utf8.count <= 1024 else { throw CodaSourceRuntimeError.invalidScript }
        let header = CustomSourceStore.header(of: script)
        return ["name": header["name"].flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName,
                "description": header["description"] ?? "", "version": header["version"] ?? "",
                "author": header["author"] ?? "", "homepage": header["homepage"] ?? "", "rawScript": script]
    }

    static func source(script: String, fallbackName: String = "") throws -> String {
        let info = try scriptInfo(script: script, fallbackName: fallbackName)
        // rawScript is the complete user file, not bounded display metadata.
        // Keep the metadata limit without introducing another local script ceiling.
        var metadata = info
        metadata.removeValue(forKey: "rawScript")
        let metadataData = try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys])
        guard metadataData.count <= maximumInfoJSONSize else { throw CodaSourceRuntimeError.invalidScript }
        let data = try JSONSerialization.data(withJSONObject: info, options: [.sortedKeys])
        let json = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        let preload = LXHostPreload.script
        return host + "\n" + preload
            + "\n__coda_setup__('readcc-isolated', \(json));" + "\n" + compatibility
    }
    /// Source-independent compatibility only; every request still uses lx.request.
    private static let compatibility = #"""
// Independently implemented from the observed public interface shapes.
(() => {
  'use strict';
  const module = {exports:{}};
  Object.defineProperty(globalThis, 'module', {value:module});
  Object.defineProperty(globalThis, 'exports', {value:module.exports});
  const responseShape = response => {
    const value = response && response.body;
    const binary = ArrayBuffer.isView(value) || value instanceof ArrayBuffer;
    const text = typeof response.text === 'string' ? response.text :
      (typeof value === 'string' ? value : binary ? null : JSON.stringify(value == null ? null : value));
    let json = response.json;
    if (json === undefined) { try { json = JSON.parse(text); } catch (_) { json = null; } }
    // Ceru's body is usable as text AND as parsed JSON. Keep exact wire text,
    // including primitive JSON, without altering lx.request's ordinary callback.
    let body = value;
    if (!binary && text != null) {
      body = new String(text);
      if (json && typeof json === 'object' && !Array.isArray(json)) {
        for (const name of Object.keys(json)) {
          if (!(name in body)) Object.defineProperty(body,name,{value:json[name],enumerable:true,configurable:true});
        }
      }
      for (const [name,item] of Object.entries({text,json,data:json == null ? value : json})) {
        if (!Object.prototype.hasOwnProperty.call(body,name)) {
          Object.defineProperty(body,name,{value:item,enumerable:true,configurable:true});
        }
      }
    }
    return Object.assign({}, response, {body,status:response.statusCode, code:response.statusCode,
      text, json, data:json == null ? value : json});
  };
  Object.defineProperty(globalThis, 'cerumusic', {value:Object.freeze({
    request(url, options) {
      return new Promise((resolve,reject) => lx.request(url,options || {},(error,response) => {
        if(error) reject(error); else resolve(responseShape(response));
      }));
    },
    NoticeCenter:Object.freeze({show(){},hide(){}})
  })});
  let finalized = false;
  Object.defineProperty(globalThis, '__codaSourceDidEvaluate', {value() {
    if(finalized) return;
    finalized = true;
    const plugin = module.exports;
    if(!plugin || typeof plugin.musicUrl !== 'function') return;
    const declared = plugin.sources;
    if(!declared || typeof declared !== 'object' || Array.isArray(declared)) throw Error('CommonJS sources object required');
    const sources = {};
    for(const id of Object.keys(declared)) {
      const item = declared[id];
      if(!item || typeof item !== 'object') continue;
      const qualitys = item.qualitys || item.qualities;
      if(!Array.isArray(qualitys)) continue;
      sources[id] = {name:typeof item.name === 'string' ? item.name : id,
        type:'music', actions:['musicUrl'], qualitys:qualitys.filter(q => typeof q === 'string')};
    }
    if(!Object.keys(sources).length) throw Error('CommonJS source qualities required');
    lx.on(lx.EVENT_NAMES.request, async ({source,action,info}) => {
      if(action !== 'musicUrl' || !sources[source]) throw Error('Unsupported CommonJS action or source');
      const value = await plugin.musicUrl(source,info.musicInfo,info.type);
      const url = typeof value === 'string' ? value : value && value.url;
      if(typeof url !== 'string') throw Error('CommonJS musicUrl must return URL string or {url}');
      return url;
    });
    lx.send(lx.EVENT_NAMES.inited,{sources});
  }});
})();

"""#

    private static let host = #"""
(() => {
  'use strict';
  const post = value => window.webkit.messageHandlers.codaSource.postMessage(JSON.stringify(value));
  const nativeTimers = new Map();
  const schedule = globalThis.setTimeout.bind(globalThis);
  const cancel = globalThis.clearTimeout.bind(globalThis);
  const crypto = (action, args) => {
    const value = prompt('coda.crypto', JSON.stringify({action, args}));
    if (value == null) throw Error('Crypto request rejected');
    return value;
  };
  globalThis.console = Object.freeze({log(){},info(){},warn(){},error(){},debug(){}});
  globalThis.__coda_host__ = {
    call(key, action, payload) {
      const data = JSON.parse(payload);
      switch (action) {
        case 'inited': post({kind:'inited', data}); break;
        case 'reply': post(data.ok ? {kind:'result', id:data.id, data:data.data} : {kind:'failure', id:data.id}); break;
        case 'request': post({kind:'http', id:data.id, url:data.url, options:data}); break;
        case 'cancel': post({kind:'cancelHTTP', id:data.id}); break;
        case 'updateAlert': post({kind:'updateAlert', data}); break;
      }
    },
    setTimeout(key, id, delay) {
      if (nativeTimers.size >= 64) throw Error('Too many timers');
      const token = schedule(() => {nativeTimers.delete(id); globalThis.__coda_native__(key,'timer',JSON.stringify(id));}, Math.min(600000,Math.max(0,delay)));
      nativeTimers.set(id,token);
    },
    clearTimeout(key, id) {
      const token = nativeTimers.get(id);
      if (token !== undefined) { cancel(token); nativeTimers.delete(id); }
    },
    md5(text) { return crypto('md5', [text]); },
    aesEncrypt(data,key,iv,mode) { return crypto('aes', [data,key,iv,mode]); },
    rsaEncrypt(data,key) { return crypto('rsa', [data,key]); },
    randomBytes(size) { return crypto('random', [size]); },
    zlib(data,operation) { return crypto('zlib', [data,operation]); }
  };
  Object.defineProperty(globalThis,'__codaSourceInvoke',{value(id,request) {
    globalThis.__coda_native__('readcc-isolated','call',JSON.stringify({id,...request}));
  }});
  Object.defineProperty(globalThis,'__codaSourceHTTP',{value(id,error,response) {
    globalThis.__coda_native__('readcc-isolated','response',JSON.stringify({id,error,response}));
  }});
})();
"""#
}
