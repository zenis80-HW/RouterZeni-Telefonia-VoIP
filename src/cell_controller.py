#!/usr/bin/python3
"""Single-call RM502Q-GL controller. Local Unix RPC, no network configuration."""
import fcntl, grp, json, os, re, signal, socket, socketserver, time, uuid, threading, shutil
from pathlib import Path
import cellular

RUN=Path('/var/run/telefonia-cellular')
SOCK=RUN/'control.sock'
PBX=cellular.PBX
PENDING=PBX.parent/'pending.json'
AMI_SECRET=cellular.ROOT/'ami.secret'
TOKEN=re.compile(r'9[0-9a-f]{32}')
CHANNEL=re.compile(r'(?:PJSIP|Local)/[A-Za-z0-9_.+@/;\-]{1,180}')
NUMBER=re.compile(r'\+?[0-9]{7,15}')
CALL=re.compile(r'/Call/(\d+)\s+(incoming|outgoing|unknown)\s+\(([a-z-]+)\)',re.I)

def config():
    try:return json.loads(PBX.read_text()).get('modern',{})
    except (OSError,ValueError):return {}
def mm(*args):
    return cellular.run('mmcli','--timeout=5',*args,timeout=7)
def cli(cmd):
    return cellular.run('asterisk','-rx',cmd,timeout=4)
def find_modem():
    ok,out=mm('-L')
    matches=re.findall(r'/Modem/(\d+)\s+\[Quectel\]\s+RM502Q-GL\b',out,re.I) if ok else []
    return matches[0] if len(matches)==1 else None
def calls(modem):
    ok,out=mm('-m',modem,'--voice-list-calls')
    if not ok:return None
    rows={i:(d.lower(),s.lower()) for i,d,s in CALL.findall(out)}
    if not rows and 'No calls were found' not in out:return None
    return rows
def details(i):
    ok,out=mm('-o',i,'-K')
    return cellular.parse_kv(out) if ok else {}
def alive(channel):
    if not CHANNEL.fullmatch(channel or ''):return False
    ok,out=cli('core show channel '+channel)
    if not ok:return None
    if re.search(r'(?m)^\s*Name:\s*'+re.escape(channel)+r'\s*$',out):return True
    if re.search(r'not (?:a known|found)|no such channel|not a valid channel',out,re.I):return False
    # CLI may format names differently: use concise list as a second check.
    ok,out=cli('core show channels concise')
    if not ok or 'Unable to connect' in out:return None
    return any(line.split('!',1)[0]==channel for line in out.splitlines())
def hang(channel):
    if CHANNEL.fullmatch(channel or ''):cli('channel request hangup '+channel)
def pcm_ready(modem,auto):
    if not cellular.listener(9020):return False,'Gateway audio 9020 assente'
    if not cellular.alsa_present():return False,'Scheda audio USB assente'
    if not auto:return True,'PCM configurato manualmente'
    # Never send AT to a different device following USB re-enumeration.
    ok,out=mm('-m',modem,'-K')
    if not ok or not re.search(r'\bttyUSB3\s*\(at\)',out):return False,'Porta AT ttyUSB3 non confermata'
    def at(cmd):return cellular.run('sms_tool','-d','/dev/ttyUSB3','at',cmd,timeout=5)
    ok,out=at('AT+QPCMV?')
    if ok and re.search(r'\+QPCMV:\s*1\s*,\s*2\b',out):return True,'PCM USB 16 kHz'
    at('AT+QPCMV=1,2')
    ok,out=at('AT+QPCMV?')
    return (True,'PCM USB 16 kHz') if ok and re.search(r'\+QPCMV:\s*1\s*,\s*2\b',out) else (False,'QPCMV=1,2 non confermato')
def legacy_running():
    for p in Path('/proc').glob('[0-9]*/cmdline'):
        try:
            if b'/opt/quectel-voice/call-manager.py' in p.read_bytes().split(b'\0'):return True
        except OSError:pass
    return False

