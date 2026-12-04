"""Reproducible local-only checks; preserves stdout/stderr/exit, never dispatches."""
from pathlib import Path
import subprocess, json, datetime, os
R=Path(__file__).resolve().parents[1]
D=R.parent/'continuation-CB3E96C7/custom-source-local-import'
D.mkdir(parents=True,exist_ok=True)
log=D/'commands'; log.mkdir(exist_ok=True)
checks=[
 ('device-media-offline',['python3','-B','scripts/test_coda_device_media_offline.py']),
 ('coda-integration',['python3','-B','scripts/verify_coda_integration.py']),
 ('player-regression',['python3','-B','Packages/CodaMusic/Tests/PlayerRegression/test_now_playing_poster.py']),
 ('git-diff-check',['git','diff','--check']),
 ('foundation-swift',['sh','-c', '''if ! command -v swiftc >/dev/null 2>&1; then echo 'UNAVAILABLE: swiftc is absent in Linux/iSH; Foundation Swift helpers not executed (exit 69).' >&2; exit 69; fi
work=$(mktemp -d .coda-foundation-check.XXXXXX) || exit 1
swiftc Packages/CodaMusic/Sources/Coda/Core/Storage/CodaLXImportValidation.swift Packages/CodaMusic/Sources/Coda/Core/Storage/CodaDeviceMediaStore.swift Packages/CodaMusic/Sources/Coda/Core/Storage/CodaSourceNetworkPolicy.swift scripts/CodaDeviceMediaFoundationChecks.swift -o "$work/check" && "$work/check"
status=$?; rm -rf "$work"; exit "$status"''']),
 ('native-xcode',['sh','-c', '''if ! command -v xcodebuild >/dev/null 2>&1; then echo 'UNAVAILABLE: xcodebuild and Apple SDK/simulator are absent in Linux/iSH; native build, WebKit/AVFoundation and XCTest/UI tests NOT RUN (exit 69).' >&2; exit 69; fi
xcodebuild -project Yuedu-Reader.xcodeproj -scheme Yuedu-Reader -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:'yuedu appTests/ReadccCodaDeviceMediaOfflineTests' -only-testing:'yuedu appTests/ReadccCodaDeviceMediaNativeTests' CODE_SIGNING_ALLOWED=NO test''']),
]
results=[]
env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1')
for name,args in checks:
 start=datetime.datetime.now().isoformat()
 try:
  p=subprocess.run(args,cwd=R,text=True,capture_output=True,env=env,timeout=180)
  result=dict(name=name,command=args,cwd=str(R),started=start,finished=datetime.datetime.now().isoformat(),stdout=p.stdout,stderr=p.stderr,exit=p.returncode)
 except subprocess.TimeoutExpired as error:
  result=dict(name=name,command=args,cwd=str(R),started=start,stdout=str(error.stdout or ''),stderr=str(error.stderr or ''),exit=124)
 (log/(name+'.json')).write_text(json.dumps(result,ensure_ascii=False,indent=2))
 (log/(name+'.stdout.txt')).write_text(result['stdout'])
 (log/(name+'.stderr.txt')).write_text(result['stderr'])
 results.append(result)
 print(name, 'exit='+str(result['exit']))
 print(result['stdout'][-1000:]); print(result['stderr'][-1500:])
(D/'TEST-RESULTS.json').write_text(json.dumps(results,ensure_ascii=False,indent=2))
print('Evidence:',D/'TEST-RESULTS.json')
