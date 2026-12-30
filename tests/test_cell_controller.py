import sys,unittest,uuid,time
from pathlib import Path
from unittest.mock import patch,Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src'))
import cell_controller as cc,cellular,modern,backend
from test_pbx import fixture

class Cell(unittest.TestCase):
 def setUp(self):
    self.m={**modern.defaults(),'cell_mode':'voice','cell_send':True,'cell_receive':True,'cell_in':'ext:201'}
    self.rows={};self.commands=[];self.token='9'+uuid.uuid4().hex;self.channel='PJSIP/201-00000001'
    self.c=cc.Controller()
    self.patches=[patch.object(cc,'config',return_value=self.m),patch.object(cc,'find_modem',return_value='0'),patch.object(cc,'calls',side_effect=lambda m:dict(self.rows)),patch.object(cc,'alive',return_value=True),patch.object(cc,'pcm_ready',return_value=(True,'PCM')),patch.object(cc,'legacy_running',return_value=False),patch.object(cc,'mm',side_effect=self.mm),patch.object(cc,'hang'),patch.object(cc,'ami_originate'),patch.object(cc,'details',return_value={'call.properties.number':'+390123456789'}),patch.object(cc,'PENDING',Mock(exists=Mock(return_value=False))),patch.object(cellular,'listener',return_value=True),patch.object(cellular,'gateway_idle',return_value=True)]
    for p in self.patches:p.start();self.addCleanup(p.stop)
 def mm(self,*args):
    self.commands.append(args)
    if any(x.startswith('--voice-create-call') for x in args):
        self.rows['5']=('outgoing','unknown');return True,'Successfully created new call: /org/freedesktop/ModemManager1/Call/5'
    if '--start' in args:self.rows['5']=('outgoing','ringing-out')
    if '--accept' in args:self.rows[args[1]]=('incoming','active')
    if '--hangup' in args:self.rows[args[1]]=(self.rows[args[1]][0],'terminated')
    if any(x.startswith('--voice-delete-call=') for x in args):self.rows.pop(args[-1].split('=')[-1],None)
    return True,''
 def request(self,op,**kw):
    return self.c.dispatch(dict(op=op,token=self.token,channel=self.channel,**kw))
 def test_outgoing_answer_hangup(self):
    self.assertEqual(self.request('start',number='+390123456789')['result'],'WAIT')
    self.assertEqual(self.request('poll')['result'],'WAIT')
    self.rows['5']=('outgoing','active');self.c.tick()
    r=self.request('poll');self.assertEqual(r['result'],'ACTIVE');self.assertEqual(uuid.UUID(r['uuid']).hex,self.token[1:])
    self.assertEqual(self.request('finish')['result'],'OK');self.assertFalse(self.rows);self.assertIsNone(self.c.s)
 def test_remote_hangup(self):
    self.request('start',number='0123456789');self.rows['5']=('outgoing','active');self.c.tick()
    self.rows['5']=('outgoing','terminated');self.c.tick()
    cc.hang.assert_any_call(self.channel);self.assertIsNone(self.c.s)
 def test_incoming_delayed_accept(self):
    self.rows['3']=('incoming','ringing-in');self.c.tick()
    self.assertEqual(self.c.s['phase'],'ringing');cc.ami_originate.assert_called_once()
    self.assertNotIn(('-o','3','--accept'),self.commands)
    self.token=self.c.s['token'];self.channel='Local/'+self.token+'@v42-cellular-entry-00000001;2'
    self.assertEqual(self.request('entry')['caller'],'+390123456789')
    self.channel='Local/'+self.token+'@v42-cellular-entry-00000001;1'
    self.assertEqual(self.request('accept')['result'],'ACTIVE')
    self.assertIn(('-o','3','--accept'),self.commands);self.request('finish');self.assertIsNone(self.c.s)
 def test_busy_or_data_no_dial(self):
    self.rows['3']=('incoming','ringing-in')
    self.assertEqual(self.request('start',number='0123456789')['result'],'CHANUNAVAIL')
    self.rows.clear();self.m['cell_mode']='data';self.c.tick()
    self.assertEqual(self.request('start',number='0123456789')['result'],'CHANUNAVAIL')
    self.assertEqual(self.commands,[])
 def test_invalid_number_no_dial(self):
    for n in ('112','123;hangup','+abc'):
        self.assertEqual(self.request('start',number=n)['result'],'CHANUNAVAIL')
    self.assertEqual(self.commands,[])
 def test_legacy_blocks(self):
    cc.legacy_running.return_value=True
    self.assertEqual(self.request('start',number='0123456789')['result'],'CHANUNAVAIL')
    self.assertEqual(self.commands,[])
 def test_dtmf_authorized(self):
    self.m['cell_dtmf']=True
    self.request('start',number='0123456789');self.rows['5']=('outgoing','active');self.c.tick()
    self.assertEqual(self.request('tx-dtmf',digit='1')['result'],'NOANSWER')
    self.assertEqual(self.request('media-open')['result'],'OK')
    self.assertEqual(self.request('media-open')['result'],'NOANSWER')
    self.assertEqual(self.request('tx-dtmf',digit='1')['result'],'OK')
    self.assertIn(('-o','5','--send-dtmf=1'),self.commands)
 def test_voice_dialplan(self):
    d=fixture();d['modern']=self.m;v=backend.validate(d,d);_,q,_=backend.build(v)
    self.assertIn('AGI(/opt/quectel-voice/voip/cell_agi.py,out,${ARG1})',q)
    self.assertIn('AudioSocket/127.0.0.1:9020/${CELL_UUID}/c(slin16)',q)
    self.assertIn('Set(DIALSTATUS=ANSWER)',q);self.assertIn('[v42-cellular-media]',q)
    self.assertIn('Goto(v3-ring,201,1)',q.split('[v4-cellular-in]')[1])
    d['modern']['cell_dtmf']=True;_,q,_=backend.build(backend.validate(d,d));self.assertIn('AudioSocket/127.0.0.1:9021/',q)
if __name__=='__main__':unittest.main()