def ami_action(fields):
    """Existing loopback AMI. Never return or log credentials."""
    secret=AMI_SECRET.read_text().strip()
    if not secret or any(c in secret for c in '\r\n'):raise RuntimeError('Credenziale AMI non valida')
    with socket.create_connection(('127.0.0.1',5038),timeout=4) as s:
        with s.makefile('rb') as f:
            if not f.readline(4096):raise RuntimeError('AMI assente')
            def action(fields):
                s.sendall(('\r\n'.join(k+': '+str(v) for k,v in fields.items())+'\r\n\r\n').encode())
                r={}
                while True:
                    line=f.readline(8192)
                    if not line:raise RuntimeError('AMI disconnesso')
                    if not line.strip():
                        if 'Response' in r:return r['Response']=='Success'
                        r={};continue
                    k,_,v=line.decode(errors='replace').partition(':');r[k.strip()]=v.strip()
            if not action(dict(Action='Login',Username='quectel-gateway',Secret=secret,Events='off')):raise RuntimeError('Login AMI fallito')
            return action(fields)
def ami_originate(token,caller,timeout):
    if not ami_action(dict(Action='Originate',Channel=f'Local/{token}@v42-cellular-entry/n',Context='v42-cellular-media',Exten=token,Priority=1,CallerID='Cellulare <'+caller+'>',Timeout=timeout*1000,Async='true')):raise RuntimeError('Originate AMI rifiutato')

