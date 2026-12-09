#!/usr/bin/env python3
"""Fail-closed pre-build gate for the exact combination, not a whole-WIP upload."""
import hashlib,json,pathlib,stat,subprocess,sys
ROOT=pathlib.Path(__file__).resolve().parents[1]
BASE='28d590a6813d2df7f8cc78389ec9f5e710349381'
MUSIC_MANIFEST_SHA='f2dfc043220bc9e190824d1895e5f9f632385a4406c562f47ddffa92440d9f06'

def need(ok,message):
    if not ok: raise ValueError(message)
def sha(data): return hashlib.sha256(data).hexdigest()

def music_contract(root, paths):
    original_raw=(root/'Build/ReadccCombined/MUSIC86_ORIGINAL.json').read_bytes()
    need(sha(original_raw)=='c1d84e83f9b6aedfa50b12c4741184fd57ccef02e1fe33ffb902b9737d9a87a2','Original Music86 baseline manifest changed')
    original=json.loads(original_raw)
    music_raw=(root/'Build/ReadccCombined/MUSIC86.json').read_bytes()
    need(sha(music_raw)==MUSIC_MANIFEST_SHA,'Approved current Music86 manifest changed')
    music=json.loads(music_raw)
    a=json.loads((root/'Build/ReadccCombined/MUSIC86_AMENDMENT.json').read_bytes())
    name='Packages/CodaMusic/Sources/Coda/Core/Storage/CodaDeviceMediaLibrary.swift'
    need(len(original)==len(music)==86 and set(original)==set(music),'Music86 membership changed')
    need(a.get('schema')==1 and a.get('allowed_path')==name and a.get('original_manifest_sha256')==sha(original_raw),'Unauthorized Music86 amendment identity')
    need(a.get('previous_commit')=='3647804bbabdaf9d9df18cdae4e5f619a4121543' and a.get('other_music_paths_unchanged')==85,'Music86 amendment baseline mismatch')
    need(a.get('old')==original[name] and a.get('new')==music[name],'Music86 amendment byte/mode record mismatch')
    need({n for n in original if original[n]!=music[n]}=={name},'Only the approved missing-symbol file may differ from original Music86')
    need({n for n,e in paths.items() if e.get('category')=='music86'}==set(music),'Exact Music86 ownership changed')
    return music

def git(*args): return subprocess.check_output(['git',*args],cwd=ROOT).decode().split('\0')
def main():
    manifest_path=ROOT/'COMBINED_SOURCE_MANIFEST.json'
    raw=manifest_path.read_bytes(); m=json.loads(raw)
    need(m.get('schema')==1 and m.get('base_commit')==BASE,'Incorrect combination base/schema')
    need(m.get('verified_remote')=='https://github.com/orangemoon55/Yuedu-reader.git','Not the verified GitHub target')
    need(m.get('distribution')=='UNSIGNED_NO_TEAM','Incorrect signature/distribution policy')
    approval=m.get('acceptance',{})
    need(m.get('build_context')=='readcc-unified-20261207-2218','Incorrect unified build context')
    need(approval.get('native_validation')=='PENDING_REQUIRED_IN_WORKFLOW',
         'Native validation must remain pending before this CI, never fabricated PASS')
    review=approval.get('source_review',{})
    need(review.get('status')=='ACCEPTED' and isinstance(review.get('reviewer'),str) and review['reviewer'].strip(),
         'Explicit source review is required independently of native CI')
    evidence=review.get('evidence_paths')
    need(isinstance(evidence,list) and evidence and all(isinstance(n,str) and n in m.get('paths',{}) for n in evidence),
         'Source review evidence must be nonempty manifest-owned paths')
    need(approval.get('source_ready_for_single_build') is True and approval.get('blockers')==[],
         'Source acceptance is incomplete: no branch dispatch/package permitted')
    scope=m.get('scope',{})
    need(scope.get('private_data_included') is False and scope.get('unowned_wip_included')==[],
         'Private/unowned content is not permitted')
    need(set(scope.get('excluded_iDuanJu_roles',[]))=={'Manga','Novel','Telegram'},'Incorrect upstream-role exclusion')
    need(scope.get('features')==['music','shortDrama','film'],'Unified feature contract must include music, shortDrama and film in order')
    paths=m['paths']; need(bool(paths),'Empty source allowlist')
    allowed_categories={'music86','short-drama-gpl','film','film-license','integration','required-music-prerequisite','required-navigation-fix','license','build','test','provenance'}
    for name,e in paths.items():
        parts=pathlib.PurePosixPath(name)
        need(not parts.is_absolute() and '..' not in parts.parts and name!='COMBINED_SOURCE_MANIFEST.json','Unsafe/self-referential allowlist path')
        need(e['category'] in allowed_categories and e.get('reason'),'Missing explicit ownership/reason: '+name)
        need(not name.lower().endswith(('.p12','.pfx','.mobileprovision','.provisionprofile','.key')),'Signing/private material not permitted')
        p=ROOT/name
        need(p.is_file() and not p.is_symlink(),'Allowlisted source missing or not a native file: '+name)
        data=p.read_bytes()
        need(sha(data)==e['sha256'] and len(data)==e['bytes'] and stat.S_IMODE(p.stat().st_mode)==e['mode'],'Source digest/mode changed: '+name)
    music=music_contract(ROOT,paths)
    for name,e in music.items():
        need(name in paths and paths[name]['category']=='music86','Original Music path not in exact allowlist: '+name)
        p=ROOT/name
        need(sha(p.read_bytes())==e['sha256'] and stat.S_IMODE(p.stat().st_mode)==e['mode'],'Original installed Music bytes changed: '+name)
    # Works both before commit (working-tree diff) and after immutable checkout.
    changed={n for n in git('diff','--name-only','-z',BASE,'--') if n}
    changed|={n for n in git('ls-files','--others','--exclude-standard','-z') if n}
    expected=set(paths)|{'COMBINED_SOURCE_MANIFEST.json'}
    need(changed==expected,'Exact changed-path set mismatch; extra='+str(sorted(changed-expected))+' missing='+str(sorted(expected-changed)))
    print(json.dumps({'result':'EXACT_COMBINED_SOURCE_GATE_PASS','base_commit':BASE,'manifest_sha256':sha(raw),'included_paths':len(paths),'music86':86,'unowned_wip':0,'private_data':False,'signature_policy':'UNSIGNED_NO_TEAM','native_tests':'REQUIRED_NEXT_NOT_CLAIMED_BY_THIS_GATE'},ensure_ascii=False,indent=2))

if __name__=='__main__':
    try: main()
    except (ValueError,KeyError,FileNotFoundError,subprocess.CalledProcessError) as e:
        print('COMBINATION_GATE_REJECTED: '+str(e),file=sys.stderr); sys.exit(1)
