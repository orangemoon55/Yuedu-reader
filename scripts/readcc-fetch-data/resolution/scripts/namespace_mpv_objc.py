#!/usr/bin/env python3
"""Namespace mpv's private ObjC class in relocatable archives without changing offsets.
Only equal-width names in this exact locked input are supported. All occurrences in nlist,
ObjC runtime name strings, class/metaclass refs and method-owner metadata are changed together.
Apple build must re-run ranlib after this (BSD archive table ordering may have changed).
"""
import inspect_native,hashlib,json,pathlib,zipfile,sys
MAPPING={b'AVObserver':b'RCMPV1Obs0'}
def rewrite(data):
 before=inspect_native.scan(data);expected=set()
 for symbol in before['objcClasses']:
  name=symbol.split('$_',1)[1].encode()
  if name not in MAPPING:raise RuntimeError('Unreviewed process-global Objective-C class: '+symbol)
  expected.add('_OBJC_CLASS_$_'+MAPPING[name].decode())
 patches=[]
 for old,new in MAPPING.items():
  assert len(old)==len(new)
  count=data.count(old)
  if count:data=data.replace(old,new);patches.append({'from':old.decode(),'to':new.decode(),'occurrences':count})
 after=inspect_native.scan(data)
 if set(after['objcClasses'])!=expected:raise RuntimeError('Objective-C rewrite incomplete')
 for old in MAPPING:
  if old in data:raise RuntimeError('Original Objective-C class name remains')
 return data,patches,after
if __name__=='__main__':
 R=inspect_native.R;p=R/'downloads/mpv-1.0.0-Libmpv.xcframework.zip'
 with zipfile.ZipFile(p) as z:
  report=inspect_native.inspect_zip(p);data=z.read(report['binary'])
 data=inspect_native.thin(data);original=hashlib.sha256(data).hexdigest();patched,changes,table=rewrite(data)
 out=R/'stage/MPVCapsuleInputs/Libmpv.arm64.namespaced.a';out.parent.mkdir(parents=True,exist_ok=True);out.write_bytes(patched)
 result={'status':'MACHO_METADATA_AND_SYMBOLS_VERIFIED','inputSha256':original,'outputSha256':hashlib.sha256(patched).hexdigest(),'bytes':len(patched),'patches':changes,'objcClasses':table['objcClasses'],'requiresAppleRanlib':True,'deviceLinkTested':False}
 (R/'MPV_OBJC_NAMESPACE_RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
