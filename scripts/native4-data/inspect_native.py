#!/usr/bin/env python3
"""Read-only Mach-O/fat/ar scanner. Runs on Alpine; never executes downloaded binaries."""
import struct,pathlib,json,plistlib,zipfile,hashlib,sys
R=pathlib.Path(__file__).resolve().parents[1]
def version(n):return f'{n>>16}.{(n>>8)&255}.{n&255}'
def thin(data):
 if data[:4] in [b'\xca\xfe\xba\xbe',b'\xca\xfe\xba\xbf']:
  wide=data[3]==191;count=struct.unpack_from('>I',data,4)[0];size=32 if wide else 20
  for i in range(count):
   off=8+i*size;cputype=struct.unpack_from('>I',data,off)[0]
   if cputype==0x100000c:
    pos,n=struct.unpack_from('>QQ' if wide else '>II',data,off+8);return data[pos:pos+n]
  raise ValueError('No arm64 fat slice')
 return data

def archive_objects(data):
 data=thin(data)
 if not data.startswith(b'!<arch>\n'):yield 'binary',data;return
 p=8;longnames=b''
 while p+60<=len(data):
  h=data[p:p+60];assert h[58:60]==b'`\n';size=int(h[48:58]);name=h[:16].decode('ascii','replace').strip();p+=60;body=data[p:p+size];p+=size+(size%2)
  if name.startswith('#1/'):
   n=int(name[3:]);name=body[:n].rstrip(b'\0').decode('utf8','replace');body=body[n:]
  elif name=='//':longnames=body;continue
  elif name.startswith('/') and name[1:].isdigit():name=longnames[int(name[1:]):].split(b'/\n')[0].decode('utf8','replace')
  if name.startswith('__.SYMDEF') or name=='/':continue
  yield name,body

def scan(data):
 definitions=set();undefined=set();public=set();platforms=set();mins=set();deps=set();members=0;types=set();objc=set();skipped=[]
 for name,body in archive_objects(data):
  body=thin(body)
  if body[:4]!=b'\xcf\xfa\xed\xfe':
   if body[:4] in [b'BC\xc0\xde',b'\xde\xc0\x17\x0b']:skipped.append(name+':LLVM-bitcode')
   continue
  members+=1;magic,cpu,sub,ft,ncmd,sizeofcmd,flags,res=struct.unpack_from('<8I',body,0);types.add(ft)
  pos=32;sym=None
  for _ in range(ncmd):
   cmd,size=struct.unpack_from('<II',body,pos)
   if cmd==2:sym=struct.unpack_from('<4I',body,pos+8)
   if cmd==0x32:
    plat,minimum,sdk,ntool=struct.unpack_from('<4I',body,pos+8);platforms.add(plat);mins.add(version(minimum))
   if cmd in [0x24,0x25,0x2f,0x30]:mins.add(version(struct.unpack_from('<I',body,pos+8)[0]));platforms.add({0x24:1,0x25:2,0x2f:3,0x30:4}[cmd])
   if cmd in [0xc,0x80000018,0x8000001f,0x20,0x80000023]:
    no=struct.unpack_from('<I',body,pos+8)[0];deps.add(body[pos+no:pos+size].split(b'\0')[0].decode('utf8','replace'))
   pos+=size
  if sym:
   offset,count,stroff,strsize=sym;strings=body[stroff:stroff+strsize]
   for i in range(count):
    sx,nt,sect,desc,value=struct.unpack_from('<IBBHQ',body,offset+i*16)
    if nt&0xe0 or not(nt&1) or sx>=len(strings):continue
    end=strings.find(b'\0',sx);s=strings[sx:end if end>=0 else len(strings)].decode('utf8','replace')
    if not s:continue
    if (nt&0xe)==0 and value==0:undefined.add(s)
    else:
     definitions.add(s)
     if not(nt&0x10):public.add(s)
     if s.startswith('_OBJC_CLASS_$_'):objc.add(s)
 return {'machObjects':members,'fileTypes':sorted(types),'platformCodes':sorted(platforms),'minimumOSValues':sorted(mins),'loadDependencies':sorted(deps),'defined':sorted(definitions),'undefined':sorted(undefined-definitions),'externallyVisible':sorted(public),'objcClasses':sorted(objc),'unscannableMembers':skipped}

def inspect_zip(path):
 report={'archive':path.name,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
 with zipfile.ZipFile(path) as z:
  names=z.namelist();info=next(n for n in names if n.endswith('.xcframework/Info.plist'))
  plist=plistlib.loads(z.read(info));base=info[:-len('Info.plist')];report['availableLibraries']=plist['AvailableLibraries']
  device=next(a for a in plist['AvailableLibraries'] if a['SupportedPlatform']=='ios' and not a.get('SupportedPlatformVariant') and 'arm64' in a['SupportedArchitectures'])
  pre=base+device['LibraryIdentifier']+'/'+device['LibraryPath'];suffix=pathlib.PurePosixPath(pre)
  binary=pre+'/'+suffix.stem if pre.endswith('.framework') else pre
  data=z.read(binary);report.update(library=device,binary=binary,bytes=len(data));summary=scan(data)
  (R/'symbols').mkdir(exist_ok=True);symbolfile=R/'symbols'/(path.name+'.json');symbolfile.write_text(json.dumps(summary,indent=2)+'\n')
  report['symbolReport']=str(symbolfile.relative_to(R));report['native']={k:v for k,v in summary.items() if k not in ['defined','undefined','externallyVisible']}
  report['native'].update(definedCount=len(summary['defined']),undefinedCount=len(summary['undefined']),publicCount=len(summary['externallyVisible']))
  report['licenseMembers']=[n for n in names if any(w in pathlib.PurePosixPath(n).name.lower() for w in ['license','copying','copyright'])]
 return report
if __name__=='__main__':
 results=[]
 for p in sorted((R/'downloads').glob('*.zip')):
  try:results.append(inspect_zip(p));print('SCANNED',p.name,flush=True)
  except Exception as e:results.append({'archive':p.name,'error':str(e)});print('ERROR',p.name,str(e),flush=True)
 (R/'NATIVE_METADATA.json').write_text(json.dumps(results,indent=2)+'\n')
