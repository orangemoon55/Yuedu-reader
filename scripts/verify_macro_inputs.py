#!/usr/bin/env python3
"""Fail closed on actual resolved macro inputs BEFORE macro trust bypass/compilation."""
import json,re,subprocess,sys
from pathlib import Path
EXPECTED={
 'swift-perception':('https://github.com/pointfreeco/swift-perception','2.0.10','25ac73741c3436605d61eceb5207e896973918e7'),
 'swift-syntax':('https://github.com/swiftlang/swift-syntax','604.0.0','050f1a346fbbac0ca2cfb15a95274f7bd1cf0ccf'),
}
ALLOWED_MACRO_PACKAGES={'swift-perception'}
def canonical(url):return str(url).removesuffix('.git').rstrip('/')
def git(path,*args):return subprocess.check_output(['git','-C',str(path),*args],text=True).strip()
def verify(resolved,checkouts):
 resolved=Path(resolved);checkouts=Path(checkouts)
 if resolved.is_symlink() or not resolved.is_file() or checkouts.is_symlink() or not checkouts.is_dir():raise ValueError('Resolved file or checkout root missing/unsafe')
 data=json.loads(resolved.read_text());pins=data.get('pins')
 if not isinstance(pins,list):raise ValueError('Expected SwiftPM pins array')
 identities=[x.get('identity') for x in pins]
 if len(set(identities))!=len(identities):raise ValueError('Duplicate SwiftPM package identity')
 by={x['identity']:x for x in pins};checked=[]
 for name,(url,version,revision) in EXPECTED.items():
  row=by.get(name,{})
  if row.get('kind')!='remoteSourceControl' or canonical(row.get('location',''))!=url or row.get('state')!={'revision':revision,'version':version}:raise ValueError('Unaudited macro input revision/version/source: '+name)
  path=checkouts/name
  if path.is_symlink() or not path.is_dir():raise ValueError('Expected checkout missing/unsafe: '+name)
  if git(path,'rev-parse','HEAD')!=revision or git(path,'status','--porcelain','--untracked-files=no'):raise ValueError('Checkout differs from audited commit: '+name)
  checked.append(dict(identity=name,version=version,revision=revision))
 macros=[]
 for path in sorted(checkouts.iterdir()):
  if path.is_symlink():raise ValueError('Symlinked package checkout is not trusted')
  if not path.is_dir():continue
  for manifest in sorted(path.glob('Package*.swift')):
   if manifest.is_symlink():raise ValueError('Symlinked package manifest is not trusted')
   content=manifest.read_text()
   if re.search(r'\.plugin\s*\(',content):raise ValueError('Unreviewed build or command plugin: '+path.name)
   if re.search(r'\.macro\s*\(',content):
    if path.name not in ALLOWED_MACRO_PACKAGES:raise ValueError('Unreviewed macro package: '+path.name)
    macros.append(dict(package=path.name,manifest=manifest.name))
 if not macros:raise ValueError('Expected reviewed Perception macro target manifest absent')
 return dict(result='AUDITED_MACRO_INPUTS_VERIFIED',checked=checked,macro_packages=macros,scope='Pinned package revisions and clean tracked checkouts; static source review is not an absolute sandbox guarantee')
def main():
 if len(sys.argv)!=3:raise SystemExit('Usage: verify_macro_inputs.py Package.resolved checkouts')
 try:result=verify(*sys.argv[1:])
 except (ValueError,OSError,KeyError,TypeError,subprocess.CalledProcessError) as error:
  print('MACRO_INPUTS_REJECTED: '+str(error),file=sys.stderr);return 1
 print(json.dumps(result,ensure_ascii=False,indent=2));return 0
if __name__=='__main__':sys.exit(main())
