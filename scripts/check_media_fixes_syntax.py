#!/usr/bin/env python3
"""Compare Tree-sitter parser diagnostics to HEAD; not a Swift/Xcode typecheck."""
from pathlib import Path
import json, subprocess
from tree_sitter import Language, Parser
import tree_sitter_swift
ROOT=Path(__file__).resolve().parents[1]
parser=Parser(Language(tree_sitter_swift.language()))
def errors(data):
    tree=parser.parse(data); found=[]
    def visit(node):
        if node.is_error or node.is_missing:
            found.append({'kind':node.type,'line':node.start_point.row+1,'text':data[node.start_byte:node.end_byte].decode(errors='replace')[:100]})
        for child in node.children: visit(child)
    visit(tree.root_node); return found
changed=subprocess.check_output(['git','diff','--name-only','-z','HEAD'],cwd=ROOT).decode().split('\0')
untracked=subprocess.check_output(['git','ls-files','--others','--exclude-standard','-z'],cwd=ROOT).decode().split('\0')
report=[]; new=False
for name in sorted(set(changed+untracked)):
    if not name.endswith('.swift'): continue
    path=ROOT/name
    old=subprocess.run(['git','show',f'HEAD:{name}'],cwd=ROOT,capture_output=True).stdout
    before,after=errors(old),errors(path.read_bytes())
    # Existing Swift regex literals are unsupported by this parser. A changed
    # diagnostic is printed for manual review rather than claimed as compiled.
    from collections import Counter
    signature=lambda e:Counter((x['kind'],x['text']) for x in e)
    added=list((signature(after)-signature(before)).elements())
    new|=bool(added)
    report.append({'file':name,'baseline_count':len(before),'current_count':len(after),'new_diagnostics':added,'current_diagnostics':after})
print(json.dumps({'native_compilation':False,'new_parser_diagnostics':new,'files':report},ensure_ascii=False,indent=2))
raise SystemExit(1 if new else 0)
