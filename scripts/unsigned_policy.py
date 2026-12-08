#!/usr/bin/env python3
"""Strict unsigned free-sideload policy; no certificate, team or ad-hoc signing.

`codesign --sign -` creates an ad-hoc signature; CODE_SIGNING_ALLOWED=NO by
itself cannot prove an IPA unsigned. Inspect every native image after removal.
"""
import hashlib,json,pathlib,shutil,struct,sys
LC_CODE_SIGNATURE=0x1d
THIN={b'\xce\xfa\xed\xfe':('<',False),b'\xcf\xfa\xed\xfe':('<',True),b'\xfe\xed\xfa\xce':('>',False),b'\xfe\xed\xfa\xcf':('>',True)}
FAT={b'\xca\xfe\xba\xbe':('>',False),b'\xbe\xba\xfe\xca':('<',False),b'\xca\xfe\xba\xbf':('>',True),b'\xbf\xba\xfe\xca':('<',True)}

def need(ok,message):
    if not ok: raise ValueError(message)

def signature_blob(data):
    """Classify, do not print actual identity/team strings or CMS material."""
    result={'form':'unrecognized-signature','team_identifier_present':False,'cms_present':False}
    if len(data)<12: return result
    magic,total,count=struct.unpack_from('>III',data)
    if magic!=0xfade0cc0 or total>len(data) or count>128 or 12+count*8>total: return result
    forms=[]
    for index in range(count):
        slot,off=struct.unpack_from('>II',data,12+index*8)
        need(off+8<=total,'Malformed code-signature sub-blob')
        bm,bl=struct.unpack_from('>II',data,off)
        need(bl>=8 and off+bl<=total,'Code-signature sub-blob exceeds bounds')
        if slot==0x10000: result['cms_present']=True
        if bm==0xfade0c02:
            need(bl>=44,'Truncated CodeDirectory')
            version,flags=struct.unpack_from('>II',data,off+8)
            forms.append('ad-hoc' if flags&2 else 'identified-signature')
            if version>=0x20200 and bl>=52:
                team=struct.unpack_from('>I',data,off+48)[0]
                if team: need(team<bl,'CodeDirectory team offset exceeds bounds')
                result['team_identifier_present'] |= bool(team)
    if forms: result['form']='ad-hoc' if all(f=='ad-hoc' for f in forms) and not result['cms_present'] and not result['team_identifier_present'] else 'identified-signature'
    return result

def inspect_bytes(data):
    magic=data[:4]
    if magic in FAT:
        endian,is64=FAT[magic]; need(len(data)>=8,'Truncated fat Mach-O')
        count=struct.unpack_from(endian+'I',data,4)[0]; width=32 if is64 else 20
        need(0<count<=128 and 8+count*width<=len(data),'Invalid fat architecture table')
        result=[]
        for i in range(count):
            p=8+i*width
            off,size=struct.unpack_from(endian+('QQ' if is64 else 'II'),data,p+8)
            need(off+size<=len(data) and off>=8+count*width,'Fat Mach-O slice outside image')
            sub=inspect_bytes(data[off:off+size]); need(bool(sub),'Fat image has non-native slice')
            result.extend(sub)
        return result
    if magic not in THIN: return []
    endian,is64=THIN[magic]; header=32 if is64 else 28
    need(len(data)>=header,'Truncated Mach-O header')
    cpu,subtype,kind,ncmds,commands=struct.unpack_from(endian+'IIIII',data,4)
    need(ncmds<=65536 and header+commands<=len(data),'Mach-O load commands outside image')
    offset=header; signatures=[]
    for _ in range(ncmds):
        need(offset+8<=header+commands,'Truncated Mach-O load command')
        cmd,size=struct.unpack_from(endian+'II',data,offset)
        need(size>=8 and offset+size<=header+commands,'Invalid Mach-O load-command size')
        if cmd==LC_CODE_SIGNATURE:
            need(size>=16,'Truncated LC_CODE_SIGNATURE')
            off,length=struct.unpack_from(endian+'II',data,offset+8)
            need(off+length<=len(data),'Signature outside Mach-O')
            signatures.append(signature_blob(data[off:off+length]))
        offset+=size
    need(offset==header+commands,'Mach-O load-command length mismatch')
    return [{'cpu':cpu,'subtype':subtype,'kind':kind,'form':'unsigned' if not signatures else signatures[0]['form'],'signature_commands':len(signatures),'team_identifier_present':any(x['team_identifier_present'] for x in signatures),'cms_present':any(x['cms_present'] for x in signatures)}]

def native_images(app):
    app=pathlib.Path(app)
    for path in sorted(app.rglob('*')):
        if path.is_symlink() or not path.is_file(): continue
        with path.open('rb') as f: magic=f.read(4)
        if magic in THIN or magic in FAT:
            data=path.read_bytes(); slices=inspect_bytes(data)
            yield path,data,slices

def remove_signatures(app,run):
    """Removal only: never import a keychain or invoke --sign (even '-')."""
    app=pathlib.Path(app)
    for path,_,slices in list(native_images(app)):
        if any(s['signature_commands'] for s in slices):
            run('/usr/bin/codesign','--remove-signature',path)
    for path in sorted(app.rglob('_CodeSignature'),key=lambda p:len(p.parts),reverse=True):
        if path.is_symlink() or path.is_file(): path.unlink()
        elif path.is_dir(): shutil.rmtree(path)
    for name in ['embedded.mobileprovision','embedded.provisionprofile']:
        for path in app.rglob(name):
            need(path.is_file() or path.is_symlink(),'Unexpected provisioning profile directory')
            path.unlink()
    return assert_unsigned_tree(app)

def assert_unsigned_tree(app):
    app=pathlib.Path(app); records=[]
    need(not any(app.rglob('_CodeSignature')),'Code-signature resource directory remains')
    need(not any(app.rglob('embedded.mobileprovision')) and not any(app.rglob('embedded.provisionprofile')),'Provisioning profile remains')
    for path,data,slices in native_images(app):
        need(all(s['signature_commands']==0 and s['form']=='unsigned' for s in slices),'Native image is still signed: '+str(path.relative_to(app)))
        records.append({'path':str(path.relative_to(app)),'sha256':hashlib.sha256(data).hexdigest(),'slices':slices})
    need(bool(records),'No Mach-O images found; cannot claim unsigned app')
    return {'policy':'UNSIGNED_NO_TEAM','signature_form':'unsigned (no LC_CODE_SIGNATURE)','real_team_signature':False,'ad_hoc_signature':False,'provisioning_profiles':0,'images':records,'installation_tested':False}

if __name__=='__main__':
    print(json.dumps(assert_unsigned_tree(pathlib.Path(sys.argv[1])),indent=2,sort_keys=True))
