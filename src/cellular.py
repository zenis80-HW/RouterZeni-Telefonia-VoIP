#!/usr/bin/python3
import json,os,re,sys,time,tempfile,subprocess,socket
from pathlib import Path
BASE=Path('/opt/quectel-voice/voip')
STATE=BASE/'private'/'cellular.json'
PBX=BASE/'private'/'active.json'
ROOT=BASE.parent
DEFAULT={'mode':'data','inbound':'reject','outbound':'disabled','timeout':45}
def read(p,default):
    try:return json.loads(p.read_text())
    except FileNotFoundError:return default
def run(*a,timeout=4):
    try:
        p=subprocess.run(a,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,errors='replace',timeout=timeout)
        return p.returncode==0,p.stdout[:20000]
    except (OSError,subprocess.TimeoutExpired):return False,''
def listener(port):
    try:
        for l in Path('/proc/net/tcp').read_text().splitlines()[1:]:
            p=l.split()
            if len(p)>3 and p[1]=='0100007F:%04X'%port and p[3]=='0A':return True
    except OSError:pass
    return False
def parse_kv(s):
    out={}
    for l in s.splitlines():
        k,sep,v=l.partition(':')
        if sep:out[k.strip()]=v.strip()
    return out
def field(kv,*keys):
    for k in keys:
        v=kv.get(k,'')
        if v and v not in ('--','unknown'):return v
    return ''
def gateway_idle():
    try:
        # The existing gateway accepts one audio connection at a time.
        for line in Path('/proc/net/tcp').read_text().splitlines()[1:]:
            p=line.split()
            if len(p)>3 and p[1]=='0100007F:233C' and p[3]=='01':return False
        return True
    except OSError:return False
def alsa_present():
    try:return 'RM502QGL' in Path('/proc/asound/cards').read_text()
    except OSError:return False
def controller_status():
    try:
        with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
            s.settimeout(2);s.connect('/var/run/telefonia-cellular/control.sock')
            s.sendall(b'{"op":"status"}\n')
            with s.makefile('rb') as f:return json.loads(f.readline(4096))
    except (OSError,ValueError):return {}
def ims_probe(port,modem):
    """Read-only QMI proxy; cache failure as well as success for one minute."""
    if not re.fullmatch(r'cdc-wdm[0-9]+',port or ''):return 'Non esposto da ModemManager'
    cache=PBX.parent/'ims-monitor.json'
    now=time.time()
    try:
        c=read(cache,{})
        if c.get('port')==port and c.get('modem')==modem and 0<=now-c.get('time',0)<60:return c['value']
    except (OSError,ValueError,TypeError,KeyError):pass
    ok,out=run('qmicli','-d','/dev/'+port,'-p','--imsa-get-ims-registration-status',timeout=2.5)
    value='Non verificabile (QMI)'
    if ok:
        m=re.search(r"(?im)^\s*(?:IMS )?registration(?: status| state)?\s*:\s*[\x27\"]?([a-z-]+)",out)
        if m:
            value={'registered':'Registrato IMS','not-registered':'Non registrato IMS','registering':'Registrazione IMS in corso','limited-registered':'Registrazione IMS limitata'}.get(m[1].lower(),'Stato IMS non interpretabile')
    try:
        fd,tmp=tempfile.mkstemp(prefix='.ims-',dir=cache.parent)
        with os.fdopen(fd,'w') as f:json.dump(dict(port=port,modem=modem,time=now,value=value),f)
        os.replace(tmp,cache)
    except OSError:pass
    return value
def status():
    s={'modem':False,'model':'RM502Q-GL','mode':'data','voice_available':False,'ims':'Non verificato','signal':None,'operator':'','technology':'','registration':'','modem_state':'','calls':None,
       'alsa':False,'audio_gateway':listener(9020),'ami':listener(5038),'call_manager':(ROOT/'call-manager.py').is_file(),'test_audio':False,'timestamp':int(time.time())}
    port='';m=None
    ok,txt=run('mmcli','-L')
    matches=re.findall(r'/Modem/(\d+)\s+\[Quectel\]\s+RM502Q-GL\b',txt,re.I) if ok else []
    if len(matches)==1:
        m=matches[0]
        ok,txt=run('mmcli','-m',m,'-K')
        if ok:
            kv=parse_kv(txt)
            s['modem']=True;s['index']=m;port=field(kv,'modem.generic.primary-port')
            s['operator']=field(kv,'modem.3gpp.operator-name')
            s['registration']=field(kv,'modem.3gpp.registration-state')
            s['modem_state']=field(kv,'modem.generic.state')
            ims=field(kv,'modem.3gpp.ims-registration-state','modem.3gpp.ims-registration-status')
            if ims:s['ims']=ims
            s['packet_service']=field(kv,'modem.3gpp.packet-service-state')
            s['operator_code']=field(kv,'modem.3gpp.operator-code')
            s['technology']=', '.join(v for k,v in sorted(kv.items()) if re.fullmatch(r'modem\.generic\.access-technologies\.value\[\d+\]',k) and v not in ('--','unknown')) or field(kv,'modem.generic.access-technologies')
            v=field(kv,'modem.generic.signal-quality.value')
            if re.fullmatch(r'\d{1,3}',v) and 0<=int(v)<=100:s['signal']=int(v)
        ok,txt=run('mmcli','-m',m,'--voice-list-calls')
        if ok:
            ids=set(re.findall(r'/Call/(\d+)\s+\w+\s+\((?!terminated\b)[a-z-]+\)',txt))
            if ids or '/Call/' in txt or 'No calls were found' in txt:s['calls']=len(ids)
    if s['modem'] and s['calls']==0 and s['ims']=='Non verificato':s['ims']=ims_probe(port,m)
    s['alsa']=alsa_present();s['audio_in_use']=not gateway_idle()
    ok,txt=run('asterisk','-rx','dialplan show 602@interni')
    s['test_audio']=bool(ok and 'AudioSocket/127.0.0.1:9020' in txt)
    m=read(PBX,{}).get('modern',{});c=controller_status()
    s.update(c)
    s['mode']=m.get('cell_mode','data')
    s['incoming']=m.get('cell_receive',False)
    s['outgoing']=m.get('cell_send',False)
    s['voice_available']=bool(s['mode']=='voice' and s.get('ready') and s.get('modem') and s.get('alsa') and s.get('audio_gateway'))
    return s
