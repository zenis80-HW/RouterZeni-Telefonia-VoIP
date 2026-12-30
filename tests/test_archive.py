import os,sys,time,tempfile,datetime,unittest,base64
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src'))
import archive as a,record_guard as rg,backend as b
class Archive(unittest.TestCase):
 def setUp(self):
    self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
    self.disk=Path(self.tmp.name);self.root=self.disk/'chiamate';self.root.mkdir()
    self.day=(datetime.date.today()-datetime.timedelta(days=45)).strftime('%d%m%Y')
    self.dir=self.root/self.day/'outcome';self.dir.mkdir(parents=True)
    (self.dir.parent/'income').mkdir()
    self.name='123000_201_+391234567_1234.1.wav'
    self.file=self.dir/self.name;self.content=b'RIFF'+b'Z'*90000;self.file.write_bytes(self.content)
    old=time.time()-45*86400;os.utime(self.file,(old,old))
    self.p=patch.multiple(rg,MOUNT=self.disk,mounted=lambda:True);self.p.start();self.addCleanup(self.p.stop)
 def test_list_read_chunks(self):
    r=a.search({'query':'1234567','direction':'outcome'})
    self.assertEqual(r['total'],1)
    x=r['items'][0];self.assertTrue(x['ready']);self.assertEqual(x['caller'],'201')
    off=0;buf=b''
    while off<x['bytes']:
        chunk=a.read(dict(x,offset=off));buf+=base64.b64decode(chunk['data']);off=chunk['next']
    self.assertEqual(buf,self.content)
    self.assertEqual(a.search({'direction':'income'})['total'],0)
 def test_trunk_search_and_cleanup(self):
    side=Path(str(self.file)+'.trunk');side.write_text('CELLULAR\n')
    self.assertEqual(a.search({'query':'CELLULAR'})['items'][0]['trunk'],'CELLULAR')
    self.assertEqual(a.retention(30,True)['deleted'],1)
    self.assertFalse(side.exists())
 def test_reject_traversal_and_changed_file(self):
    x=a.search({})['items'][0]
    for v in ('../../etc/passwd','x.wav'):
        with self.assertRaises(ValueError):a.read(dict(x,name=v,offset=0))
    with self.assertRaises(ValueError):a.read(dict(x,day='../../etc',offset=0))
    self.file.write_bytes(b'changed')
    with self.assertRaises(ValueError):a.read(dict(x,offset=0))
 def test_no_symlinks_or_hardlinks(self):
    (self.dir/'123001_201_555_1234.2.wav').symlink_to('/etc/passwd')
    self.assertEqual(a.search({})['total'],1)
    os.link(self.file,self.dir/'123002_201_555_1234.3.wav')
    self.assertEqual(a.search({})['total'],0)
 def test_retention_preview(self):
    self.assertEqual(a.retention(0,True)['deleted'],0)
    self.assertEqual(a.retention(30)['count'],1);self.assertTrue(self.file.exists())
    self.assertEqual(a.retention(30,True)['deleted'],1);self.assertFalse(self.file.exists())
    self.assertTrue(self.dir.exists())
 def test_disk_unmounted(self):
    with patch.object(rg,'mounted',return_value=False):
        with self.assertRaises(ValueError):a.search({})
 def test_module_not_running(self):
    with patch.object(b,'cli',return_value=(True,'app_mixmonitor.so   Mixed Audio   0 Not Running core')):
        with self.assertRaises(ValueError):b.needmodule('app_mixmonitor')
    with patch.object(b,'cli',return_value=(True,'app_mixmonitor.so   Mixed Audio   0 Running core')):
        b.needmodule('app_mixmonitor')
 def test_policy_validation(self):
    self.assertEqual(a.validate_policy(dict(users='[]',retention_days=0))['retention_days'],0)
    for x in (-1,3660,1.5):
        with self.assertRaises(ValueError):a.validate_policy(dict(users='[]',retention_days=x))
    with self.assertRaises(ValueError):a.validate_policy(dict(users='["root"]',retention_days=0))
