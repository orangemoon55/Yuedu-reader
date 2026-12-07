// Retained existing Readcc interface compatibility; every call uses the QuickJS LX host.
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
