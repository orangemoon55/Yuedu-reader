#!/usr/bin/env python3
"""Apple-only build of a closed, private MPV/FFmpeg capsule. Does not build/sign/install an app.
Inputs are the complete reachable iOS MPVKit 1.0.0 non-GPL-product static closure.
App must NOT additionally link any original MPVKit/_FFmpeg product or its static binary targets.
All native dependency implementations become private definitions of ONE two-level namespace dylib.
Only mpv_* API is exported. No duplicate-symbol, flat-namespace or dynamic-lookup escape hatch.
"""
import os,sys,pathlib,json,zipfile,plistlib,hashlib,subprocess,shutil,re
R=pathlib.Path(__file__).resolve().parents[1];B=R/'build/mpv-capsule';B.mkdir(parents=True,exist_ok=True)
def run(a):
 p=subprocess.run(list(map(str,a)),stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
 with (B/'commands.log').open('a') as f:f.write(' '.join(map(str,a))+'\n'+p.stdout+'\n')
 if p.returncode:raise RuntimeError('Command failed: '+' '.join(map(str,a))+'\n'+p.stdout[-12000:])
 return p.stdout

def main():
 if sys.platform!='darwin':raise SystemExit('REQUIRES_APPLE_TOOLCHAIN: xcrun clang, libtool, nm, otool, lipo, vtool, xcodebuild. No fake output was made.')
 entries=json.loads((R/'MPV-TRANSITIVE.requested.json').read_text());libs=[];mpv=None;headers=None;input_records=[]
 for e in entries:
  archive=R/'downloads'/e['name']
  if not archive.is_file() or hashlib.sha256(archive.read_bytes()).hexdigest()!=e['sha256']:raise RuntimeError('Missing/hash-mismatched required artifact: '+e['name'])
  dest=B/'inputs'/e['target'];dest.mkdir(parents=True,exist_ok=True)
  with zipfile.ZipFile(archive) as z:
   for member in z.infolist():
    p=(dest/member.filename).resolve()
    if not p.is_relative_to(dest.resolve()):raise RuntimeError('Unsafe ZIP path')
   z.extractall(dest)
  info=next(dest.rglob('*.xcframework/Info.plist'));base=info.parent
  d=plistlib.loads(info.read_bytes());slice=next(x for x in d['AvailableLibraries'] if x['SupportedPlatform']=='ios' and not x.get('SupportedPlatformVariant') and 'arm64' in x['SupportedArchitectures'])
  lib=base/slice['LibraryIdentifier']/slice['LibraryPath'];hh=lib/'Headers' if lib.suffix=='.framework' else lib.parent/slice.get('HeadersPath','Headers')
  if lib.suffix=='.framework':lib=lib/lib.stem
  thin=B/'thin'/(e['target']+'.a');thin.parent.mkdir(exist_ok=True)
  archs=run(['xcrun','lipo','-archs',lib]).split()
  # A universal archive can contain just arm64; lipo -archs does not imply a thin file.
  with lib.open('rb') as f:magic=f.read(4)
  fat_magic=(b'\xca\xfe\xba\xbe',b'\xbe\xba\xfe\xca',b'\xca\xfe\xba\xbf',b'\xbf\xba\xfe\xca')
  if archs==['arm64'] and magic not in fat_magic:shutil.copyfile(lib,thin)
  else:run(['xcrun','lipo',lib,'-thin','arm64','-output',thin])
  if thin.read_bytes()[:8]!=b'!<arch>\n':raise RuntimeError('Capsule requires static input, not an external dynamic framework: '+e['target'])
  # Actual 1.0.0 input defines AVObserver. Export hiding alone cannot isolate ObjC class names.
  from namespace_mpv_objc import rewrite
  data,objc_patches,_=rewrite(thin.read_bytes())
  if objc_patches:
   thin.write_bytes(data);run(['xcrun','ranlib',thin])
  sym=run(['xcrun','nm','-gU',thin]);(B/(e['target']+'.nm')).write_text(sym)
  if '_OBJC_CLASS_$_AVObserver' in sym:raise RuntimeError('Original Objective-C class name remains')
  if e['target']=='Libmpv':mpv=thin;headers=hh
  else:libs.append(thin)
  input_records.append({'target':e['target'],'archiveSha256':e['sha256'],'thinSha256':hashlib.sha256(thin.read_bytes()).hexdigest(),'architectures':archs})
 assert mpv and headers
 symbols=run(['xcrun','nm','-gjU',mpv]).splitlines();defined={s for s in symbols if re.fullmatch(r'_mpv_[A-Za-z0-9_]+',s)}
 # nm -gU includes N_PEXT private externs; only public Mach-O definitions are exportable API.
 from inspect_native import scan
 native=scan(mpv.read_bytes())
 if native['unscannableMembers']:raise RuntimeError('Unscannable mpv archive members: '+str(native['unscannableMembers']))
 scanned={s for s in native['defined'] if re.fullmatch(r'_mpv_[A-Za-z0-9_]+',s)}
 if scanned!=defined:raise RuntimeError('mpv nm/Mach-O definition mismatch: missing='+str(sorted(scanned-defined))+' unexpected='+str(sorted(defined-scanned)))
 exports=sorted(s for s in native['externallyVisible'] if re.fullmatch(r'_mpv_[A-Za-z0-9_]+',s))
 if not {'_mpv_create','_mpv_initialize','_mpv_terminate_destroy','_mpv_render_context_create'}<=set(exports):raise RuntimeError('Required mpv APIs missing')
 exportfile=B/'exports.txt';exportfile.write_text('\n'.join(exports)+'\n')
 framework=B/'Libmpv.framework';shutil.rmtree(framework,ignore_errors=True);(framework/'Modules').mkdir(parents=True)
 shutil.copytree(headers,framework/'Headers')
 public=[p.relative_to(framework/'Headers').as_posix() for p in (framework/'Headers').rglob('*.h')]
 (framework/'Headers/Libmpv.h').write_text('#pragma once\n'+''.join('#include "'+h+'"\n' for h in sorted(public)))
 (framework/'Modules/module.modulemap').write_text('framework module Libmpv { umbrella header "Libmpv.h" export * module * { export * } }\n')
 sdk=run(['xcrun','--sdk','iphoneos','--show-sdk-path']).strip();binary=framework/'Libmpv'
 args=['xcrun','--sdk','iphoneos','clang++','-dynamiclib','-target','arm64-apple-ios17.0','-isysroot',sdk,'-Wl,-twolevel_namespace','-Wl,-undefined,error','-Wl,-exported_symbols_list,'+str(exportfile),'-Wl,-force_load,'+str(mpv),*libs,'-install_name','@rpath/Libmpv.framework/Libmpv','-o',binary]
 for f in ['AVFoundation','CoreAudio','AudioToolbox','CoreVideo','CoreFoundation','CoreMedia','Metal','VideoToolbox','Foundation','QuartzCore','IOSurface','Security','SystemConfiguration','IOKit','CoreGraphics','CoreText','UIKit','OpenGLES']:args+=['-framework',f]
 args+=['-lbz2','-liconv','-lexpat','-lresolv','-lxml2','-lz','-lc++']
 run(args)
 actual=set(run(['xcrun','nm','-gjU',binary]).splitlines())
 if actual!=set(exports):raise RuntimeError('Unexpected exported native symbols: expected='+str(len(exports))+' actual='+str(len(actual))+' missing='+str(sorted(set(exports)-actual))+' unexpected='+str(sorted(actual-set(exports))))
 load=run(['otool','-L',binary]);(B/'load-dependencies.txt').write_text(load)
 for dep in load.splitlines()[1:]:
  name=dep.strip().split(' ')[0]
  if not name.startswith(('@rpath/Libmpv.framework/Libmpv','/System/Library/','/usr/lib/')):raise RuntimeError('Unclosed non-system dylib dependency: '+name)
 header=run(['otool','-hv',binary])
 if 'TWOLEVEL' not in header or 'FORCE_FLAT' in header:raise RuntimeError('Capsule is not a two-level-namespace dylib')
 metadata=run(['xcrun','vtool','-show-build',binary]);(B/'build-metadata.txt').write_text(metadata)
 if not re.search(r'platform\s+IOS\s*\n',metadata):raise RuntimeError('Not iPhoneOS device')
 (framework/'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable':'Libmpv','CFBundleIdentifier':'app.readcc.native.libmpv','CFBundleName':'Libmpv','CFBundlePackageType':'FMWK','CFBundleShortVersionString':'1.0.0','CFBundleVersion':'1','MinimumOSVersion':'17.0','CFBundleSupportedPlatforms':['iPhoneOS']}))
 output=R/'stage/MPVCapsule/Libmpv.xcframework';shutil.rmtree(output,ignore_errors=True);output.parent.mkdir(parents=True,exist_ok=True)
 run(['xcodebuild','-create-xcframework','-framework',framework,'-output',output])
 (R/'MPV_CAPSULE_RESULT.json').write_text(json.dumps({'status':'BUILT_EXPORTS_VERIFIED','inputs':input_records,'exports':exports,'binarySha256':hashlib.sha256(binary.read_bytes()).hexdigest(),'deviceRuntimeTested':False,'signed':False},indent=2)+'\n')
 print('BUILT',output)
if __name__=='__main__':main()