class Controller:
    def __init__(self):
        self.s=None;self.modem=None;self.ready=False;self.reason='Avvio';self.last_probe=0;self.last_tick=0;self.ignored=set()
    def health(self):
        m=config();s=self.s
        return dict(controller=True,mode=m.get('cell_mode','data'),ready=self.ready,reason=self.reason,
                    phase=s['phase'] if s else 'idle',direction=s['direction'] if s else '',dtmf_proxy=cellular.listener(9021),dtmf_monitor=bool(shutil.which('dbus-monitor')),incoming=m.get('cell_receive',False),outgoing=m.get('cell_send',False))
    def probe(self,modem,m):
        self.last_probe=time.monotonic()
        if legacy_running():self.ready=False;self.reason='Gestore precedente in esecuzione';return False
        self.ready,self.reason=pcm_ready(modem,m.get('cell_auto_pcm',True))
        if m.get('cell_dtmf') and not cellular.listener(9021):self.ready=False;self.reason='Relay DTMF non attivo'
        return self.ready
    def clear(self,*,hang_ast=False):
        s=self.s
        if not s:return
        if hang_ast:
            for c in (s.get('channel'),s.get('media')):hang(c)
        # Recheck the selected modem and call object, never use hangup-all.
        if s.get('id') is not None and find_modem()==s['modem']:
            rows=calls(s['modem'])
            if rows is None:s['phase']='cleanup';return
            row=rows.get(s['id'])
            if row and row[1]!='terminated' and row[0]==s['direction']:
                ok,_=mm('-o',s['id'],'--hangup')
                if not ok:s['phase']='cleanup';return
                rows=calls(s['modem'])
                if rows is None or (s['id'] in rows and rows[s['id']][1]!='terminated'):s['phase']='cleanup';return
            if row and row[0]==s['direction']:mm('-m',s['modem'],'--voice-delete-call='+s['id'])
        self.s=None
    def tick(self):
        m=config();now=time.monotonic()
        if not self.s and m.get('cell_mode')!='voice':
            self.ready=False;self.reason='SIM dati / voce disabilitata';return
        modem=find_modem()
        if modem!=self.modem:self.modem=modem;self.ready=False;self.last_probe=0;self.ignored.clear()
        if modem is None:
            self.ready=False;self.reason='Modem non trovato'
            if self.s and now-self.s['created']>8:self.clear(hang_ast=self.s['phase']=='active' or self.s['direction']=='incoming')
            return
        rows=calls(modem)
        if rows is None:
            self.ready=False;self.reason='Servizio voce non interrogabile'
            if self.s and now-self.s.get('last_seen',self.s['created'])>12:
                for ch in (self.s.get('channel'),self.s.get('media')):hang(ch)
                self.s['phase']='cleanup'
            return
        self.ignored.intersection_update(rows)
        if self.s:
            s=self.s;s['last_seen']=now
            if s['modem']!=modem:self.clear(hang_ast=True);return
            if s['phase']=='cleanup':self.clear(hang_ast=True);return
            row=rows.get(s['id'])
            if row is None or row[1]=='terminated':
                self.clear(hang_ast=s['phase']=='active' or s['direction']=='incoming');return
            ch=s.get('media') or s.get('channel')
            if ch and alive(ch) is False:
                self.clear();return
            if s['phase']!='active' and now>s['deadline']:
                self.clear(hang_ast=s['direction']=='incoming');return
            if s['direction']=='outgoing' and row[1]=='active':s['phase']='active'
            return
        if PENDING.exists():return
        if not self.ready or now-self.last_probe>60:
            # Do not change PCM during an unrelated call; ringing-in is not connected.
            if not any(st not in ('terminated','ringing-in') for _,st in rows.values()):self.probe(modem,m)
        if not m.get('cell_receive',False) or not self.ready or not cellular.gateway_idle():return
        if legacy_running():self.ready=False;self.reason='Gestore precedente in esecuzione';return
        if any(st not in ('terminated','ringing-in') for _,st in rows.values()):return
        for i,(direction,state) in rows.items():
            if direction!='incoming' or state!='ringing-in' or i in self.ignored:continue
            self.ignored.add(i)
            if m.get('cell_in','reject')=='reject':mm('-o',i,'--hangup');return
            info=details(i);caller=info.get('call.properties.number','')
            if not re.fullmatch(r'\+?[0-9]{1,15}',caller):caller=''
            token='9'+uuid.uuid4().hex;timeout=m.get('cell_timeout',45)
            self.s=dict(token=token,uuid=str(uuid.UUID(token[1:])),id=i,modem=modem,direction='incoming',caller=caller,phase='ringing',created=now,deadline=now+timeout+5)
            try:ami_originate(token,caller,timeout)
            except Exception:
                self.reason='Originate AMI non riuscito';self.clear(hang_ast=True)
            return
    def dispatch(self,r):
        op=r.get('op');token=r.get('token','');channel=r.get('channel','')
        if op=='status':return self.health()
        if not isinstance(token,str) or not TOKEN.fullmatch(token):return {'result':'NOANSWER'}
        if op=='start':
            m=config()
            if self.s or PENDING.exists() or m.get('cell_mode')!='voice' or not m.get('cell_send',False):return {'result':'CHANUNAVAIL'}
            number=r.get('number','')
            if not isinstance(number,str) or not NUMBER.fullmatch(number) or not CHANNEL.fullmatch(channel) or alive(channel) is not True:return {'result':'CHANUNAVAIL'}
            modem=find_modem();rows=calls(modem) if modem is not None else None
            if rows is None or any(st!='terminated' for _,st in rows.values()):return {'result':'CHANUNAVAIL'}
            if modem!=self.modem:self.modem=modem;self.ready=False
            if legacy_running():return {'result':'CHANUNAVAIL'}
            if not self.ready or time.monotonic()-self.last_probe>60:
                if not self.probe(modem,m):return {'result':'CHANUNAVAIL'}
            if not cellular.listener(9020) or not cellular.gateway_idle() or (m.get('cell_dtmf') and not cellular.listener(9021)):return {'result':'CHANUNAVAIL'}
            ok,out=mm('-m',modem,'--voice-create-call=number='+number)
            match=re.search(r'/Call/(\d+)\b',out)
            if not ok or not match:return {'result':'CHANUNAVAIL'}
            now=time.monotonic()
            self.s=dict(token=token,uuid=str(uuid.UUID(token[1:])),id=match[1],modem=modem,direction='outgoing',channel=channel,phase='dialing',created=now,deadline=now+m.get('cell_timeout',45))
            ok,_=mm('-o',match[1],'--start')
            if not ok:self.clear();return {'result':'NOANSWER'}
            return {'result':'WAIT'}
        s=self.s
        if not s or s['token']!=token:return {'result':'NOANSWER'}
        if op=='finish':self.clear();return {'result':'OK'}
        if op=='media-open':
            if s['phase']!='active' or s.get('relay_open') or not config().get('cell_dtmf'):return {'result':'NOANSWER'}
            s['relay_open']=True;return {'result':'OK','id':s['id']}
        if op in ('tx-dtmf','rx-dtmf'):
            digit=r.get('digit','')
            if not s.get('relay_open') or s['phase']!='active' or not isinstance(digit,str) or not re.fullmatch(r'[0-9A-D*#]',digit):return {'result':'NOANSWER'}
            if op=='tx-dtmf':ok,_=mm('-o',s['id'],'--send-dtmf='+digit)
            else:
                target=s.get('channel','')
                if not CHANNEL.fullmatch(target):return {'result':'NOANSWER'}
                try:ok=ami_action(dict(Action='PlayDTMF',Channel=target,Digit=digit,Duration=100,Receive='yes' if s['direction']=='incoming' else 'no'))
                except Exception:ok=False
            return {'result':'OK' if ok else 'NOANSWER'}
        if op=='poll':
            if s['direction']!='outgoing' or s.get('channel')!=channel:return {'result':'NOANSWER'}
            return {'result':'ACTIVE' if s['phase']=='active' else 'WAIT' if s['phase']=='dialing' else 'NOANSWER','uuid':s['uuid']}
        if not CHANNEL.fullmatch(channel) or s['direction']!='incoming':return {'result':'NOANSWER'}
        if op=='entry' and s['phase']=='ringing' and not s.get('channel'):
            s['channel']=channel;return {'result':'OK','caller':s['caller']}
        if op=='accept' and s['phase']=='ringing' and s.get('channel'):
            s['media']=channel
            if not cellular.listener(9020):self.clear();return {'result':'NOANSWER'}
            ok,_=mm('-o',s['id'],'--accept')
            if not ok:self.clear();return {'result':'NOANSWER'}
            s['phase']='active';return {'result':'ACTIVE','uuid':s['uuid']}
        return {'result':'NOANSWER'}

