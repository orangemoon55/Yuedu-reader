#!/usr/bin/env python3
"""Exact BASE28+approved full UI/Node24/native15 gate. No network or source writes."""
import hashlib,json,pathlib,re,stat,subprocess,sys,os,importlib.util
ROOT=pathlib.Path(__file__).resolve().parents[1]
BASE='28d590a6813d2df7f8cc78389ec9f5e710349381'
MUSIC_CURRENT_SHA='1be5f35341b31e650414486e6dc3bf3320e327b3ea5d9a5c53d32476edd434a5'
HISTORICAL={'MUSIC86_ORIGINAL.json':'c1d84e83f9b6aedfa50b12c4741184fd57ccef02e1fe33ffb902b9737d9a87a2','MUSIC86.json':'f2dfc043220bc9e190824d1895e5f9f632385a4406c562f47ddffa92440d9f06','MUSIC86_AMENDMENT.json':'f807746b5083e944ab764f0d0ad780fe6da52cae1b94af21279d1d109d04eb68','PREREQUISITES17.json':'84467022cc467730c4abb0dcefb604977497f02e705f4fd32f53cb0107bc3e7d'}
def need(b,s):
 if not b:raise ValueError(s)
def sha(b):return hashlib.sha256(b).hexdigest()
def read(n):return json.loads((ROOT/n).read_bytes())
def safe(n):
 p=pathlib.PurePosixPath(n);need(n and not p.is_absolute() and '..' not in p.parts and p.as_posix()==n and p.parts[0]!='.git' and '\\' not in n and not any(ord(x)<32 for x in n),'unsafe path');return p

def native(n):
 p=ROOT
 for part in safe(n).parts:
  p=p/part;need(not p.is_symlink(),'symlink: '+n)
 need(p.is_file(),'missing native file: '+n);return p

def record(n):
 p=native(n);b=p.read_bytes();mode=493 if p.stat().st_mode & 0o111 else 420
 return {'sha256':sha(b),'bytes':len(b),'mode':mode}
NODE24='Build/ReadccUnified/Film/NodeMobile.framework/NodeMobile'
NODE24_GIT_BLOB='cae5301ebf8b219f0d55741cff691932dc42b604'
def node_transport(paths):
 n=NODE24
 info=native(n).stat();need(stat.S_IMODE(info.st_mode)==0o755 and info.st_nlink==1,'Node exact mode/link drift')
 r=read('Build/ReadccUnified/NODE24_TRANSPORT.json')
 need(r['path']==n and r['transport']['encoding']=='gzip' and r['transport']['bytes']<100000000,'Node transport identity')
 t=r['transport']; raw=r['restored']; actual=record(n)
 expected={k:t[k] for k in ('sha256','bytes')};expected['mode']=493
 if actual==expected:return n,expected,'gzip-transport'
 restored={k:raw[k] for k in ('sha256','bytes')};restored['mode']=493
 need(actual==restored,'Node is neither pinned gzip transport nor pinned real binary')
 receipt=os.environ.get('READCC_NODE24_RECEIPT','')
 need(receipt,'Restored Node requires external receipt')
 spec=importlib.util.spec_from_file_location('readcc_node24_restore',native('scripts/restore_node24_payload.py'));helper=importlib.util.module_from_spec(spec);spec.loader.exec_module(helper)
 need(helper.EXPECTED['transport']==expected and helper.EXPECTED['restored']==restored,'Node helper/manifest identity drift')
 helper.run('check',ROOT,pathlib.Path(receipt).absolute())
 return n,expected,'restored-device-Mach-O'
