#!/usr/bin/env python3
"""Source-derived branch fixtures, NOT Swift execution/typechecking or audio tests."""
import argparse, hashlib, json, re, sys, zipfile
from pathlib import Path
IOS='Packages/CodaMusic/Sources/Coda/Core/Player/PlayerServiceIOS.swift'
DECK='Packages/CodaMusic/Sources/Coda/Core/Player/Streaming/AudioPlaybackDeck.swift'
NATIVE='Packages/CodaMusic/Tests/CodaCoreTests/CodaDeviceMediaNativeTests.swift'
HOST='Tests/iOS/yuedu appTests/ReadccCodaDeviceMediaNativeTests.swift'

def body(text, signature):
    start=text.index('{',text.index(signature))+1
    depth=1
    for end in range(start,len(text)):
        depth += (text[end]=='{')-(text[end]=='}')
        if not depth:return text[start:end]
    raise ValueError('unclosed function')

def compact(s):return ' '.join(s.split())

def check(texts):
    ios,deck=texts[IOS],texts[DECK]
    f=body(ios,'func invalidateUnfinishedPlaybackResolution()')
    rows=[]
    def expect(name,value):rows.append({'name':name,'passed':bool(value)})
    guard='guard trackResolution != nil, engine.itemID == nil else { return }'
    expect('ios_installed_guard_binds_real_itemID',guard in f and 'deckLoaded' not in ios)
    effects=['resolveGeneration += 1','trackResolution?.task.cancel()','trackResolution = nil',
             'playbackProviderSession = nil','clearEngine()','releaseCurrentPlaybackResources()',
             'isPlaying = false','isBuffering = false','NowPlayingManager.shared.updateElapsed(progress, rate: 0)']
    expected=['guard currentTrack?.isDeviceMedia != true else { return }',guard]+effects
    expect('exact_device_pending_cancel_session_resource_effects',compact(f)==compact('\n'.join(expected)))
    load=body(deck,'func load(_ source: URL')
    clear=body(deck,'func clear()')
    expect('installation_identity_precedes_first_suspend',load.index('itemID = id') < load.index('await AudioPlaybackFormat.load'))
    expect('load_rejects_replaced_instance_and_cancellation','guard itemID == id, !Task.isCancelled else { return false }' in load)
    expect('clear_releases_item_identity_and_continuation','itemID = nil' in clear and 'loadContinuation?.resume(returning: false)' in clear)
    expect('service_installation_generation_guards_retained','guard isCurrentPlaybackResolution(generation), installationID == engineInstallationID else { return .superseded }' in ios and 'engineInstallationID = UUID()' in body(ios,'func clearEngine()'))
    guards=re.findall(r'guard (.*?) else \{ return \}',f)
    mapping={'currentTrack?.isDeviceMedia != true':lambda x:not x['device'],
             'trackResolution != nil':lambda x:x['pending'],
             'engine.itemID == nil':lambda x:not x['installed']}
    cases=[('pending_remote',True,False,False,True),('custom_source_pending',True,False,True,False),
           ('installed_loading',True,True,False,False),('installed_playing',False,True,False,False),
           ('no_pending',False,False,False,False),('local_device_pending',True,False,True,False),
           ('device_installed',True,True,True,False),('no_pending_after_cancel',False,False,False,False)]
    valid_effects=all(s in f for s in effects)
    for name,pending,installed,device,wanted in cases:
        fixture=dict(pending=pending,installed=installed,device=device)
        try:
            terms=[t.strip() for g in guards for t in g.split(',')]
            decision=all(mapping[t](fixture) for t in terms)
            observed=dict(cancelled=decision and pending,generation=8+int(decision),
                          session_cleared=decision,resources_released=decision,installed=installed if not decision else False)
            expected_state=dict(cancelled=wanted and pending,generation=8+int(wanted),
                                session_cleared=wanted,resources_released=wanted,installed=installed if not wanted else False)
            good=valid_effects and observed==expected_state
        except (KeyError,ValueError):good=False
        expect(name,good)
    return rows

def read_input(p):
    if p.is_dir():return {k:(p/k).read_text() for k in (IOS,DECK)}
    with zipfile.ZipFile(p) as z:return {k:z.read(k).decode() for k in (IOS,DECK)}

def main():
    a=argparse.ArgumentParser();a.add_argument('input',type=Path);a.add_argument('--mutations',action='store_true');args=a.parse_args()
    texts=read_input(args.input)
    if args.mutations:
        changes=[('wrong_platform_field','engine.itemID == nil','!deckLoaded'),
          ('readiness_not_installation','engine.itemID == nil','!engine.isReady'),
          ('missing_installed_guard',', engine.itemID == nil',''),
          ('missing_device_guard','guard currentTrack?.isDeviceMedia != true else { return }',''),
          ('missing_pending_guard','trackResolution != nil, ',''),
          ('missing_cancel','trackResolution?.task.cancel()',''),
          ('missing_generation','resolveGeneration += 1',''),
          ('missing_session_clear','playbackProviderSession = nil',''),
          ('missing_resource_release','releaseCurrentPlaybackResources()','')]
        results=[]
        for name,old,new in changes:
            modified=dict(texts);f=body(texts[IOS],'func invalidateUnfinishedPlaybackResolution()')
            assert old in f,old
            modified[IOS]=texts[IOS].replace(f,f.replace(old,new,1),1)
            results.append(dict(name=name,rejected=not all(x['passed'] for x in check(modified))))
        print(json.dumps(dict(kind='source-mutation-not-native',mutations=results,rejected=sum(x['rejected'] for x in results)),sort_keys=True))
        return 0 if all(x['rejected'] for x in results) else 1
    rows=check(texts);passed=sum(r['passed'] for r in rows)
    result=dict(kind='source-contract-only-not-native',pass_count=passed,fail_count=len(rows)-passed,checks=rows)
    print(json.dumps(result,sort_keys=True))
    return int(passed!=len(rows))
if __name__=='__main__':sys.exit(main())
