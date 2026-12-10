#!/usr/bin/env python3
"""Materialize reproducible native-build inputs ONLY beneath this resolution directory.
Never creates placeholder frameworks. Verified regular-file tar extraction only.
"""
import pathlib,shutil,json,tarfile,hashlib,subprocess,zipfile
R=pathlib.Path(__file__).resolve().parents[1];Y=pathlib.Path('/var/minis/shared/yingxiaios-open-source/source');N=R/'stage/YingxiaNative'
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def safe_extract(archive,target):
 target.mkdir(parents=True,exist_ok=True)
 with tarfile.open(archive) as t:
  for m in t.getmembers():
   if not m.isfile() and not m.isdir():continue
   p=(target/m.name).resolve()
   if not p.is_relative_to(target.resolve()):raise ValueError(m.name)
   if m.isdir():p.mkdir(parents=True,exist_ok=True)
   else:
    p.parent.mkdir(parents=True,exist_ok=True)
    with t.extractfile(m) as f,p.open('wb') as g:shutil.copyfileobj(f,g)
    p.chmod(m.mode&0o777)
def main():
 for name in ['Scripts','Vendor','Runtime','Config']:
  shutil.copytree(Y/name,N/name,dirs_exist_ok=True,symlinks=True)
 for name in ['TVMedia','TVDisc']:
  if (Y/'Sources'/name).exists():shutil.copytree(Y/'Sources'/name,N/'Sources'/name,dirs_exist_ok=True)
 for name in ['LICENSE','Package.resolved']:
  shutil.copyfile(Y/name,N/name)
 prepared=[];missing=[]
 lock=json.loads((Y/'Vendor/dependency-downloads.json').read_text())
 for item in lock['archives']:
  p=R/'downloads'/pathlib.Path(item['path']).name
  if not p.exists() or sha(p)!=item['sha256']:missing.append(item['path']);continue
  q=N/item['path'];q.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,q);prepared.append(item['path'])
 av=json.loads((N/'Vendor/AV3A/SOURCE-INVENTORY.json').read_text());p=R/'downloads'/('av3a-'+av['commit']+'.tar.gz')
 if p.exists() and sha(p)==av['archive_sha256']:
  # Call only the upstream AV3A member-verifier; do not run its ordinary dependency downloader.
  code='import sys;sys.path.insert(0,"Scripts");from pathlib import Path;from fetch_vendor import prepare_av3a' # hyphenated module loaded explicitly below
  code='import runpy;from pathlib import Path;d=runpy.run_path("Scripts/fetch-vendor-dependencies.py",run_name="stage_import");d["prepare_av3a"](Path('+repr(str(p))+'))'
  q=subprocess.run(['python3','-c',code],cwd=N,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,env=dict(__import__('os').environ,PYTHONPATH=str(N/'Scripts')))
  (R/'logs/materialize-av3a.log').write_text(q.stdout)
  if q.returncode:missing.append('AV3A/or other input verification failed')
  else:prepared.append('AV3A/'+str(len(av['files']))+' verified source members')
 else:missing.append('AV3A/reference')
 # Preseed the exact directories the FFmpeg builder probes, bypassing tag/network clones.
 for archive,prefix,dest in [('FFmpeg-1041abdc962f4cc4f394aa8de9dc5236c0c3b9e7.tar.gz','FFmpeg-1041abdc962f4cc4f394aa8de9dc5236c0c3b9e7','FFmpeg-n8.1.3'),('dav1d-54706fc6bc0cdecab7e9593974a4039cc038fca7.tar.gz','dav1d-54706fc6bc0cdecab7e9593974a4039cc038fca7','dav1d-1.5.4')]:
  p=R/'downloads'/archive
  if not p.exists():missing.append(archive);continue
  tmp=R/'build/source-extract'/dest;safe_extract(p,tmp)
  source=tmp/prefix;target=N/'build/FFmpeg/cache/work'/dest
  target.parent.mkdir(parents=True,exist_ok=True)
  if not target.exists():shutil.move(source,target)
  prepared.append(str(target.relative_to(N)))
 # One prebuilt runtime; embedded exactly once by the host's build phase.
 p=R/'downloads/nodejs-mobile-v24.5.0-capawesome.1-ios.zip';node=N/'build/RuntimeDependencies/NodeMobile'
 if p.exists() and sha(p)=='dc7f0c6687510d8afcef7fa704a527dc802c9d1bbd095bbdff10d5ee41d9fbc7':
  with zipfile.ZipFile(p) as z:
   for name in z.namelist():
    if name.startswith('NodeMobile.xcframework/') and not name.endswith('/'):
     dest=(node/name).resolve();assert dest.is_relative_to(node.resolve());dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(z.read(name))
   license=z.read('LICENSE');assert hashlib.sha256(license).hexdigest()=='1f15e76a631ad6b7d120ed4516865751b916b43061a22a34f0e17dcbdf49a705'
   (node/'LICENSE.node').write_bytes(license);(node/'VERSION').write_text('v24.5.0-capawesome.1\n')
  prepared.append('Node24.xcframework')
 else:missing.append('Node24.xcframework')
 # Original BeeWare preparation script reuses the verified archive from this path.
 p=R/'downloads/Python-3.14-iOS-support.b13.tar.gz'
 if p.exists() and sha(p)=='ce1c68affa1cbd9c5611a0f4a013e412f14a760cf22c6bb58cfb4d893073bd45':
  dest=N/'build/apple-python'/p.name;dest.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,dest);prepared.append('CPython3.14-b13/archive')
 else:missing.append('CPython3.14-b13/archive')
 report={'prepared':prepared,'missing':missing,'root':str(N),'apple_build_run':False}
 (R/'PREPARATION_RESULT.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
if __name__=='__main__':main()