def source_delta(base):
 env=dict(os.environ,GIT_OPTIONAL_LOCKS='0',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
 def git(*args):return subprocess.check_output(['git','-C',str(ROOT),*args],env=env).decode().split('\0')
 return {n for n in git('diff','--name-only','-z',base,'--')+git('ls-files','--others','--exclude-standard','-z') if n}

REVIEW61='Build/ReadccUnified/READCC61_SOURCE_REVIEW.json'
REVIEW61_BASE='b7655d4cd725474db9b00b8a67d7a0427a6eb3b1'
def verify_node_transport_source():
 # Only a worktree representation change is eligible; committed/index Node
 # content must remain the original executable gzip in both frozen revisions.
 env=dict(os.environ,GIT_OPTIONAL_LOCKS='0',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
 def git(*args):return subprocess.check_output(['git','-C',str(ROOT),*args],env=env)
 tree=('100755 blob '+NODE24_GIT_BLOB+'\t'+NODE24+'\0').encode()
 for rev in (REVIEW61_BASE,'HEAD'):
  need(git('ls-tree','-z',rev,'--',NODE24)==tree,'Node restored representation source drift: '+rev)
 index=('100755 '+NODE24_GIT_BLOB+' 0\t'+NODE24+'\0').encode()
 need(git('ls-files','--stage','-z','--',NODE24)==index,'Node restored representation index drift')
def reviewed_delta61(inputs,paths):
 delta=source_delta(REVIEW61_BASE)-{'COMBINED_SOURCE_MANIFEST.json',REVIEW61}
 if NODE24 in delta:
  node,expected,state=node_transport(paths)
  if state=='restored-device-Mach-O':
   need(node==NODE24 and NODE24 not in inputs,'Node restoration cannot mask a reviewed Node candidate change')
   verify_node_transport_source()
   delta.remove(NODE24)
 return delta

def verify_review61(m,paths):
 need(REVIEW61 in paths,'ReadCC61 owned source review missing')
 raw=native(REVIEW61).read_bytes();review=json.loads(raw);a=m['acceptance']
 need(sha(raw)==a.get('main_readiness_evidence_sha256'),'ReadCC61 review evidence digest drift')
 need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC61 source review not accepted')
 need(review.get('candidate_baseline')==REVIEW61_BASE,'ReadCC61 candidate baseline drift')
 need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC61 native validation must remain pending')
 need(review.get('build_identity')==read('Build/ReadccUnified/BUILD_METADATA.json'),'ReadCC61 review/build identity drift')
 inputs=review.get('inputs');need(isinstance(inputs,dict) and inputs,'ReadCC61 reviewed inputs missing')
 delta=reviewed_delta61(inputs,paths)
 need(set(inputs)==delta,'ReadCC61 reviewed input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
 digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
 need(review.get('input_delta_sha256')==digest and a.get('metadata_input_delta_sha256')==digest,'ReadCC61 input-delta seal drift')
 for n,e in inputs.items():
  need(n in paths and record(n)==e and all(paths[n].get(k)==e[k] for k in ('sha256','bytes','mode')),'ReadCC61 unreviewed input drift: '+n)

def historical_record(rev, n):
    raw=subprocess.check_output(['git','-C',str(ROOT),'show',f'{rev}:{n}'])
    tree=subprocess.check_output(['git','-C',str(ROOT),'ls-tree',rev,'--',n]).decode()
    mode=493 if tree.split(None,1)[0].endswith('755') else 420
    return {'sha256':sha(raw),'bytes':len(raw),'mode':mode}

def verify_review61_historical(m,paths):
    """Validate the frozen ReadCC61 review against its frozen parent, not 62 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW62_BASE}:{REVIEW61}'])
    current=native(REVIEW61).read_bytes()
    need(current==prior,'historical ReadCC61 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW62_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC61 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW61_BASE,'ReadCC61 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC61 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC61 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC61 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW61_BASE,REVIEW62_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW61}
    need(set(inputs)==delta,'ReadCC61 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC61 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc61_review_sha256')==sha(prior),'ReadCC61 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW62_BASE,n)==e,'ReadCC61 historical input drift: '+n)

REVIEW62='Build/ReadccUnified/READCC62_SOURCE_REVIEW.json'
REVIEW62_BASE='90e236b3ced53dc8b084bc61137ff2b921aa7fcc'

REVIEW63='Build/ReadccUnified/READCC63_SOURCE_REVIEW.json'
REVIEW63_BASE='e29712d39334fa9fb7a5eef9e9712e1c45992c8c'

def verify_review62_historical(m,paths):
    """Validate the frozen ReadCC62 review against its frozen parent, not 63 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW63_BASE}:{REVIEW62}'])
    current=native(REVIEW62).read_bytes()
    need(current==prior,'historical ReadCC62 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW63_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC62 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW62_BASE,'ReadCC62 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC62 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC62 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC62 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW62_BASE,REVIEW63_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW62}
    need(set(inputs)==delta,'ReadCC62 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC62 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc62_review_sha256')==sha(prior),'ReadCC62 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW63_BASE,n)==e,'ReadCC62 historical input drift: '+n)

REVIEW64='Build/ReadccUnified/READCC64_SOURCE_REVIEW.json'
REVIEW64_BASE='4673c149c6c22eda0e4a08c06f603611a516e00e'

def verify_review63_historical(m,paths):
    """Validate the frozen ReadCC63 review against its frozen parent, not 64 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW64_BASE}:{REVIEW63}'])
    current=native(REVIEW63).read_bytes()
    need(current==prior,'historical ReadCC63 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW64_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC63 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW63_BASE,'ReadCC63 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC63 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC63 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC63 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW63_BASE,REVIEW64_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW63}
    need(set(inputs)==delta,'ReadCC63 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC63 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc63_review_sha256')==sha(prior),'ReadCC63 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW64_BASE,n)==e,'ReadCC63 historical input drift: '+n)

REVIEW65='Build/ReadccUnified/READCC65_SOURCE_REVIEW.json'
REVIEW65_BASE='90da1956ccaee6d7fdf11924fcb5fc9767fa182e'

def verify_review64_historical(m,paths):
    """Validate the frozen ReadCC64 review against its frozen parent, not 65 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW65_BASE}:{REVIEW64}'])
    current=native(REVIEW64).read_bytes()
    need(current==prior,'historical ReadCC64 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW65_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC64 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW64_BASE,'ReadCC64 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC64 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC64 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC64 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW64_BASE,REVIEW65_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW64}
    need(set(inputs)==delta,'ReadCC64 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC64 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc64_review_sha256')==sha(prior),'ReadCC64 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW65_BASE,n)==e,'ReadCC64 historical input drift: '+n)

REVIEW66='Build/ReadccUnified/READCC66_SOURCE_REVIEW.json'
REVIEW66_BASE='52450734ae30537c1a72eb37eacf6ce87da7d24d'

def verify_review65_historical(m,paths):
    """Validate the frozen ReadCC65 review against its frozen parent, not 66 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW66_BASE}:{REVIEW65}'])
    current=native(REVIEW65).read_bytes()
    need(current==prior,'historical ReadCC65 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW66_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC65 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW65_BASE,'ReadCC65 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC65 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC65 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC65 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW65_BASE,REVIEW66_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW65}
    need(set(inputs)==delta,'ReadCC65 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC65 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc65_review_sha256')==sha(prior),'ReadCC65 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW66_BASE,n)==e,'ReadCC65 historical input drift: '+n)

REVIEW67='Build/ReadccUnified/READCC67_SOURCE_REVIEW.json'
REVIEW67_BASE='c870d5666353056c0b197d0ab1d5f5876aa2f04e'

def verify_review66_historical(m,paths):
    """Validate the frozen ReadCC66 review against its frozen parent, not 67 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW67_BASE}:{REVIEW66}'])
    current=native(REVIEW66).read_bytes()
    need(current==prior,'historical ReadCC66 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW67_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC66 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW66_BASE,'ReadCC66 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC66 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC66 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC66 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW66_BASE,REVIEW67_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW66}
    need(set(inputs)==delta,'ReadCC66 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC66 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc66_review_sha256')==sha(prior),'ReadCC66 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW67_BASE,n)==e,'ReadCC66 historical input drift: '+n)

