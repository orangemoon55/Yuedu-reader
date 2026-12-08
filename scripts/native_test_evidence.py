#!/usr/bin/env python3
"""Bind real XCTest log + xcresulttool summary + complete xcresult to one CI head.
No success can be emitted by mocks in production. Collector revalidates all bytes.
"""
import argparse, hashlib, json, os, pathlib as P, plistlib, re, sys

def need(ok, message):
    if not ok: raise ValueError(message)
def digest(path):
    h=hashlib.sha256()
    with P.Path(path).open('rb') as f:
        for block in iter(lambda:f.read(1<<20),b''): h.update(block)
    return h.hexdigest()
def counts(summary):
    keys=('totalTestCount','passedTests','failedTests','skippedTests')
    need(isinstance(summary,dict) and all(type(summary.get(k)) is int for k in keys),'xcresult summary integer count fields missing')
    total,passed,failed,skipped=(summary[k] for k in keys)
    need(total>0 and passed==total and failed==0 and skipped==0,'native tests empty/failed/skipped')
    need(summary.get('expectedFailures',0)==0,'expected failures are not clean acceptance')
    return {'executed_tests':total,'passed':passed,'failures':0,'skipped':0}
def command(log):
    text=P.Path(log).read_text(errors='replace'); lines=text.splitlines(); found=[]
    for i,line in enumerate(lines[:-1]):
        if line.strip()=='Command line invocation:' and re.search(r'\bxcodebuild\s+test\b',lines[i+1]): found.append(lines[i+1].strip())
    need(len(found)==1,'literal native xcodebuild test command missing/ambiguous')
    cmd=found[0]
    need('-scheme IDJShortDrama' in cmd and 'platform=iOS Simulator' in cmd and 'CODE_SIGNING_ALLOWED=NO' in cmd and 'CODE_SIGNING_REQUIRED=NO' in cmd,'unexpected native command')
    need('** TEST SUCCEEDED **' in text and '** TEST FAILED **' not in text,'native success marker absent/failed')
    summaries=re.findall(r'Executed (\d+) tests?, with (\d+) failures?(?: \((\d+) unexpected\))?',text)
    need(summaries and int(summaries[-1][0])>0 and all(int(v[1])==0 for v in summaries),'XCTest literal counts missing/failed')
    # Inspect XCTest result records, not arbitrary compiler diagnostics such as
    # "Metadata extraction skipped, no AppIntents.framework dependency found".
    # The independently parsed xcresult summary still requires skippedTests == 0.
    for line in lines:
        test_skip=re.match(r"^\s*Test (?:Case|Suite)\s+['\"].*['\"]\s+(?:was\s+)?skipped\b",line,re.I)
        skip_diagnostic=re.search(r':\s*Test skipped\b',line,re.I)
        need(not test_skip and not skip_diagnostic,'skipped tests are not PASS')
        if re.match(r'^\s*(?:Executed\s+\d+\s+tests?\b|\d+\s+(?:tests?\s+)?skipped\b)',line,re.I):
            skipped=re.findall(r'\b(\d+)\s+(?:tests?\s+)?skipped\b',line,re.I)
            need(all(int(n)==0 for n in skipped),'skipped tests are not PASS')
    return cmd,int(summaries[-1][0])
def inventory(bundle):
    bundle=P.Path(bundle)
    need(bundle.is_dir() and not bundle.is_symlink() and bundle.name=='short-drama.xcresult','exact xcresult bundle missing')
    info=bundle/'Info.plist'
    need(info.is_file() and isinstance(plistlib.loads(info.read_bytes()),dict),'xcresult Info.plist missing/invalid')
    result={}
    for p in sorted(bundle.rglob('*')):
        need(not p.is_symlink(),'xcresult symlink forbidden')
        if p.is_file(): result[p.relative_to(bundle).as_posix()]={'sha256':digest(p),'bytes':p.stat().st_size}
    need(1<len(result)<=50000 and any(n.startswith('Data/') for n in result),'xcresult data store missing/bounded')
    return result

def build_evidence(out, run_id, attempt, head, manifest_sha):
    out=P.Path(out); log=out/'short-drama-native.log'; summary=out/'short-drama-summary.json'
    c=counts(json.loads(summary.read_bytes())); cmd,literal_count=command(log)
    need(c['executed_tests']==literal_count,'native log/xcresult count mismatch')
    need(type(run_id) is int and run_id>0 and attempt==1 and re.fullmatch('[0-9a-f]{40}',head or '') and re.fullmatch('[0-9a-f]{64}',manifest_sha or ''),'native identity invalid')
    return {'schema':1,'kind':'REAL_XCODEBUILD_XCTEST_EVIDENCE','run_id':run_id,'run_attempt':attempt,
            'head_sha':head,'manifest_sha256':manifest_sha,'acceptance':'PASS','counts':c,'actual_command':cmd,
            'log_sha256':digest(log),'summary_sha256':digest(summary),
            'summary_command':['xcrun','xcresulttool','get','test-results','summary','--path','trollstore-output/short-drama.xcresult'],
            'xcresult_path':'short-drama.xcresult','xcresult_files':inventory(out/'short-drama.xcresult')}

def verify(out, run_id, attempt, head, manifest_sha):
    out=P.Path(out); saved=json.loads((out/'short-drama-evidence.json').read_bytes())
    actual=build_evidence(out,run_id,attempt,head,manifest_sha)
    need(saved==actual,'native evidence identity/hash/xcresult inventory mismatch')
    return {'acceptance':'PASS','actual_command':actual['actual_command'],**actual['counts'],
            'log_path':str((out/'short-drama-native.log').resolve()),'log_sha256':actual['log_sha256'],
            'xcresult_path':str((out/'short-drama.xcresult').resolve()),'xcresult_files':len(actual['xcresult_files'])}

def main():
    p=argparse.ArgumentParser();p.add_argument('command',choices=['seal','verify']);p.add_argument('--root',required=True)
    a=p.parse_args();root=P.Path(a.root).resolve()
    need(os.environ.get('GITHUB_ACTIONS')=='true' and sys.platform=='darwin','native evidence sealing requires actual macOS Actions')
    out=root/'trollstore-output'
    m=root/'COMBINED_SOURCE_MANIFEST.json'
    if a.command=='verify':
        result=verify(out,int(os.environ['GITHUB_RUN_ID']),int(os.environ['GITHUB_RUN_ATTEMPT']),os.environ['GITHUB_SHA'],digest(m))
        print(json.dumps({'native_evidence':'VERIFIED',**result},sort_keys=True));return
    e=build_evidence(out,int(os.environ['GITHUB_RUN_ID']),int(os.environ['GITHUB_RUN_ATTEMPT']),os.environ['GITHUB_SHA'],digest(m))
    target=out/'short-drama-evidence.json'
    with target.open('x') as f:json.dump(e,f,indent=2,sort_keys=True);f.write('\n')
    print(json.dumps({'native_evidence':'SEALED','counts':e['counts'],'xcresult_files':len(e['xcresult_files'])},sort_keys=True))
if __name__=='__main__':
    try:main()
    except (ValueError,KeyError,OSError,plistlib.InvalidFileException) as e:
        print('NATIVE_EVIDENCE_REJECTED: '+str(e),file=sys.stderr);sys.exit(1)
