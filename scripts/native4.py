#!/usr/bin/env python3
"""Offline four-native adapter. manifest/plan are portable; build is Apple-only."""
import argparse,hashlib,json,os,pathlib,plistlib,shutil,subprocess,sys,tarfile
P=pathlib.Path
ROOT=P(__file__).resolve().parents[1]
DATA=P(__file__).with_name('native4-data')
def sha(p):
 h=hashlib.sha256()
 with P(p).open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def fail(s):raise ValueError(s)
def load(p):return json.loads(P(p).read_text())
def inside(root,name):
 p=(root/name).resolve()
 if not p.is_relative_to(root.resolve()):fail('Unsafe path: '+str(name))
 return p
def verify(cache,repo,data):
 lock=load(data/'INPUTS.lock.json')
 for group,base in [('cache',cache),('repo',repo),('adapter',data)]:
  for name,digest in lock[group].items():
   p=inside(base,name)
   if not p.is_file() or sha(p)!=digest:fail('HASH_MISMATCH '+group+':'+name)
 return lock
def legal(receipt,cache,data):
 # Compilation uses the upstream nonredistributable acknowledgement. A build
 # acknowledgement is not a licence grant; never invent parties or evidence.
 if receipt and not P(receipt).is_file():fail('OPTIONAL_RECEIPT_NOT_FOUND')
 return ('INTERNAL_BUILD_ACKNOWLEDGED: distribution permission not established'
         if os.environ.get('READCC_ACK_AV3A_NONREDISTRIBUTABLE')=='1'
         else 'INTERNAL_BUILD_ACK_REQUIRED: READCC_ACK_AV3A_NONREDISTRIBUTABLE=1')
def extract(archive,dest):
 dest.mkdir(parents=True,exist_ok=True)
 with tarfile.open(archive) as t:
  for m in t.getmembers():
   q=inside(dest,m.name)
   if m.isdir():q.mkdir(parents=True,exist_ok=True)
   elif m.isfile():
    q.parent.mkdir(parents=True,exist_ok=True)
    with t.extractfile(m) as f,q.open('wb') as g:shutil.copyfileobj(f,g)
    q.chmod(m.mode&0o777)
   elif not (m.issym() or m.islnk()):fail('Unsupported archive member')
def commands(n,w):return [
 ['bash',str(n/'Scripts/build-ios-disc.sh')],
 ['bash',str(n/'Scripts/build-apple-ffmpeg.sh')],
 [sys.executable,str(n/'Scripts/prepare-ios-asr.py')],
 [sys.executable,str(w/'scripts/build_mpv_capsule.py')]]
def products(n,w):return {
 'FFmpeg':n/'build/FFmpeg/FFmpeg.xcframework',
 'DiscNative':n/'Vendor/DiscNative/DiscNative.xcframework',
 'TVASR':n/'build/NativeASR/TVASR.xcframework',
 'Libmpv':w/'stage/MPVCapsule/Libmpv.xcframework'}
def validate(p):
 info=plistlib.loads((p/'Info.plist').read_bytes())
 slices=[x for x in info['AvailableLibraries'] if x.get('SupportedPlatform')=='ios' and not x.get('SupportedPlatformVariant') and x.get('SupportedArchitectures')==['arm64']]
 if not slices:fail('NO_DEVICE_ARM64_SLICE '+str(p))
 records=[]
 for x in slices:
  b=inside(p,x['LibraryIdentifier']+'/'+x['LibraryPath'])
  if b.suffix=='.framework':b=b/b.stem
  if not b.is_file() or b.stat().st_size<4096:fail('EMPTY_OR_MISSING_BINARY '+str(b))
  with b.open('rb') as f:magic=f.read(8)
  if magic!=b'!<arch>\n' and magic[:4] not in [b'\xcf\xfa\xed\xfe',b'\xca\xfe\xba\xbe',b'\xbe\xba\xfe\xca']:fail('NOT_NATIVE_BINARY '+str(b))
  subprocess.run(['xcrun','lipo','-verify_arch','arm64',str(b)],check=True)
  records.append({'binary':str(b),'sha256':sha(b)})
 return records