REVIEW68='Build/ReadccUnified/READCC68_SOURCE_REVIEW.json'
REVIEW68_BASE='f8fecc353f97f46563a0e5801269cca47b7f3d11'

def verify_review67_historical(m,paths):
    """Validate the frozen ReadCC67 review against its frozen parent, not 68 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW68_BASE}:{REVIEW67}'])
    current=native(REVIEW67).read_bytes()
    need(current==prior,'historical ReadCC67 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW68_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC67 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW67_BASE,'ReadCC67 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC67 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC67 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC67 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW67_BASE,REVIEW68_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW67}
    need(set(inputs)==delta,'ReadCC67 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC67 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc67_review_sha256')==sha(prior),'ReadCC67 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW68_BASE,n)==e,'ReadCC67 historical input drift: '+n)

REVIEW69='Build/ReadccUnified/READCC69_SOURCE_REVIEW.json'
REVIEW69_BASE='cbae154d51888eaa11f0cc0ae0f1a68d80809413'

def verify_review68_historical(m,paths):
    """Validate the frozen ReadCC68 review against its frozen parent, not 69 bytes."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW69_BASE}:{REVIEW68}'])
    current=native(REVIEW68).read_bytes()
    need(current==prior,'historical ReadCC68 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW69_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC68 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW68_BASE,'ReadCC68 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC68 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC68 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC68 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW68_BASE,REVIEW69_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW68}
    need(set(inputs)==delta,'ReadCC68 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC68 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc68_review_sha256')==sha(prior),'ReadCC68 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW69_BASE,n)==e,'ReadCC68 historical input drift: '+n)