class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        self.connection.settimeout(2)
        try:
            raw=self.rfile.readline(4097)
            if len(raw)>4096:return
            r=json.loads(raw)
            if not isinstance(r,dict):return
            result=self.server.controller.dispatch(r)
            self.wfile.write((json.dumps(result)+'\n').encode())
        except Exception:
            try:self.wfile.write(b'{"result":"NOANSWER"}\n')
            except OSError:pass

def main():
    RUN.mkdir(mode=0o750,exist_ok=True)
    os.chown(RUN,0,grp.getgrnam('asterisk').gr_gid);os.chmod(RUN,0o750)
    with (RUN/'lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        SOCK.unlink(missing_ok=True)
        c=Controller()
        with socketserver.UnixStreamServer(str(SOCK),Handler) as server:
            server.controller=c;server.timeout=.3
            os.chown(SOCK,0,grp.getgrnam('asterisk').gr_gid);os.chmod(SOCK,0o660)
            def stop(*_):raise SystemExit
            signal.signal(signal.SIGTERM,stop);signal.signal(signal.SIGINT,stop)
            from cell_media import serve
            media=serve()
            try:
                while True:
                    server.handle_request()
                    now=time.monotonic()
                    if now-c.last_tick>=1:
                        c.last_tick=now
                        try:c.tick()
                        except Exception:c.ready=False;c.reason='Errore controller'
            finally:
                c.clear(hang_ast=True)
                if media:media.shutdown();media.server_close()
                SOCK.unlink(missing_ok=True)
if __name__=='__main__':main()