def main():
 a=argparse.ArgumentParser(description=__doc__)
 a.add_argument('mode',choices=['manifest','plan','build'])
 a.add_argument('--cache',type=P,required=True)
 a.add_argument('--repo',type=P,default=ROOT)
 a.add_argument('--receipt',type=P)
 x=a.parse_args();cache=x.cache.resolve();repo=x.repo.resolve();data=DATA.resolve()
 # Refuse non-Apple builds before any work-directory creation.
 if x.mode=='build' and sys.platform!='darwin':
  print('REQUIRES_APPLE_TOOLCHAIN: no frameworks created',file=sys.stderr);return 78
 lock=verify(cache,repo,data); gate=legal(x.receipt,cache,data)
 w=repo/'build/Native4/work';n=w/'stage/YingxiaNative'
 plan={'status':'VERIFIED_INPUTS_NOT_BUILT','inputs':lock['artifact_count'],
       'mpv_subset':lock['mpv_count'],'license_gate':gate,'commands':commands(n,w),
       'outputs':{k:str(v) for k,v in products(n,w).items()},'signed':False}
 if x.mode!='build':print(json.dumps(plan,separators=(',',':')));return 0
 if os.environ.get('READCC_ACK_AV3A_NONREDISTRIBUTABLE')!='1':fail('READCC_ACK_AV3A_NONREDISTRIBUTABLE=1 required; not distribution permission')
 tools=['xcrun','xcodebuild','clang','nm','otool','lipo','vtool','libtool','make','patch','rg','pkg-config','rsync','meson','ninja']
 for tool in tools:
  if not shutil.which(tool):fail('REQUIRES_TOOL '+tool)
 for tool,version in [('meson','1.9.1'),('ninja','1.13.2')]:
  actual=subprocess.check_output([tool,'--version'],text=True).strip()
  allowed=(version,'1.13.2.git.kitware.jobserver-pipe-1') if tool=='ninja' else (version,)
  if actual not in allowed:fail('PINNED_TOOL_VERSION '+tool+' expected='+repr(allowed)+' actual='+repr(actual))
  print('PINNED_TOOL_VERSION_OK '+tool+' '+actual,flush=True)
 if w.exists():fail('Work already exists; use a fresh checkout or remove only build/Native4/work')
 if w.resolve().is_relative_to(cache) or cache.is_relative_to(w.resolve()):fail('CACHE_WORK_OVERLAP')
 # Copy only verified members, not the cache tree or original read-only project.
 for name in lock['cache']:
  if name.startswith(lock['materialized']+'/Vendor/'):
   src=inside(cache,name);dst=n/P(name).relative_to(lock['materialized'])
   dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(src,dst)
 for name in lock['repo']:
  dst=n/'Scripts'/P(name).name;dst.parent.mkdir(parents=True,exist_ok=True)
  shutil.copy2(inside(repo,name),dst)
 (n/'Runtime').mkdir(parents=True,exist_ok=True)
 (w/'scripts').mkdir(parents=True,exist_ok=True)
 for name in ['build_mpv_capsule.py','namespace_mpv_objc.py','inspect_native.py']:
  shutil.copy2(data/name,w/'scripts'/name)
 shutil.copy2(cache/'MPV-TRANSITIVE.requested.json',w/'MPV-TRANSITIVE.requested.json')
 (w/'downloads').symlink_to(cache/'downloads',target_is_directory=True)
 ff=n/'build/FFmpeg/cache/work'
 for archive,directory in [('FFmpeg-1041abdc962f4cc4f394aa8de9dc5236c0c3b9e7.tar.gz','FFmpeg-n8.1.3'),('dav1d-54706fc6bc0cdecab7e9593974a4039cc038fca7.tar.gz','dav1d-1.5.4')]:
  tmp=ff/(directory+'.extract');extract(cache/'downloads'/archive,tmp)
  roots=list(tmp.iterdir())
  if len(roots)!=1:fail('EXPECTED_SINGLE_SOURCE_ROOT')
  roots[0].rename(ff/directory);tmp.rmdir()
 t=ff/'meson-1.9.1-ninja-1.13.2/bin';t.mkdir(parents=True)
 for name in ['meson','ninja']:(t/name).symlink_to(shutil.which(name))
 env=dict(os.environ,TVBOX_FFMPEG_SLICES='ios',TVBOX_FFMPEG_CACHE=str(n/'build/FFmpeg/cache'),PIP_NO_INDEX='1',GIT_TERMINAL_PROMPT='0')
 # Offline-only upstream fallbacks.
 block=w/'offline-bin';block.mkdir()
 for name in ['git','curl','wget','pip','pip3']:
  p=block/name;p.write_text('#!/bin/sh\necho OFFLINE_NATIVE4_BLOCKED >&2\nexit 79\n');p.chmod(0o755)
 env['PATH']=str(block)+os.pathsep+env['PATH']
 for i,cmd in enumerate(commands(n,w)):
  log_path=w/('builder-'+str(i)+'.log')
  try:
   with log_path.open('w') as log:subprocess.run(cmd,cwd=n,env=env,stdout=log,stderr=subprocess.STDOUT,check=True)
  except subprocess.CalledProcessError as e:
   diagnostics=w/'diagnostics';diagnostics.mkdir(parents=True,exist_ok=True)
   shutil.copy2(log_path,diagnostics/log_path.name)
   for pattern in ['config.log','meson-log.txt']:
    for j,p in enumerate(sorted((n/'build').rglob(pattern))):
     if p.is_file() and not p.is_symlink():shutil.copy2(p,diagnostics/(str(i)+'-'+str(j)+'-'+p.name))
   print('NATIVE4_BUILDER_FAILED '+json.dumps({'index':i,'command':cmd,'exit_status':e.returncode,'full_log':str(log_path),'diagnostics':str(diagnostics)}),file=sys.stderr,flush=True)
   with log_path.open('rb') as log:
    log.seek(0,2);log.seek(max(0,log.tell()-32768));tail=log.read().decode('utf8','replace')
   print('NATIVE4_BUILDER_LOG_TAIL_BEGIN\n'+tail+'\nNATIVE4_BUILDER_LOG_TAIL_END',file=sys.stderr,flush=True)
   raise
 report={k:validate(p) for k,p in products(n,w).items()}
 out=w/'BUILD_RECEIPT.json';out.write_text(json.dumps({'status':'BUILT_NATIVE_BINARIES_VERIFIED','products':report,'inputs_sha256':sha(data/'INPUTS.lock.json'),'license_receipt_sha256':sha(x.receipt) if x.receipt else None,'internal_build_acknowledged':True,'redistributable':False,'device_tested':False,'signed':False},indent=2)+'\n')
 print(str(out));return 0
if __name__=='__main__':
 try:sys.exit(main())
 except (ValueError,KeyError,OSError,subprocess.CalledProcessError) as e:
  print(str(e),file=sys.stderr);sys.exit(1)