def _candidate_delta(inputs,paths,baseline,review_file):
 delta=source_delta(baseline)-{'COMBINED_SOURCE_MANIFEST.json',review_file}
 if NODE24 in delta:
  node,expected,state=node_transport(paths)
  if state=='restored-device-Mach-O':
   need(node==NODE24 and NODE24 not in inputs,'Node restoration cannot mask a reviewed Node candidate change')
   verify_node_transport_source()
   tree=('100755 blob '+NODE24_GIT_BLOB+'\t'+NODE24+'\0').encode()
   need(subprocess.check_output(['git','-C',str(ROOT),'ls-tree','-z',baseline,'--',NODE24])==tree,'Node restored representation source drift: '+baseline)
   delta.remove(NODE24)
 return delta

def _verify_candidate(m,paths,baseline,review_file,delta_for,label):
 need(review_file in paths,label+' source review missing')
 raw=native(review_file).read_bytes();review=json.loads(raw);a=m['acceptance']
 need(sha(raw)==a.get('main_readiness_evidence_sha256'),label+' review evidence digest drift')
 need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),label+' source review not accepted')
 need(review.get('candidate_baseline')==baseline,label+' candidate baseline drift')
 need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW',label+' native validation must remain pending')
 need(review.get('build_identity')==read('Build/ReadccUnified/BUILD_METADATA.json'),label+' review/build identity drift')
 inputs=review.get('inputs');need(isinstance(inputs,dict) and inputs,label+' reviewed inputs missing')
 delta=delta_for(inputs,paths)
 need(set(inputs)==delta,label+' reviewed input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
 digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
 need(review.get('input_delta_sha256')==digest and a.get('metadata_input_delta_sha256')==digest,label+' input-delta seal drift')
 for n,e in inputs.items():
  need(n in paths and record(n)==e and all(paths[n].get(k)==e[k] for k in ('sha256','bytes','mode')),label+' unreviewed input drift: '+n)

def reviewed_delta62(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW62_BASE,REVIEW62)

def reviewed_delta63(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW63_BASE,REVIEW63)

def verify_review62(m,paths):
 _verify_candidate(m,paths,REVIEW62_BASE,REVIEW62,reviewed_delta62,'ReadCC62')
 old=native('Build/ReadccUnified/READCC61_SOURCE_REVIEW.json').read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW62_BASE+':Build/ReadccUnified/READCC61_SOURCE_REVIEW.json'])
 need(sha(old)==sha(prior),'historical ReadCC61 source review changed')

def verify_review63(m,paths):
 _verify_candidate(m,paths,REVIEW63_BASE,REVIEW63,reviewed_delta63,'ReadCC63')
 old=native(REVIEW62).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW63_BASE+':'+REVIEW62])
 need(old==prior,'historical ReadCC62 source review changed')

def reviewed_delta64(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW64_BASE,REVIEW64)

