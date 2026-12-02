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
            .replacingOccurrences(of: "for (const platform of PLATFORMS)", with: "for (const platform of Object.keys(declared))")
            .replacingOccurrences(of: "if (action !== 'musicUrl') throw new Error('Unsupported action')", with: "if (!['musicUrl','search','lyric','pic'].includes(action)) throw new Error('Unsupported action')")
            .replacingOccurrences(of: "if (typeof result !== 'string' || result.length > 4096 || !/^https?:/i.test(result))", with: "if (action === 'musicUrl' && (typeof result !== 'string' || result.length > 4096 || !/^https:/i.test(result)))")
            .replacingOccurrences(of: "send('reply', { id, ok: true, url: result })", with: "send('reply', { id, ok: true, data: result })")
            + "\n__coda_setup__('readcc-isolated', \(json));"
    }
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
    md5(text) { return crypto('md5', [text]); },
    aesEncrypt(data,key,iv,mode) { return crypto('aes', [data,key,iv,mode]); },
    rsaEncrypt(data,key) { return crypto('rsa', [data,key]); }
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
