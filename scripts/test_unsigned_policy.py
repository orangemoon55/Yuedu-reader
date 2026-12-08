#!/usr/bin/env python3
"""Executable portable parser/policy tests. No real signing or Apple tools."""
import pathlib,struct,tempfile,unittest
from test_ipa_compatibility import macho
from unsigned_policy import inspect_bytes,assert_unsigned_tree,remove_signatures


def signed(adhoc=True,team=False):
    original=macho(kind=2,text_size=16)
    directory=bytearray(64)
    struct.pack_into('>IIII',directory,0,0xfade0c02,len(directory),0x20200,2 if adhoc else 0)
    if team:
        struct.pack_into('>I',directory,48,56); directory[56:61]=b'TEAM\0'
    blob=struct.pack('>IIIII',0xfade0cc0,20+len(directory),1,0,20)+directory
    cmds=struct.unpack_from('<I',original,16)[0]; size=struct.unpack_from('<I',original,20)[0]
    image=bytearray(original)
    struct.pack_into('<II',image,16,cmds+1,size+16)
    off=len(image)+16
    image.extend(struct.pack('<IIII',0x1d,16,off,len(blob)))
    image.extend(blob)
    return bytes(image)


class PolicyTests(unittest.TestCase):
    def app(self,root,data=None):
        p=pathlib.Path(root)/'Test.app'; p.mkdir(); (p/'Binary').write_bytes(data or macho(kind=2,text_size=16)); return p
    def test_unsigned_is_not_adhoc(self):
        result=inspect_bytes(macho(kind=2,text_size=16))
        self.assertEqual(result[0]['form'],'unsigned'); self.assertEqual(result[0]['signature_commands'],0)
    def test_adhoc_is_signed_and_rejected(self):
        data=signed(); self.assertEqual(inspect_bytes(data)[0]['form'],'ad-hoc')
        with tempfile.TemporaryDirectory() as t:
            with self.assertRaises(ValueError): assert_unsigned_tree(self.app(t,data))
    def test_identified_signature_not_logged_as_team_value(self):
        item=inspect_bytes(signed(False,True))[0]
        self.assertEqual(item['form'],'identified-signature'); self.assertTrue(item['team_identifier_present']); self.assertNotIn('team_identifier',item)
    def test_nested_signed_binary_is_rejected(self):
        with tempfile.TemporaryDirectory() as t:
            app=self.app(t); p=app/'Frameworks'/'A.framework'; p.mkdir(parents=True); (p/'A').write_bytes(signed())
            with self.assertRaises(ValueError): assert_unsigned_tree(app)
    def test_unsigned_without_native_code_cannot_pass(self):
        with tempfile.TemporaryDirectory() as t:
            app=pathlib.Path(t)/'Test.app'; app.mkdir()
            with self.assertRaises(ValueError): assert_unsigned_tree(app)
    def test_profile_removal_and_no_sign_invocation(self):
        with tempfile.TemporaryDirectory() as t:
            app=self.app(t); (app/'embedded.mobileprovision').write_text('fixture-not-a-profile')
            (app/'_CodeSignature').mkdir(); (app/'_CodeSignature'/'CodeResources').write_text('fixture')
            calls=[]; report=remove_signatures(app,lambda *a:calls.append(a))
            self.assertEqual(calls,[]); self.assertEqual(report['signature_form'],'unsigned (no LC_CODE_SIGNATURE)')
            self.assertFalse((app/'embedded.mobileprovision').exists()); self.assertFalse((app/'_CodeSignature').exists())
    def test_removal_must_recheck_binary_not_trust_tool_exit(self):
        with tempfile.TemporaryDirectory() as t:
            app=self.app(t,signed()); calls=[]
            with self.assertRaises(ValueError): remove_signatures(app,lambda *a:calls.append(a))
            self.assertEqual(calls[0][:2],('/usr/bin/codesign','--remove-signature')); self.assertNotIn('--sign',calls[0])
    def test_successful_removal_rechecks_no_signature(self):
        with tempfile.TemporaryDirectory() as t:
            app=self.app(t,signed())
            def removal(*args): pathlib.Path(args[-1]).write_bytes(macho(kind=2,text_size=16))
            self.assertEqual(remove_signatures(app,removal)['images'][0]['slices'][0]['signature_commands'],0)
    def test_malformed_commands_fail_closed(self):
        for data in [b'\xcf\xfa\xed\xfe',signed()[:40]]:
            with self.subTest(data=data[:8]),self.assertRaises(ValueError): inspect_bytes(data)
    def test_fat_rejects_out_of_bounds_slice(self):
        data=struct.pack('>II',0xcafebabe,1)+struct.pack('>IIIII',0x100000c,0,65536,32,0)
        with self.assertRaises(ValueError): inspect_bytes(data)
    def test_all_slices_of_fat_image_are_checked(self):
        a=macho(kind=2,text_size=16); b=signed(); off=48
        data=struct.pack('>II',0xcafebabe,2)+struct.pack('>IIIII',0x100000c,0,off,len(a),0)+struct.pack('>IIIII',0x100000c,1,off+len(a),len(b),0)+a+b
        self.assertEqual([r['form'] for r in inspect_bytes(data)],['unsigned','ad-hoc'])

if __name__=='__main__': unittest.main(verbosity=2)