def verify_review64(m,paths):
 _verify_candidate(m,paths,REVIEW64_BASE,REVIEW64,reviewed_delta64,'ReadCC64')
 old=native(REVIEW63).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW64_BASE+':'+REVIEW63])
 need(old==prior,'historical ReadCC63 source review changed')

def reviewed_delta65(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW65_BASE,REVIEW65)

def verify_review65(m,paths):
 _verify_candidate(m,paths,REVIEW65_BASE,REVIEW65,reviewed_delta65,'ReadCC65')
 old=native(REVIEW64).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW65_BASE+':'+REVIEW64])
 need(old==prior,'historical ReadCC64 source review changed')

def reviewed_delta66(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW66_BASE,REVIEW66)

def verify_review66(m,paths):
 _verify_candidate(m,paths,REVIEW66_BASE,REVIEW66,reviewed_delta66,'ReadCC66')
 old=native(REVIEW65).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW66_BASE+':'+REVIEW65])
 need(old==prior,'historical ReadCC65 source review changed')

def reviewed_delta67(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW67_BASE,REVIEW67)

def verify_review67(m,paths):
 _verify_candidate(m,paths,REVIEW67_BASE,REVIEW67,reviewed_delta67,'ReadCC67')
 old=native(REVIEW66).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW67_BASE+':'+REVIEW66])
 need(old==prior,'historical ReadCC66 source review changed')

def reviewed_delta68(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW68_BASE,REVIEW68)

def verify_review68(m,paths):
 _verify_candidate(m,paths,REVIEW68_BASE,REVIEW68,reviewed_delta68,'ReadCC68')
 old=native(REVIEW67).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW68_BASE+':'+REVIEW67])
 need(old==prior,'historical ReadCC67 source review changed')

def reviewed_delta69(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW69_BASE,REVIEW69)

def verify_review69(m,paths):
 _verify_candidate(m,paths,REVIEW69_BASE,REVIEW69,reviewed_delta69,'ReadCC69')
 old=native(REVIEW68).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW69_BASE+':'+REVIEW68])
 need(old==prior,'historical ReadCC68 source review changed')

REVIEW70='Build/ReadccUnified/READCC70_SOURCE_REVIEW.json'
# The successful published 69 tree, NOT the historical local HEAD.
REVIEW70_BASE='842161eb0afa57c6e95117958cb1fb848a3fc2e7'

