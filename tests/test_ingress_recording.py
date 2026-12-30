import sys,time,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src'))
import backend as b,record_guard as r
from test_pbx import fixture

class Ingress(unittest.TestCase):
 def test_source_routing(self):
    d=fixture()
    d['boxes']['301']=dict(name='Demo',pin='123456')
    d['trunks']['sip1'].update(ips='192.0.2.10',target='group',accept_unlisted=True,dids=[dict(did='0123456789',target='reject')])
    d['modern'].update(cell_in='ext:201',inbound_vm={'CELLULAR':dict(mode='fallback',box='301',timeout=20,statuses=['NOANSWER','BUSY']), 'sip1':dict(mode='always',box='301',timeout=25,statuses=[])})
    p,q,_=b.build(b.validate(d,d))
    self.assertIn('match=192.0.2.10',p)
    self.assertIn('exten => 0123456789,1,Hangup(21)',q)
    self.assertIn('exten => _XXXXXXXXXX,1,Goto(v4-screen-sip1-default,s,1)',q)
    self.assertNotIn('exten => s,1,Goto(v4-screen-sip1-default,s,1)',q)
    self.assertIn('Set(CALLERID(name)=${V43_CALLER_LABEL})',q)
    self.assertIn('Gosub(v4-record,s,1(income,CELLULAR))',q)
    self.assertIn('Gosub(v4-record,s,1(income,sip1))',q)
    self.assertIn('Gosub(v4-record,s,1(outcome,${EXTEN}))',q)
    cell=q.split('[v4-cellular-in]')[1].split('\n[')[0]
    self.assertIn('Dial(PJSIP/201,20,t)',cell)
    self.assertIn('"${DIALSTATUS}"="BUSY"',cell)
    self.assertIn('Goto(v3-mail,301,1)',cell)
    d['trunks']['sip1']['ips']=''
    with self.assertRaises(ValueError):b.validate(d,d)
 def test_unsafe_timeout(self):
    d=fixture();d['boxes']['301']=dict(name='Demo',pin='123456')
    d['modern'].update(cell_in='ext:201',cell_timeout=25,inbound_vm={'CELLULAR':dict(mode='fallback',box='301',timeout=23,statuses=['NOANSWER'])})
    with self.assertRaises(ValueError):b.validate(d,d)
 def test_storage(self):
    with tempfile.TemporaryDirectory() as td:
        disk=Path(td);(disk/'chiamate').mkdir()
        now=time.struct_time((2026,12,30,14,30,0,2,364,-1))
        env={'agi_uniqueid':'1234.1','agi_callerid':'+391234567','agi_callingpres':'0'}
        with patch.multiple(r,MOUNT=disk,MIN_FREE=0),patch.object(r,'mounted',return_value=True):
            f=Path(r.path_for('income',env,'CELLULAR',now))
            self.assertEqual(f.parent,disk/'chiamate/30122026/income')
            self.assertTrue((disk/'chiamate/30122026/outcome').is_dir())
            self.assertEqual(f.name,'143000_+391234567_CELLULAR_1234.1.wav')
            f.touch();self.assertEqual(r.path_for('income',env,'CELLULAR',now),'')
            env.update(agi_callingpres='32')
            self.assertIn('_anonymous_',r.path_for('outcome',env,'123456789',now))
            with patch.object(r,'mounted',return_value=False):
                self.assertEqual(r.path_for('income',env,'CELLULAR',now),'')
            with patch.object(r,'MIN_FREE',10**20):
                self.assertEqual(r.path_for('income',env,'CELLULAR',now),'')
