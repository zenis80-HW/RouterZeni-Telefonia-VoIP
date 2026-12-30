import os,sys,unittest,copy
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src'))
import backend as b,modern,cellular
def fixture():
    d=b.defaults()
    d['ext']={n:dict(name='Interno '+n,username=n,password='ExampleOnly'+n,codecs='g722',maxcontacts=1) for n in ('201','202','203')}
    d['group']=['201','202','203']
    d['trunks']={'sip1':dict(name='Provider demo',host='sip.example.invalid',port=5060,user='123456',auth='123456',password='ExampleOnly789',registration=True,format='raw',ips='',did='',accept_s=False,target='reject')}
    d['default']=['CELLULAR','sip1']
    return d
class PBX(unittest.TestCase):
 def test_cellular(self):
    d=fixture();v=b.validate(d,d);p,q,_=b.build(v)
    self.assertNotIn('[CELLULAR]',p);self.assertIn('Gosub(v4-cellular-out,s,1(${EXTEN}))',q)
    self.assertIn('Set(DIALSTATUS=CHANUNAVAIL)',q);self.assertIn('Dial(PJSIP/${V3NUM}@sip1,45,T)',q)
    self.assertIn('next0',q);self.assertIn('[v4-cellular-in]',q)
    d['default']=['sip1','CELLULAR'];v=b.validate(d,d);_,q,_=b.build(v)
    self.assertLess(q.index('Dial(PJSIP/${V3NUM}@sip1'),q.index('Gosub(v4-cellular-out'))
 def test_services(self):
    d=fixture();m=d['modern'];m['ringgroups']['620']=dict(name='Gruppo',members=['201','202'],strategy='parallel',timeout=20,fallback='reject')
    m['queues']['621']=dict(name='Coda',members=['201'],strategy='rrmemory',timeout=60,fallback='ring:620')
    m['schedules']['622']=dict(name='Orario',days=['mon','tue'],start='08:00',end='18:00',open='queue:621',closed='reject')
    m['conferences']['623']=dict(name='Conferenza',pin='123456')
    m['shortcuts']['624']=dict(name='Numero breve',target='time:622')
    m['forward']['203']=dict(mode='always',target='ext:201')
    m['cell_in']='time:622';m['pickup']=True;m['record_external']=True;m['restricted']=['203']
    v=b.validate(d,d);p,q,_=b.build(v);self.assertIn('Queue(qv4-621,tr,,,60)',q)
    self.assertIn('GotoIfTime(08:00-18:00,mon,*,*?open)',q);self.assertIn('ConfBridge(623)',q)
    self.assertIn('exten => *8,1,Pickup()',q);self.assertIn('call_group=1',p);self.assertIn('context=v4-restricted',p);self.assertNotIn('_XXXXXXX',q.split('[v4-restricted]')[1].split('[v4-cellular-out]')[0])
    self.assertIn('exten => 203,1,Goto(v3-ring,201,1)',q)
    self.assertIn('MixMonitor(${V4_RECORD},B(15))',q);self.assertIn('member => PJSIP/201',modern.queues(v))
    self.assertNotIn('pin',b.public(v)['modern']['conferences']['623'])
    self.assertNotIn('password',b.public(v)['trunks']['sip1'])
    m['schedules']['622']['open']='time:622'
    with self.assertRaises(ValueError):b.validate(d,d)
 def test_invalid(self):
    d=fixture();d['default']=['CELLULAR','CELLULAR']
    with self.assertRaises(ValueError):b.validate(d,d)
    d=fixture();d['modern']['ringgroups']['201']=dict(name='Errore',members=['201'],strategy='parallel',timeout=20,fallback='reject')
    with self.assertRaises(ValueError):b.validate(d,d)
    d=fixture();d['modern']['forward']={'201':dict(mode='always',target='ext:202'),'202':dict(mode='always',target='ext:201')}
    with self.assertRaises(ValueError):b.validate(d,d)
 def test_multiple_dids_parking(self):
    d=fixture()
    d['trunks']['sip1']['ips']='192.0.2.10'
    d['trunks']['sip1']['dids']=[dict(did='0123456789',target='ext:201'),dict(did='0123456790',target='group')]
    d['modern']['parking']=True
    v=b.validate(d,d);p,q,_=b.build(v)
    self.assertIn('context=v3-in-sip1',p)
    self.assertIn('exten => 0123456789,1,Goto(v4-screen-sip1-0,s,1)',q)
    self.assertIn('exten => 0123456790,1,Goto(v4-screen-sip1-1,s,1)',q)
    self.assertIn('include => v4-parking',q)
    self.assertIn('parkpos=701-709',modern.parking(v))
    d['modern']['shortcuts']['700']=dict(name='Conflitto',target='group')
    with self.assertRaises(ValueError):b.validate(d,d)
 def test_template(self):
    t='''[global]
type=global
[telefono-base](!)
type=endpoint
context=interni
[aor-base](!)
type=aor
max_contacts=1
[201](telefono-base)
auth=auth-201
aors=201
[auth-201]
type=auth
username=201
password=example-not-real
[201](aor-base)
#include "custom.conf"
'''
    rows=b.effective_sections(t);x,refs=b.export_ext(rows,'201')
    self.assertEqual(x['username'],'201')
    c=b.clean_pjsip(t,refs);self.assertNotIn('[201]',c);self.assertIn('[telefono-base]',c);self.assertIn('custom.conf',c)
 def test_config_compat(self):
    d=fixture();del d['modern']
    self.assertIn('modern',b.public(d))
    self.assertIn('modern',b.validate(d,d))
if __name__=='__main__':unittest.main()