def verify_review69_historical(m,paths):
    """Freeze original 69 bytes and validate its inputs in the published 69 tree."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW70_BASE}:{REVIEW69}'])
    current=native(REVIEW69).read_bytes()
    need(current==prior,'historical ReadCC69 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW70_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC69 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW69_BASE,'ReadCC69 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC69 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC69 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC69 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW69_BASE,REVIEW70_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW69}
    need(set(inputs)==delta,'ReadCC69 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC69 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc69_review_sha256')==sha(prior),'ReadCC69 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW70_BASE,n)==e,'ReadCC69 historical input drift: '+n)

def reviewed_delta70(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW70_BASE,REVIEW70)

def verify_review70(m,paths):
 _verify_candidate(m,paths,REVIEW70_BASE,REVIEW70,reviewed_delta70,'ReadCC70')
 old=native(REVIEW69).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW70_BASE+':'+REVIEW69])
 need(old==prior,'historical ReadCC69 source review changed')


REVIEW71='Build/ReadccUnified/READCC71_SOURCE_REVIEW.json'
# Exact successful shipped70 tree; remote commit is not needed for tree-bound review.
REVIEW71_BASE='7240cf0de4ed5e36a50757434c947015fdd6dd1c'

def verify_review70_historical(m,paths):
    """Freeze original 70 bytes and validate its inputs in the published 70 tree."""
    prior=subprocess.check_output(['git','-C',str(ROOT),'show',f'{REVIEW71_BASE}:{REVIEW70}'])
    current=native(REVIEW70).read_bytes()
    need(current==prior,'historical ReadCC70 source review changed')
    review=json.loads(prior); old_build=json.loads(subprocess.check_output(
        ['git','-C',str(ROOT),'show',f'{REVIEW71_BASE}:Build/ReadccUnified/BUILD_METADATA.json']))
    need(review.get('status')=='ACCEPTED_FOR_NATIVE_VALIDATION' and review.get('reviewer'),'ReadCC70 source review not accepted')
    need(review.get('candidate_baseline')==REVIEW70_BASE,'ReadCC70 candidate baseline drift')
    need(review.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','ReadCC70 native validation must remain pending')
    need(review.get('build_identity')==old_build,'ReadCC70 historical build identity drift')
    inputs=review.get('inputs'); need(isinstance(inputs,dict) and inputs,'ReadCC70 reviewed inputs missing')
    delta={n for n in subprocess.check_output(['git','-C',str(ROOT),'diff','--name-only','-z',REVIEW70_BASE,REVIEW71_BASE]).decode().split('\0') if n}
    delta -= {'COMBINED_SOURCE_MANIFEST.json',REVIEW70}
    need(set(inputs)==delta,'ReadCC70 historical input set mismatch extra='+repr(sorted(delta-set(inputs)))+' missing='+repr(sorted(set(inputs)-delta)))
    digest=sha(json.dumps(inputs,sort_keys=True,separators=(',',':')).encode())
    need(review.get('input_delta_sha256')==digest,'ReadCC70 historical input-delta drift')
    need(m['acceptance'].get('historical_readcc70_review_sha256')==sha(prior),'ReadCC70 historical evidence digest drift')
    for n,e in inputs.items():
        need(n in paths and historical_record(REVIEW71_BASE,n)==e,'ReadCC70 historical input drift: '+n)

def reviewed_delta71(inputs,paths):
 return _candidate_delta(inputs,paths,REVIEW71_BASE,REVIEW71)

def verify_review71(m,paths):
 _verify_candidate(m,paths,REVIEW71_BASE,REVIEW71,reviewed_delta71,'ReadCC71')
 old=native(REVIEW70).read_bytes()
 prior=subprocess.check_output(['git','-C',str(ROOT),'show',REVIEW71_BASE+':'+REVIEW70])
 need(old==prior,'historical ReadCC70 source review changed')

def main():
 raw=native('COMBINED_SOURCE_MANIFEST.json').read_bytes();m=json.loads(raw)
 need(m.get('schema')==1 and m.get('base_commit')==BASE and m.get('verified_remote')=='https://github.com/orangemoon55/Yuedu-reader.git','manifest identity')
 need(m.get('distribution')=='UNSIGNED_NO_TEAM' and m.get('build_context')=='readcc-unified-20261207-2218','distribution/context')
 a=m['acceptance'];need(a.get('source_ready_for_single_build') is True and a.get('blockers')==[],'source not ready')
 need(a.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW','native evidence must remain pending')
 r=a['source_review'];need(r.get('status')=='ACCEPTED' and r.get('reviewer') and r.get('evidence_paths') and all(n in m['paths'] for n in r['evidence_paths']),'owned source review evidence required')
 scope=m['scope'];need(scope.get('private_data_included') is False and scope.get('unowned_wip_included')==[] and scope.get('features')==['music','shortDrama','film'] and set(scope.get('excluded_iDuanJu_roles',[]))=={'Manga','Novel','Telegram'},'scope')
 paths=m['paths'];need(paths and 'COMBINED_SOURCE_MANIFEST.json' not in paths,'allowlist')
 node,node_expected,node_state=node_transport(paths)
 categories={'music86','short-drama-gpl','film','film-license','integration','required-music-prerequisite','required-navigation-fix','license','build','test','provenance'}
 for n,e in paths.items():
  need(e.get('category') in categories and e.get('reason'),'ownership missing: '+n);need(not n.startswith('.music-restore-backup/') and not n.lower().endswith(('.p12','.pfx','.key','.mobileprovision','.provisionprofile')),'excluded/private file')
  actual=node_expected if n==node and node_state=='restored-device-Mach-O' else record(n);need(e.get('mode') in (420,493) and all(actual[k]==e[k] for k in ('sha256','bytes','mode')),'source digest/mode drift: '+n)
 for n,s in HISTORICAL.items():need(sha(native('Build/ReadccCombined/'+n).read_bytes())==s,'preserved music/prerequisite baseline drift')
 music_raw=native('Build/ReadccCombined/MUSIC_CURRENT.json').read_bytes();need(sha(music_raw)==MUSIC_CURRENT_SHA,'reviewed Music_CURRENT hash drift');music=json.loads(music_raw);original=read('Build/ReadccCombined/MUSIC86_ORIGINAL.json')
 need(len(original)==86 and music.get('original86')==original,'original86 provenance/membership')
 need(music.get('reference_commit')=='9e55c5ed11c2664cdce939964c05569fa40dc633' and music.get('reference_tree')=='460374b24ccafbe4889a026417148ca3ff67d8fa','music reference identity')
 need({n for n,e in paths.items() if e['category']=='music86'}==set(original),'Music86 ownership changed')
 current=music['current'];exceptions=music['documented_exceptions'];need(set(original)<=set(current) and set(exceptions)=={n for n in original if original[n]!=current[n]},'music exceptions not exact')
 for n,e in current.items():
  need(record(n)==e,'approved music/UI/lease/routing drift: '+n)
  if n in paths:need(all(paths[n][k]==e[k] for k in ('sha256','bytes','mode')),'manifest music digest drift')
 for n,e in exceptions.items():need(e.get('original')==original[n] and e.get('current')==current[n] and e.get('reason'),'music exception provenance')
 build=read('Build/ReadccUnified/BUILD_METADATA.json');need(build.get('branch')=='minis/readcc71-nativeblue-20270102' and build.get('version')=='1.0.3' and build.get('build')=='71','fixed build identity')
 project=native('Yuedu-Reader.xcodeproj/project.pbxproj').read_text();need(set(re.findall(r'CURRENT_PROJECT_VERSION\s*=\s*([^;]+);',project))=={'71'},'project build drift')
 need(set(re.findall(r'MARKETING_VERSION\s*=\s*([^;]+);',project))=={'1.0.3'},'project marketing version drift')
 config=native('xcconfig/Yuedu-reader_version.xcconfig').read_text().splitlines()
 need('MARKETING_VERSION = 1.0.3' in config and 'CURRENT_PROJECT_VERSION = 71' in config,'base version drift')
 env=dict(__import__('os').environ,GIT_OPTIONAL_LOCKS='0',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
 def git(*args):return subprocess.check_output(['git','-C',str(ROOT),*args],env=env).decode().split('\0')
 changed={n for n in git('diff','--name-only','-z',BASE,'--')+git('ls-files','--others','--exclude-standard','-z') if n}
 expected=set(paths)|{'COMBINED_SOURCE_MANIFEST.json'};need(changed==expected,'exact BASE28 delta mismatch extra='+repr(sorted(changed-expected))+' missing='+repr(sorted(expected-changed)))
 verify_review61_historical(m,paths)
 verify_review62_historical(m,paths)
 verify_review63_historical(m,paths)
 verify_review64_historical(m,paths)
 verify_review65_historical(m,paths)
 verify_review66_historical(m,paths)
 verify_review67_historical(m,paths)
 verify_review68_historical(m,paths)
 verify_review69_historical(m,paths)
 verify_review70_historical(m,paths)
 verify_review71(m,paths)
 need(build['distribution']==m['distribution'],'build distribution drift')
 print(json.dumps({'result':'EXACT_COMBINED_SOURCE_GATE_PASS','base_commit':BASE,'manifest_sha256':sha(raw),'included_paths':len(paths),'music86':86,'music_exceptions':len(exceptions),'music_current_sha256':sha(music_raw),'native_tests':'REQUIRED_NEXT_NOT_CLAIMED_BY_THIS_GATE','network_calls':0,'node24_state':node_state},indent=2))
if __name__=='__main__':
 try:main()
 except (ValueError,KeyError,OSError,subprocess.CalledProcessError) as e:print('COMBINATION_GATE_REJECTED: '+str(e),file=sys.stderr);sys.exit(1)
