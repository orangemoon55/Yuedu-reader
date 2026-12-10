#!/usr/bin/env python3
"""Build and stage the real four native products and one shared Python runtime."""
import argparse,hashlib,json,os,pathlib,shutil,subprocess,sys,tempfile
P=pathlib.Path
ROOT=P(__file__).resolve().parents[1]
DESTINATIONS={'FFmpeg':'Packages/YingxiaFilmUI/Vendor/FFmpeg/FFmpeg.xcframework',
'DiscNative':'Packages/YingxiaFilmUI/Vendor/DiscNative/DiscNative.xcframework',
'TVASR':'Packages/YingxiaFilmUI/Vendor/NativeASR/TVASR.xcframework',
'Libmpv':'Packages/ReadccLibmpv/Libmpv.xcframework'}
def sha(p):
 h=hashlib.sha256()
 with P(p).open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def require(ok,msg):
 if not ok:raise ValueError(msg)
def inventory(p):
 return {n.relative_to(p).as_posix():sha(n) for n in sorted(p.rglob('*')) if n.is_file()}
def native_command(cache,receipt,mode):
 cmd=[sys.executable,'-B',str(ROOT/'scripts/native4.py'),mode,'--cache',str(cache)]
 if receipt:cmd+=['--receipt',str(receipt)]
 return cmd
def copy_product(src,dest):
 require(src.is_dir() and (src/'Info.plist').is_file(),'Native builder output missing: '+str(src))
 require(not dest.is_symlink() and not dest.exists(),'Refuse replacing existing framework: '+str(dest))
 # Dereference upstream generated directory symlinks into a relocatable real tree.
 dest.parent.mkdir(parents=True,exist_ok=True)
 with tempfile.TemporaryDirectory(prefix='.readcc-native-',dir=dest.parent) as tmp:
  staged=P(tmp)/dest.name;shutil.copytree(src,staged,symlinks=False)
  require(inventory(staged)==inventory(src),'Framework staging hash mismatch')
  staged.rename(dest)
 return inventory(dest)
def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('mode',choices=['plan','build'])
 p.add_argument('--cache',type=P,default=os.environ.get('READCC_NATIVE_CACHE'))
 p.add_argument('--receipt',type=P,default=os.environ.get('READCC_NATIVE_RECEIPT'))
 p.add_argument('--allow-build-network',action='store_true',help='Allow pinned supplemental CPython build inputs')
 a=p.parse_args()
 if a.mode=='build' and sys.platform!='darwin':
  print('REQUIRES_APPLE_TOOLCHAIN: no native products or IPA created',file=sys.stderr);return 78
 require(a.cache is not None,'READCC_NATIVE_CACHE or --cache is required; no downloads attempted')
 cache=P(a.cache).resolve();receipt=P(a.receipt).resolve() if a.receipt else None
 raw=subprocess.check_output(native_command(cache,receipt,'plan'),text=True)
 plan=json.loads(raw)
 if a.mode=='plan':
  print(json.dumps({'native':plan,'destinations':DESTINATIONS,'python_mode':'assemble',
                   'distribution_allowed':False,'apple_build':'NOT_RUN'},sort_keys=True));return 0
 # Preserve upstream nonredistributable acknowledgement and exact input hashes.
 for dest in DESTINATIONS.values():
  target=ROOT/dest;require(not target.exists() and not target.is_symlink(),'Use a fresh checkout: '+str(target))
 subprocess.run(native_command(cache,receipt,'build'),check=True)
 manifest=ROOT/'build/Native4/work/BUILD_RECEIPT.json'
 record=json.loads(manifest.read_text())
 require(record.get('status')=='BUILT_NATIVE_BINARIES_VERIFIED','Native build did not complete')
 results={}
 for name,dest in DESTINATIONS.items():results[dest]=copy_product(P(plan['outputs'][name]),ROOT/dest)
 output=P(os.environ.get('READCC_PYTHON_RUNTIME',str(ROOT/'build/ApplePython/iphoneos'))).resolve()
 python_args=['bash',str(ROOT/'scripts/build-python-runtime.sh'),'--resolution',str(cache),
              '--mode','assemble','--work',str(ROOT/'build/ReadccPythonNative'),'--output',str(output)]
 python_args+=['--allow-build-network'] if a.allow_build_network or os.environ.get('READCC_ALLOW_BUILD_NETWORK')=='1' else ['--offline']
 subprocess.run(python_args,check=True)
 subprocess.run([sys.executable,'-B',str(ROOT/'scripts/readcc_python_runtime.py'),
                 'verify','--runtime',str(output)],check=True)
 finished={'format':1,'status':'NATIVE_AND_PYTHON_STAGED','native_products':results,
           'native_receipt_sha256':sha(manifest),'python_receipt_sha256':sha(output/'.readcc-python.json'),
           'distribution_allowed':False,'device_tested':False}
 target=ROOT/'build/READCC_RUNTIME_RECEIPT.json';target.write_text(json.dumps(finished,sort_keys=True,indent=2)+'\n')
 print('READCC_NATIVE_AND_PYTHON_STAGED receipt='+str(target));return 0
if __name__=='__main__':
 try:sys.exit(main())
 except (ValueError,OSError,KeyError,subprocess.CalledProcessError) as e:
  print('RUNTIME_BUILD_ERROR: '+str(e),file=sys.stderr);sys.exit(1)
