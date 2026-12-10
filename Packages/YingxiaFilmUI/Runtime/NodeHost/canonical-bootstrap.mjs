// One node_start; legacy requires main-isolate process.chdir. Yingxia retains real workers.
import fs from 'node:fs';
import path from 'node:path';
import http from 'node:http';
import { Worker } from 'node:worker_threads';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
const [controlFile,relistenFile,fixtureFlag] = process.argv.slice(2);
async function main() {
const major = Number(process.versions.node.split('.')[0]);
if (!controlFile || !relistenFile || !path.isAbsolute(controlFile) || !path.isAbsolute(relistenFile)) throw Error('Absolute owner paths required');
const publish = value => { fs.writeFileSync(controlFile+'.tmp',JSON.stringify(value),{mode:0o600}); fs.renameSync(controlFile+'.tmp',controlFile); };
if (major < 24 && fixtureFlag !== '--linux-fixture-node22') { publish({error:'NODE_UPGRADE_REQUIRED: embedded Node >=24 required',node:process.versions.node}); return; }
if (fixtureFlag && (process.platform !== 'linux' || fixtureFlag !== '--linux-fixture-node22')) throw Error('Fixture override is Linux-only');
const root=path.join(path.dirname(controlFile),'CanonicalPrivate');
fs.mkdirSync(root,{recursive:true,mode:0o700});
if(fs.lstatSync(root).isSymbolicLink()) throw Error('Owner state symlink denied');
fs.chmodSync(root,0o700);
const legacyFile=path.join(root,'legacy.json'), yingFile=path.join(root,'yingxia.json'), yingRelisten=path.join(root,'relisten');
for(const f of [controlFile,legacyFile,yingFile]) { try{fs.unlinkSync(f);}catch(e){if(e.code!=='ENOENT')throw e;} }
fs.writeFileSync(yingRelisten,'',{mode:0o600});
let stopped=false, dispatcher, runner, legacy;
function fail(reason) { if(stopped)return; stopped=true; try{publish({error:reason,relaunchRequired:true});}catch{} try{dispatcher?.close();dispatcher?.closeAllConnections();}catch{} runner?.terminate(); legacy?.stop?.(); }
const saved=process.argv;
process.argv=[saved[0],fileURLToPath(new URL('./readcc-legacy-host.cjs',import.meta.url)),legacyFile];
try{legacy=createRequire(import.meta.url)('./readcc-legacy-host.cjs');}finally{process.argv=saved;}
runner=new Worker(new URL('./main.mjs',import.meta.url),{argv:[yingFile,yingRelisten],env:{}});
runner.once('error',()=>fail('YINGXIA_WORKER_FAILED'));
runner.once('exit',()=>fail('YINGXIA_WORKER_EXITED'));
function probe(endpoint,route,header) { return new Promise((resolve,reject)=>{const q=http.get({host:'127.0.0.1',port:endpoint.port,path:route,headers:{[header]:endpoint.token},agent:false,timeout:2000},r=>{r.resume();r.on('end',()=>r.statusCode===200?resolve():reject(Error('readiness HTTP')));});q.on('timeout',()=>q.destroy(Error('readiness timeout')));q.on('error',reject);}); }
async function ready(file,route,header) { const end=Date.now()+25000; while(Date.now()<end){if(stopped)throw Error('owner stopped');try{const v=JSON.parse(fs.readFileSync(file,'utf8'));if(Number.isInteger(v.port)&&v.port>0&&v.port<65536&&/^[a-f0-9]{32,48}$/.test(v.token)){await probe(v,route,header);return v;}}catch{} await new Promise(r=>setTimeout(r,25));}throw Error('readiness deadline'); }
try {
 let l=await ready(legacyFile,'/ping','x-readcc-token');
 let y=await ready(yingFile,'/ready','x-yingxia-token');
 dispatcher=http.createServer((req,res)=>{
  if(stopped){res.writeHead(503);return res.end();}
  const isL=['/ping','/load','/invoke','/proxy'].includes(req.url);
  const isY=req.url==='/call'||/^\/(hls|media-cache|dash-cache|playback)\//.test(req.url||'');
  if(!isL&&!isY){res.writeHead(404);return res.end();}
  const target=isL?l:y;
  // Never translate credentials or envelopes. Crossing headers cannot authorize the other protocol.
  if((isL&&req.headers['x-readcc-token']!==l.token)||(req.url==='/call'&&req.headers['x-yingxia-token']!==y.token)){res.writeHead(403);return res.end();}
  const headers={...req.headers};delete headers[isL?'x-yingxia-token':'x-readcc-token'];headers.host='127.0.0.1:'+target.port;
  const upstream=http.request({host:'127.0.0.1',port:target.port,path:req.url,method:req.method,headers,agent:false,timeout:155000},r=>{res.writeHead(r.statusCode,r.headers);r.pipe(res);});
  upstream.on('timeout',()=>upstream.destroy(Error('deadline')));
  upstream.on('error',()=>{if(!res.headersSent)res.writeHead(502);res.end();});
  res.on('close',()=>{if(!res.writableEnded)upstream.destroy();});req.pipe(upstream);
 });
 const bind=()=>new Promise((resolve,reject)=>{dispatcher.once('error',reject);dispatcher.listen(0,'127.0.0.1',()=>{dispatcher.removeListener('error',reject);resolve();});});
let generation=0;
 const announce=()=>publish({schema:1,generation:++generation,port:dispatcher.address().port,token:y.token,legacyToken:l.token,node:process.versions.node,fixture:!!fixtureFlag,ready:true});
 await bind();announce();
 let rebinding=false;
 const rebind=async()=>{if(rebinding||stopped)return;rebinding=true;try{
  await new Promise((resolve,reject)=>{
   const timer=setTimeout(()=>{runner.off('message',done);reject(Error('Yingxia rebind acknowledgement deadline'));},4000);
   const done=message=>{if(message?.canonicalRelistenComplete){clearTimeout(timer);runner.off('message',done);resolve();}};
   runner.on('message',done);runner.postMessage({canonicalRelisten:true});
  });
  y=await ready(yingFile,'/ready','x-yingxia-token');
  await legacy.relisten();l=await ready(legacyFile,'/ping','x-readcc-token');
  await new Promise(resolve=>dispatcher.close(()=>resolve()));await bind();announce();
 }catch{fail('RELISTEN_FAILED');}finally{rebinding=false;}};
 // Polling also works where inotify is unavailable; no mutating request is replayed.
 fs.watchFile(relistenFile,{interval:100},(a,b)=>{if(a.size!==b.size||a.mtimeMs!==b.mtimeMs)rebind();});
 dispatcher.on('error',()=>fail('OWNER_LISTENER_FAILED'));
 // Liveness monitor never restarts node_start or replays mutating requests.
 setInterval(async()=>{if(stopped)return;try{await probe(l,'/ping','x-readcc-token');await probe(y,'/ready','x-yingxia-token');}catch{/* iOS socket reclaim is recovered only through the explicit relisten channel. */}},5000).unref();
} catch { fail('CANONICAL_HANDSHAKE_FAILED'); }

}
await main().catch(() => {
 try {fs.writeFileSync(controlFile+'.tmp',JSON.stringify({error:'CANONICAL_BOOTSTRAP_FAILED',relaunchRequired:true}),{mode:0o600});fs.renameSync(controlFile+'.tmp',controlFile);}catch{}
});
