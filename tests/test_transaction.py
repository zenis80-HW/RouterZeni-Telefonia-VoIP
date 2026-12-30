import os,sys,unittest,tempfile,copy
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src'))
import backend as b
from test_pbx import fixture
class Transaction(unittest.TestCase):
 def test_apply_and_rollback(self):
    with tempfile.TemporaryDirectory() as td:
        root=Path(td);ast=root/'asterisk';pr=root/'private';rt=root/'runtime'
        for p in (ast,pr,rt):p.mkdir()
        state=pr/'active.json';meta=pr/'migration.json'
        old=fixture();old['default']=['sip1']
        new=fixture()
        new['modern'].update(record_in=False,record_out=False)
        new['modern']['queues']['620']=dict(name='Demo',members=['201'],strategy='ringall',timeout=50,fallback='reject')
        new['modern']['parking']=True
        new=b.validate(new,new)
        (ast/'pjsip.conf').write_text('[transport-udp]\ntype=transport\n#include "v3-pjsip.conf"\n')
        (ast/'extensions.conf').write_text('[interni]\ninclude => v3-internal\nexten => 600,1,Echo()\n#include "v3-dialplan.conf"\n')
        (ast/'voicemail.conf').write_text('#include "v3-voicemail.conf"\n')
        real_atom=b.atom
        def atom(p,data,mode=0o600,uid=0,g=0):return real_atom(p,data,mode,os.getuid(),os.getgid())
        fail=[False]
        def cli(cmd,timeout=4):
            if cmd=='core show channels count':return True,'0 active channels'
            if cmd=='pjsip show transport transport-udp':return True,'transport-udp'
            if cmd.startswith('pjsip show endpoint '):return True,'Endpoint: '+cmd.split()[-1]+'/x Not in use 0 of inf'
            if cmd=='pjsip show registrations':return True,'sip1-reg/sip:sip.example.invalid Registered'
            if cmd=='dialplan show v4-cellular-out' and fail[0]:return False,'error'
            if cmd.startswith('dialplan show '):return True,cmd.split()[-1]+' 700'
            if cmd.startswith('queue show '):return True,cmd.split()[-1]
            return True,cmd
        with patch.multiple(b,AST=ast,PR=pr,RT=rt,STATE=state,META=meta,GID=os.getgid(),atom=atom,cli=cli):
            b.put(state,old);b.put(meta,{'first':False,'owned':[],'imported_ext':['201','202','203']})
            b.apply(new,old)
            assert b.get(state)['default']==['CELLULAR','sip1']
            assert 'Echo()' in (ast/'extensions.conf').read_text()
            assert (ast/'v4-queues.conf').is_file() and (ast/'v4-parking.conf').is_file()
            before={p:p.read_bytes() for p in list(ast.iterdir())+[state,meta]}
            altered=copy.deepcopy(new);altered['default']=['sip1','CELLULAR']
            fail[0]=True
            with self.assertRaises(ValueError):b.apply(altered,new)
            assert all(p.read_bytes()==v for p,v in before.items())
if __name__=='__main__':unittest.main()
