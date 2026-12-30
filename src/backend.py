#!/usr/bin/python3
import os,sys,json,re,time,subprocess,tempfile,fcntl,grp,hashlib,ipaddress,csv,io
from pathlib import Path
import modern, cellular, archive
BASE=Path('/opt/quectel-voice/voip')
PR=BASE/'private'; RT=BASE/'runtime'; AST=Path('/etc/asterisk')
STATE=PR/'active.json'; META=PR/'migration.json'; JOB=PR/'job.json'; PENDING=PR/'pending.json'
OLD1=Path('/opt/quectel-voice/luci'); OLD2=Path('/opt/quectel-voice/advanced')
GID=None
def gid():
    global GID
    if GID is None:GID=grp.getgrnam('asterisk').gr_gid
    return GID
def die(s):raise ValueError(s)
def atom(p,data,mode=0o600,uid=0,g=0):
    if isinstance(data,str):data=data.encode()
    fd,tmp=tempfile.mkstemp(prefix='.'+p.name+'.',dir=p.parent)
    try:
        with os.fdopen(fd,'wb') as f:
            os.fchmod(f.fileno(),mode);os.fchown(f.fileno(),uid,g);f.write(data);f.flush();os.fsync(f.fileno())
        os.replace(tmp,p)
    finally:
        if os.path.exists(tmp):os.unlink(tmp)
def put(p,d,shared=False):atom(p,json.dumps(d,ensure_ascii=False)+'\n',0o640 if shared else 0o600,0,gid() if shared else 0)
def get(p,d=None):return json.loads(p.read_text()) if p.exists() else d
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest() if p.exists() else None
def defaults():
    return dict(ext={},boxes={},ivrs={},trunks={},routes=[],default=[],group=['201','202','203'],group_box='',admin_pin='',blacklist='',whitelist='',anonymous=False,feed_enabled=False,feed_key='',feed_mode='flag',score=8,directory='',modern=modern.defaults())
def clean(v,n=200):
    if not isinstance(v,str) or len(v)>n:die('Campo testo non valido')
    return v.strip()
def token(v): 
    if not re.fullmatch(r'[A-Za-z0-9_-]{1,28}',v):die('Identificatore non valido')
    return v
def name(v):
    v=clean(v,50)
    if not re.fullmatch(r"[A-Za-z0-9À-ÿ ._'-]{1,50}",v):die('Nome non valido')
    return v
def numid(v):
    if not re.fullmatch(r'[1-9][0-9]{2,5}',v):die('Interno/casella: 3–6 cifre')
    return v
def boolean(v):
    if type(v) is not bool:die('Opzione non valida')
    return v
def choice(v,s):
    if v not in s:die('Destinazione oppure opzione non valida: correggere i riferimenti')
    return v
def integer(v,a,b):
    if type(v) is not int or not a<=v<=b:die('Valore numerico fuori intervallo')
    return v
def secret(v,old,kind):
    v=clean(v,160) or old
    # Keep imported passwords intact; newly entered secrets cannot inject config.
    if v:
        pat=r'[0-9]{6,12}' if kind=='pin' else r'[A-Za-z0-9!@$%^&*()_+=.,:/?~|-]{8,160}'
        if v!=old and not re.fullmatch(pat,v):die('PIN 6–12 cifre; password SIP 8–160 caratteri supportati')
        if any(c in v for c in '\r\n;#'):die('Credenziale non compatibile con file Asterisk')
    return v
def host(v):
    v=clean(v,253)
    if not re.fullmatch(r'[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?',v) or '..' in v:die('Registrar: nome DNS o IPv4')
    return v
def account(v):
    v=clean(v,80)
    if not re.fullmatch(r'[A-Za-z0-9_.+%-]{1,80}',v):die('Account SIP non valido')
    return v
def normalize(v):
    v=re.sub(r'[\s().-]','',v or '')
    if v.startswith('00'):v='+'+v[2:]
    if not v.startswith('+') and re.fullmatch(r'[0-9]{6,13}',v):v='+39'+v
    return v if re.fullmatch(r'\+[1-9][0-9]{6,14}',v) else None
def numbers(v):
    out=set()
    for line in clean(v,50000).splitlines():
        x=line.split('#',1)[0].strip()
        if not x:continue
        n=normalize(x)
        if not n:die('Numero blacklist/whitelist non valido')
        out.add(n)
    if len(out)>2000:die('Massimo 2000 numeri per lista')
    return sorted(out)
def iplist(v):
    out=[]
    for x in re.split(r'[\s,;]+',clean(v,1000)):
        if not x:continue
        try: ip=ipaddress.IPv4Address(x)
        except ValueError:die('Specificare IPv4 pubblici esatti del provider')
        if ip.is_unspecified or ip.is_multicast or ip.is_loopback:die('IP provider non valido')
        out.append(str(ip))
    if len(set(out))>16:die('Massimo 16 IP per trunk')
    return sorted(set(out))
def public(d):
    x=json.loads(json.dumps(d))
    if not x: return x
    x['modern']={**modern.defaults(),**x.get('modern',{})}
    for row in x['trunks'].values():row.setdefault('accept_unlisted',False)
    for row in x['modern']['conferences'].values():row['pin_set']=bool(row.pop('pin',''))
    for group,key in [('ext','password'),('boxes','pin'),('trunks','password')]:
        for row in x[group].values():row[key+'_set']=bool(row.pop(key,''))
    for k in ('admin_pin','feed_key'):x[k+'_set']=bool(x.pop(k,''))
    return x
def section_list(text):
    chunks=re.split(r'(?m)(?=^\s*\[[^\]\n]+\][^\n]*$)',text)
    out=[]
    for chunk in chunks:
        m=re.match(r'\s*\[([^\]\n]+)\]([^\n]*)\n?',chunk)
        if not m:out.append((None,{},chunk));continue
        data={}
        for line in chunk[m.end():].splitlines():
            kv=re.match(r'^\s*([A-Za-z0-9_]+)\s*=\s*(.*?)\s*$',line)
            if kv:data[kv[1]]=kv[2].split(';',1)[0].strip()
        out.append((m.group(1),data,chunk))
    return out
def effective_sections(text):
    rows=section_list(text)
    ts={}
    for n,r,c in rows:
        if n in ('telefono-base','aor-base') and re.match(r'^\s*\[[^\]\n]+\][ \t]*\([ \t]*![ \t]*\)',c):ts[n]=r
    out=[]
    for n,r,c in rows:
        m=re.match(r'^\s*\[[^\]\n]+\][ \t]*\([ \t]*(telefono-base|aor-base)[ \t]*\)',c)
        if m and m[1] in ts:r={**ts[m[1]],**r}
        out.append((n,r,c))
    return out
def find_sec(sections,n,t):
    matches=[d for k,d,_ in sections if k==n and d.get('type')==t]
    if len(matches)!=1:die('Import PJSIP ambiguo: '+str(n)+' ('+t+')')
    return matches[0]
def export_ext(sections,n):
    e=find_sec(sections,n,'endpoint'); au=e.get('auth','');ao=e.get('aors','')
    a=find_sec(sections,au,'auth');r=find_sec(sections,ao,'aor')
    if a.get('auth_type','userpass')!='userpass' or not a.get('password'):die('Autenticazione interno non importabile: '+n)
    cid=e.get('callerid','Interno '+n).split('<')[0].strip().strip('"') or 'Interno '+n
    try:cid=name(cid)
    except ValueError:cid='Interno '+n
    row=dict(name=cid,username=a.get('username',n),password=a['password'],codecs='g722' if 'g722' in e.get('allow','') else 'g711',maxcontacts=int(r.get('max_contacts','1')))
    return row,[(n,'endpoint'),(au,'auth'),(ao,'aor')]
def migrate():
    if STATE.exists():return
    p=AST/'pjsip.conf'; main=p.read_text(); secs=effective_sections(main);d=defaults(); owned=[]
    for n,e,_ in secs:
        if n and re.fullmatch(r'[1-9][0-9]{2,5}',n) and e.get('type')=='endpoint' and e.get('context')=='interni':
            row,refs=export_ext(secs,n)
            for ref in refs[1:]:
                # Reject shared auth/AOR instead of deleting somebody else's object.
                field='auth' if ref[1]=='auth' else 'aors'
                if sum(1 for _,q,_ in secs if q.get('type')=='endpoint' and ref[0] in q.get(field,'').split(','))>1:die('Auth/AOR condiviso: migrazione manuale richiesta')
            d['ext'][n]=row;owned.extend(refs)
    # From v1 import applied data rather than unsaved drafts.
    old1=get(OLD1/'applied.json',None)
    if old1 and isinstance(old1.get('state'),dict):
        src=old1['state']
    else:
        src={}
        f=AST/'quectel-voice-pjsip.conf'
        if f.exists():
            ss=section_list(f.read_text())
            for s in ('1','2'):
                n='qv-sip'+s
                if not any(k==n and q.get('type')=='endpoint' for k,q,_ in ss):continue
                e=find_sec(ss,n,'endpoint');a=find_sec(ss,e['outbound_auth'],'auth');ao=find_sec(ss,e['aors'],'aor')
                addr=ao['contact'].removeprefix('sip:');hh,_,pp=addr.partition(':')
                src[s]=dict(enabled=True,host=hh,port=int(pp or '5060'),user=e.get('from_user',a['username']),auth=a['username'],password=a['password'],registration=any(k==n+'-reg' for k,q,_ in ss),format='raw')
    for s,x in src.items():
        if x.get('enabled'):
            n='qv-sip'+s
            d['trunks'][n]=dict(name='Provider '+s+' '+x['host'],host=x['host'],port=x['port'],user=x['user'],auth=x.get('auth') or x['user'],password=x['password'],registration=x['registration'],format=x['format'],ips='',did='',accept_s=False,target='reject')
    d['default']=list(d['trunks'])[:1] # do not silently enable paid failover
    old2=get(OLD2/'private'/'applied.json',None)
    if old2:
        for n,x in old2.get('extensions',{}).items():
            if x.get('enabled'):d['ext'][n]=dict(name=x['name'],username=n,password=x['password'],codecs='g722',maxcontacts=1)
        if old2.get('ivr'):
            for n,x in old2.get('boxes',{}).items():
                if x['enabled']:d['boxes'][n]=dict(name=x['name'],pin=x['pin'])
            d['ivrs']['main']=dict(name='Risponditore principale',test='603',record='605',timeout=old2['timeout'],fallback='box:'+str(old2['fallback']),digits={str(k):('reject' if v=='hangup' else v) for k,v in old2['dtmf'].items()})
            d['group_box']=old2['fallback'];d['admin_pin']=old2['admin_pin']
            for s,x in old2.get('inbound',{}).items():
                if x.get('enabled') and 'qv-sip'+s in d['trunks']:
                    d['trunks']['qv-sip'+s].update(ips=x['ips'],did=x['did'],accept_s=x['accept_s'],target='ivr:main' if x['route']=='ivr' else 'group')
        for k in ('group','blacklist','whitelist','anonymous','feed_enabled','feed_key','feed_mode','score','directory'):
            if k in old2:d[k]=old2[k]
    d['group']=[n for n in d['group'] if n in d['ext']]
    if not d['group']:d['group']=list(d['ext'])[:3]
    meta=dict(owned=owned,first=True,hashes={n:digest(AST/n) for n in ('pjsip.conf','extensions.conf','voicemail.conf','quectel-voice-pjsip.conf','quectel-voice-dialplan.conf','qv2-pjsip.conf','qv2-dialplan.conf','qv2-voicemail.conf')},
              imported_ext=list(d['ext']),imported_trunks=list(d['trunks']),from_v2=bool(old2))
    # Preserve prompt file by copying, never altering old voicemail spool or data.
    oldprompt=OLD2/'prompts'/'welcome.wav'
    if oldprompt.exists() and not (BASE/'prompts'/'main.wav').exists():
        atom(BASE/'prompts'/'main.wav',oldprompt.read_bytes(),0o640,0,gid())
    oldfeed=OLD2/'runtime'/'tellows.json'
    if oldfeed.exists() and not (RT/'tellows.json').exists():
        atom(RT/'tellows.json',oldfeed.read_bytes(),0o640,0,gid())
    put(META,meta);put(STATE,d)
def validate(raw,old):
    d=defaults()
    for k,lim in [('ext',40),('boxes',40),('ivrs',12),('trunks',12)]:
        if not isinstance(raw[k],dict) or len(raw[k])>lim:die('Limite oggetti superato: '+k)
    reserved={'200','600','601','602','604','610','112','113','115','118'}
    used=set(reserved)
    for n,x in raw['ext'].items():
        numid(n)
        if n in used:die('Numero interno riservato: '+n)
        used.add(n);prev=old['ext'].get(n,{})
        pw=secret(x.get('password',''),prev.get('password',''),'sip')
        if not pw:die('Password necessaria per interno '+n)
        d['ext'][n]=dict(name=name(x['name']),username=choice(x.get('username',n),[n]),password=pw,codecs=choice(x['codecs'],('g711','g722')),maxcontacts=integer(x.get('maxcontacts',1),1,5))
    for n,x in raw['boxes'].items():
        numid(n);pin=secret(x.get('pin',''),old['boxes'].get(n,{}).get('pin',''),'pin')
        if not pin:die('PIN necessario per casella '+n)
        d['boxes'][n]=dict(name=name(x['name']),pin=pin)
    d['admin_pin']=secret(raw.get('admin_pin',''),old['admin_pin'],'pin')
    for n,x in raw['ivrs'].items():
        token(n);test=numid(x['test']);record=numid(x['record'])
        if test==record or test in used or record in used:die('Conflitto numerazione IVR')
        used.update((test,record))
        d['ivrs'][n]=dict(name=name(x['name']),test=test,record=record,timeout=integer(x['timeout'],3,30),fallback=x['fallback'],digits=x['digits'])
    if d['ivrs'] and not d['admin_pin']:die('PIN amministratore necessario per registrare i messaggi IVR')
    if not isinstance(raw['group'],list) or len(raw['group'])>40:die('Gruppo non valido')
    d['group']=list(dict.fromkeys(choice(n,d['ext']) for n in raw['group']))
    d['group_box']=choice(raw['group_box'],['']+list(d['boxes']))
    targets=['reject']+(['group'] if d['group'] else [])+['ext:'+n for n in d['ext']]+['box:'+n for n in d['boxes']]+['ivr:'+n for n in d['ivrs']]
    targets=modern.validate(d,raw,old,used,targets)
    for n,x in d['ivrs'].items():
        x['fallback']=choice(x['fallback'],[k for k in targets if not k.startswith('ivr:')])
        x['digits']={str(i):choice(x['digits'].get(str(i),'none'),targets+['none']) for i in range(10)}
        if any(t=='ivr:'+n for t in x['digits'].values()):die('IVR non può richiamare se stesso')
    def visit(n,path):
        if n in path:die('Ciclo fra IVR: '+n)
        for t in d['ivrs'][n]['digits'].values():
            if t.startswith('ivr:'):visit(t[4:],path|{n})
    for n in d['ivrs']:visit(n,set())
    modern.verify_graph(d)
    allips=set()
    for n,x in raw['trunks'].items():
        token(n)
        if n.upper()=='CELLULAR' or n.isdigit() or n.startswith(('v3-','v4-','qv2-')):die('Identificatore trunk riservato')
        prev=old['trunks'].get(n,{})
        pw=secret(x.get('password',''),prev.get('password',''),'sip')
        if not pw:die('Password necessaria per trunk '+n)
        ips=iplist(x['ips']); target=choice(x['target'],targets);did=clean(x['did'],32);accept_s=boolean(x['accept_s'])
        if did and not re.fullmatch(r'\+?[0-9]{2,18}',did):die('DID non valido')
        extra=[];seen={did} if did else set()
        if not isinstance(x.get('dids',[]),list) or len(x.get('dids',[]))>20:die('Massimo 20 DID aggiuntivi per trunk')
        for r in x.get('dids',[]):
            number=clean(r['did'],32)
            if not re.fullmatch(r'\+?[0-9]{2,18}',number) or number in seen:die('DID aggiuntivo non valido o duplicato')
            seen.add(number);extra.append(dict(did=number,target=choice(r['target'],targets)))
        accept_unlisted=boolean(x.get('accept_unlisted',False))
        inbound=target!='reject' or any(r['target']!='reject' for r in extra)
        if target!='reject' and not(did or accept_s or accept_unlisted):die('Ingresso principale richiede DID o s')
        if inbound and not ips:die('Ingresso richiede IP provider')
        if inbound:
            if allips.intersection(ips):die('IP condivisi fra trunk: identificazione ambigua')
            allips.update(ips)
            for t in [target]+[r['target'] for r in extra]:
                if t.startswith('ivr:') and not (BASE/'prompts'/(t[4:]+'.wav')).is_file():die('Registrare messaggio IVR prima di attivare ingresso')
        d['trunks'][n]=dict(name=name(x['name']),host=host(x['host']),port=integer(x['port'],1,65535),user=account(x['user']),auth=account(x.get('auth') or x['user']),password=pw,registration=boolean(x['registration']),format=choice(x['format'],('raw','plus','it')),ips=' '.join(ips),did=did,accept_s=accept_s,accept_unlisted=accept_unlisted,target=target,dids=extra)
    modern.policies(d,raw)
    identifiers=set(d['ext'])|{'v3-auth-'+n for n in d['ext']}
    for n in d['trunks']:
        ids={n,n+'-auth',n+'-aor',n+'-reg',n+'-identify'}
        if identifiers & ids:die('Identificatore trunk in conflitto: '+n)
        identifiers.update(ids)
    def chain(v):
        if not isinstance(v,list) or len(v)>12 or len(set(v))!=len(v):die('Sequenza trunk non valida o duplicata')
        return [choice(n,list(d['trunks'])+['CELLULAR']) for n in v]
    d['default']=chain(raw['default'])
    if not isinstance(raw['routes'],list) or len(raw['routes'])>30:die('Troppe regole routing')
    prefixes=set()
    for x in raw['routes']:
        prefix=clean(x['prefix'],14)
        if not re.fullmatch(r'\+?[0-9]{1,12}',prefix) or prefix in prefixes:die('Prefisso regola non valido o duplicato')
        prefixes.add(prefix);order=chain(x['chain'])
        if not order:die('Regola senza trunk')
        d['routes'].append(dict(prefix=prefix,chain=order))
    d['blacklist']='\n'.join(numbers(raw['blacklist']));d['whitelist']='\n'.join(numbers(raw['whitelist']))
    d['anonymous']=boolean(raw['anonymous']);d['feed_enabled']=boolean(raw['feed_enabled']);d['feed_key']=clean(raw.get('feed_key',''),128) or old['feed_key']
    if d['feed_key'] and not re.fullmatch(r'[0-9a-fA-F]{32}',d['feed_key']):die('Chiave tellows MD5 32 esadecimali')
    if d['feed_enabled'] and not d['feed_key']:die('Chiave tellows necessaria')
    d['feed_mode']=choice(raw['feed_mode'],('flag','voicemail','block'));d['score']=integer(raw['score'],7,9)
    if d['feed_mode']=='voicemail' and not d['group_box']:die('Antispam segreteria: assegnare casella fallback al gruppo')
    d['directory']=clean(raw.get('directory',''),20000)
    return d

def run(*a,timeout=4,max_output=30000):
    try:
        p=subprocess.run(a,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,errors='replace',timeout=timeout)
        return p.returncode==0,p.stdout[-max_output:].strip()
    except Exception:return False,'Non disponibile'
def cli(s,timeout=4):
    ok,out=run('asterisk','-rx',s,timeout=timeout)
    return ok and not any(w in out.lower() for w in ('no such command','unable to connect','not registered','command failed')),out
def active():
    ok,out=cli('core show channels count')
    m=re.search(r'(\d+) active channels?',out)
    if not ok or not m:die('Stato Asterisk non verificabile')
    return int(m.group(1))
def needapp(a):
    ok,out=cli('core show application '+a)
    if not ok or a.lower() not in out.lower():die('Modulo Asterisk mancante: '+a)

def needmodule(n):
    ok,out=cli('module show like '+n+'.so')
    if not ok or not re.search(r'(?m)^'+re.escape(n)+r'\.so\s+.*\s+\d+\s+Running\s+',out):die('Modulo Asterisk non Running: '+n)
def recording_dependencies():
    return ('app_mixmonitor','format_wav','func_periodic_hook','app_chanspy','func_cut','func_groupcount','func_uri','app_exec','func_channel')
def require_recording():
    for n in recording_dependencies():needmodule(n)
    for n in ('ExecIf','Playback','MixMonitor'):needapp(n)
def target(t):
    extra=modern.target(t)
    if extra:return extra
    if t=='reject' or t=='hangup':return 'Hangup(21)'
    if t=='group':return 'Goto(v3-group,s,1)'
    if t.startswith('ext:'):return 'Goto(v3-ring,'+t[4:]+',1)'
    if t.startswith('box:'):return 'Goto(v3-mail,'+t[4:]+',1)'
    if t.startswith('ivr:'):return 'Goto(v3-ivr-'+t[4:]+',s,1)'
    return 'Hangup(21)'

def build(d):
    p=['; Telefonia VoIP v3, generated'];v=['; Telefonia VoIP v3','[qv2-mail]']
    q=['; Telefonia VoIP v3','[v3-internal]']
    for n,x in d['ext'].items():
        p+=['',f'[{n}]','type=endpoint','transport=transport-udp',('context=v4-restricted' if n in d.get('modern',{}).get('restricted',[]) else 'context=interni'),'disallow=all','allow='+('alaw,ulaw,g722' if x['codecs']=='g722' else 'alaw,ulaw'),
            f'auth=v3-auth-{n}',f'aors={n}',f'callerid={x["name"]} <{n}>','direct_media=no','rtp_symmetric=yes','rewrite_contact=yes','force_rport=yes',
            f'[v3-auth-{n}]','type=auth','auth_type=userpass',f'username={x["username"]}',f'password={x["password"]}',
            f'[{n}]','type=aor',f'max_contacts={x["maxcontacts"]}','remove_existing=yes','qualify_frequency=30']
        if d.get('modern',{}).get('pickup'):
            i=p.index(f'auth=v3-auth-{n}');p[i:i]=['call_group=1','pickup_group=1']
        q += [f'exten => {n},1,Goto(v3-ring,{n},1)']
    for n,x in d['boxes'].items():v += [f'{n} => {x["pin"]},{x["name"]}']
    q += ['exten => 200,1,Goto(v3-group,s,1)','exten => 610,1,Goto(v3-group,s,1)']
    if d['boxes']:q += ['exten => 604,1,Answer()',' same => n,VoiceMailMain(@qv2-mail)',' same => n,Hangup()']
    for n,x in d['ivrs'].items():
        prompt=str(BASE/'prompts'/n)
        q += [f'exten => {x["test"]},1,Goto(v3-ivr-{n},s,1)',f'exten => {x["record"]},1,Answer()',
              f' same => n,Authenticate({RT}/admin.pin)',f' same => n,Record({prompt}.wav,4,45)',f' same => n,Playback({prompt})',' same => n,Hangup()']
    q += modern.internal(d)
    local_only=list(q[2:])
    # Outbound route matching: exact length patterns, no prefix removed; country format is explicit.
    rules=[('',d['default'])]+[(x['prefix'],x['chain']) for x in d['routes']]
    if d['default']:rules.append(('+',d['default']))
    for idx,(prefix,chain) in enumerate(rules):
        if not chain:continue
        base=prefix.lstrip('+')
        for length in range(max(7,len(base)),16):
            patt=('_' if length>len(base) else '')+prefix+'X'*(length-len(base))
            if patt=='_':continue
            q.append(f'exten => {patt},1,Goto(v3-out-{idx},${{EXTEN}},1)')
        # per-route context dispatches same exact number, not direct arbitrary URI
    for idx,(prefix,chain) in enumerate(rules):
        if not chain:continue
        q += ['',f'[v3-out-{idx}]','exten => _.,1,NoOp(Outbound route)']
        if d.get('modern',{}).get('record_out'):q += [' same => n,Gosub(v4-record,s,1(outcome,${EXTEN}))']
        for k,n in enumerate(chain):
            if d.get('modern',{}).get('record_out'):q += [f' same => n,AGI({BASE}/record_guard.py,tag,${{V4_RECORD}},{n})']
            if n=='CELLULAR':q += [' same => n,Gosub(v4-cellular-out,s,1(${EXTEN}))']
            else:
                fmt=d['trunks'][n]['format']
                # Plus input remains plus; when raw strip the plus only if requested raw from user? raw passes intact.
                if fmt=='plus':
                    q += [' same => n,Set(V3NUM=${EXTEN})',' same => n,ExecIf($["${EXTEN:0:1}"!="+"]?Set(V3NUM=+${EXTEN}))']
                elif fmt=='it':
                    q += [' same => n,Set(V3NUM=${EXTEN})',' same => n,ExecIf($["${EXTEN:0:1}"!="+"]?Set(V3NUM=+39${EXTEN}))']
                else:q += [' same => n,Set(V3NUM=${EXTEN})']
                if fmt in ('plus','it'):q += [' same => n,ExecIf($["${EXTEN:0:2}"="00"]?Set(V3NUM=+${EXTEN:2}))']
                q += [f' same => n,Dial(PJSIP/${{V3NUM}}@{n},45,T)']
            if k<len(chain)-1:q += [' same => n,GotoIf($["${DIALSTATUS}"="CHANUNAVAIL" | "${DIALSTATUS}"="CONGESTION"]?next'+str(k)+':done)',' same => n(next'+str(k)+'),NoOp(Failover)']
        q += [' same => n(done),GotoIf($["${DIALSTATUS}"="CHANUNAVAIL" | "${DIALSTATUS}"="CONGESTION"]?unavailable)',' same => n,Hangup()',' same => n(unavailable),Hangup(38)']
    q += ['', '[v3-ring]']
    for n in d['ext']:q += modern.extension(d,n,target)
    q += ['', '[v3-group]']
    if d['group']:q += ['exten => s,1,Dial('+ '&'.join('PJSIP/'+n for n in d['group'])+',25,t)']
    else:q += ['exten => s,1,NoOp(Gruppo vuoto)']
    if d['group_box']:q += [f' same => n,VoiceMail({d["group_box"]}@qv2-mail,u)']
    q += [' same => n,Hangup()','', '[v3-mail]']
    for n in d['boxes']:q += [f'exten => {n},1,Answer()',f' same => n,VoiceMail({n}@qv2-mail,u)',' same => n,Hangup()']
    for n,x in d['ivrs'].items():
        q += ['',f'[v3-ivr-{n}]','exten => s,1,Answer()',f' same => n,Background({BASE}/prompts/{n})',f' same => n,WaitExten({x["timeout"]})',
              ' same => n,'+target(x['fallback']),'exten => t,1,'+target(x['fallback']),'exten => i,1,'+target(x['fallback'])]
        for digit,t in x['digits'].items():
            if t!='none':q += [f'exten => {digit},1,'+target(t)]
    q += ['', '[v3-deny]','exten => s,1,Hangup(21)','exten => _.,1,Hangup(21)']
    for n,x in d['trunks'].items():
        addr=x['host']+':'+str(x['port'])
        entries=[(did,x['target']) for did in ([x['did']] if x['did'] else [])+(['s'] if x['accept_s'] else [])]+[(r['did'],r['target']) for r in x.get('dids',[])]
        default_in=x.get('accept_unlisted',False) and x['target']!='reject'
        # Explicit reject DID overrides the trusted-source default.
        inbound=default_in or any(t!='reject' for _,t in entries)
        ctx='v3-in-'+n if inbound else 'v3-deny'
        p += ['',f'[{n}-auth]','type=auth','auth_type=userpass',f'username={x["auth"]}',f'password={x["password"]}',f'[{n}-aor]','type=aor',f'contact=sip:{addr}','qualify_frequency=30',
              f'[{n}]','type=endpoint','transport=transport-udp',f'context={ctx}','disallow=all','allow=alaw,ulaw',f'outbound_auth={n}-auth',f'aors={n}-aor',f'from_user={x["user"]}',f'from_domain={x["host"]}','direct_media=no','rtp_symmetric=yes','force_rport=yes','rewrite_contact=yes']
        if x['registration']:p += ['',f'[{n}-reg]','type=registration','transport=transport-udp',f'outbound_auth={n}-auth',f'server_uri=sip:{addr}',f'client_uri=sip:{x["user"]}@{x["host"]}','retry_interval=60','expiration=300']
        if inbound:
            p += ['',f'[{n}-identify]','type=identify',f'endpoint={n}','match='+','.join(iplist(x['ips']))]
            q += ['',f'[v3-in-{n}]']
            for i,(did,t) in enumerate(entries):
                q += [f'exten => {did},1,'+('Hangup(21)' if t=='reject' else f'Goto(v4-screen-{n}-{i},s,1)')]
            # Allow only numeric DID patterns on identified provider IPs; never arbitrary URI.
            if default_in:
                for length in range(1,19):
                    for prefix in ('','+'):
                        q += ['exten => _'+prefix+'X'*length+',1,Goto(v4-screen-'+n+'-default,s,1)']
            q += ['exten => _.,1,Hangup(21)']
            for i,(did,t) in enumerate(entries):
                if t!='reject':q += ['',f'[v4-screen-{n}-{i}]']+modern.inbound_screen(d,n,t,target,BASE)
            if default_in:q += ['',f'[v4-screen-{n}-default]']+modern.inbound_screen(d,n,x['target'],target,BASE)
    q += ['', '[v4-restricted]']+local_only
    q += modern.contexts(d,target,BASE)
    return '\n'.join(p)+'\n','\n'.join(q)+'\n','\n'.join(v)+'\n'

LEGACY={'quectel-voice-pjsip.conf','quectel-voice-dialplan.conf','qv2-pjsip.conf','qv2-dialplan.conf','qv2-voicemail.conf','v3-pjsip.conf','v3-dialplan.conf','v3-voicemail.conf'}
def detach(t):
    return ''.join(line for line in t.splitlines(True) if not (re.match(r'^\s*#(?:try)?include\s+',line) and any(re.search(r'(?<![\w-])'+re.escape(n)+r'(?=["\s;]|$)',line) for n in LEGACY)))
def clean_pjsip(t,owned):
    # QV-TEMPLATE-FIX: infer type ONLY from the two known legacy templates.
    ids=set(tuple(x) for x in owned)
    out=[]
    sections=section_list(detach(t))
    templates={}
    for n,row,chunk in sections:
        if n in ('telefono-base','aor-base') and re.match(r'^\s*\[[^\]\n]+\][ \t]*\([ \t]*![ \t]*\)[ \t]*(?:;[^\n]*)?(?:\n|$)',chunk):
            templates[n]=row.get('type')
    for n,row,chunk in sections:
        typ=row.get('type')
        if not typ:
            m=re.match(r'^\s*\[[^\]\n]+\][ \t]*\([ \t]*(telefono-base|aor-base)[ \t]*\)[ \t]*(?:;[^\n]*)?(?:\n|$)',chunk)
            if m and templates.get(m[1])=={'telefono-base':'endpoint','aor-base':'aor'}[m[1]]:
                typ=templates[m[1]]
        if (n,typ) in ids:
            out.extend(l for l in chunk.splitlines(True) if re.match(r'^\s*#(?:try)?include\b',l))
        else:
            out.append(chunk)
    return ''.join(out)
def clean_dialplan(t,first,owned):
    out=[];ctx='';skip=False
    managed={'200','_20[1-3]'}|set(owned)
    for l in detach(t).splitlines(True):
        m=re.match(r'^\s*\[([^]]+)\]',l)
        if m:ctx=m.group(1);skip=False
        if ctx=='interni':
            if re.match(r'^\s*include\s*=>\s*(qv-outbound|qv2-internal|v3-internal)\s*(?:;.*)?$',l.strip()):continue
            e=re.match(r'^\s*exten\s*=>\s*([^,\s]+),',l)
            if e:skip=first and e.group(1) in managed
            if skip and (e or re.match(r'^\s*same\s*=>',l)):continue
        out.append(l)
        if m and ctx=='interni':out.append('include => v3-internal\n')
    if not any(re.match(r'^\s*\[interni\]',l) for l in out):die('Contesto [interni] assente')
    return ''.join(out)
def metadata(p): 
    st=p.stat();return (st.st_mode&0o777,st.st_uid,st.st_gid)
def apply(d,old):
    meta=get(META)
    if meta['first']:
        for n,h in meta['hashes'].items():
            if digest(AST/n)!=h:die('Configurazione cambiata dopo import: '+n+'; non sovrascritta')
    ok,out=cli('pjsip show transport transport-udp')
    if not ok or 'transport-udp' not in out:die('Transport PJSIP transport-udp assente')
    for a in ('Dial','GotoIf','Hangup'):needapp(a)
    if any(x['format']!='raw' for x in d['trunks'].values()):needapp('ExecIf')
    if d['boxes']:
        for a in ('VoiceMail','VoiceMailMain'):needapp(a)
    if d['ivrs']:
        for a in ('Background','WaitExten','Record','Authenticate','Playback'):needapp(a)
    if any(x['target']!='reject' or any(r['target']!='reject' for r in x.get('dids',[])) for x in d['trunks'].values()):needapp('AGI')
    for a in modern.dependencies(d):needapp(a)
    cm=d.get('modern',{})
    if cm.get('cell_mode')=='voice' and (cm.get('cell_send') or cm.get('cell_receive')):
        needmodule('func_channel')
        ok,out=cli('module show like chan_audiosocket.so')
        if not ok or not re.search(r'chan_audiosocket\.so.*Running',out):die('Modulo chan_audiosocket non caricato')
        if not cellular.controller_status().get('controller'):die('Servizio telefonia-voip-cellular non attivo')
        if cm.get('cell_receive') and (not cellular.listener(5038) or not (cellular.ROOT/'ami.secret').is_file()):die('AMI locale o ami.secret mancante')
    if cm.get('record_in') or cm.get('record_out'):
        require_recording()
        import record_guard
        try:record_guard.prepare_root()
        except (OSError,ValueError) as e:die('Registrazioni SSD: '+str(e))
    # Check potential collision with objects outside the imported configuration.
    for n in set(d['ext'])|set(d['trunks']):
        if n not in old['ext'] and n not in old['trunks']:
            ok,out=cli('pjsip show endpoint '+n)
            if ok and re.search(r'(?m)^\s*Endpoint:\s+'+re.escape(n)+r'(?:[/\s]|$)',out):die('Endpoint già esistente fuori gestione: '+n)
    p,q,v=build(d)
    m1=AST/'pjsip.conf';m2=AST/'extensions.conf';m3=AST/'voicemail.conf'
    pmain=clean_pjsip(m1.read_text(),meta['owned'] if meta['first'] else [])
    dmain=clean_dialplan(m2.read_text(),meta['first'],meta['imported_ext'])
    vmain=detach(m3.read_text() if m3.exists() else '')
    if re.search(r'(?m)^\s*\[qv2-mail\]',vmain):die('Contesto voicemail qv2-mail già presente fuori gestione')
    updates={m1:pmain+'\n#include "v3-pjsip.conf"\n',m2:dmain+'\n#include "v3-dialplan.conf"\n',m3:vmain+'\n#include "v3-voicemail.conf"\n',
        AST/'v3-pjsip.conf':p,AST/'v3-dialplan.conf':q,AST/'v3-voicemail.conf':v,
        RT/'filter.json':json.dumps(dict(blacklist=numbers(d['blacklist']),whitelist=numbers(d['whitelist']),anonymous=d['anonymous'],enabled=d['feed_enabled'],mode=d['feed_mode'],score=d['score'])),
        RT/'admin.pin':d['admin_pin']+'\n'}
    qp=AST/'queues.conf';qgen=AST/'v4-queues.conf'
    if d.get('modern',{}).get('queues') or qgen.exists():
        qm=qp.read_text() if qp.exists() else ''
        qm=''.join(l for l in qm.splitlines(True) if not re.match(r'^\s*#(?:try)?include\s+[" ]*v4-queues\.conf',l))
        updates[qp]=qm+'\n#include "v4-queues.conf"\n';updates[qgen]=modern.queues(d)
    park=AST/'res_parking.conf';pgen=AST/'v4-parking.conf'
    if d.get('modern',{}).get('parking') or pgen.exists():
        pm=park.read_text() if park.exists() else ''
        pm=''.join(l for l in pm.splitlines(True) if not re.match(r'^\s*#(?:try)?include\s+[" ]*v4-parking\.conf',l))
        updates[park]=pm+'\n#include "v4-parking.conf"\n';updates[pgen]=modern.parking(d)
    if active():die('Chiamata iniziata: riprovare al termine')
    backup=PR/('backup-'+str(time.time_ns()));backup.mkdir(mode=0o700)
    snap={}
    for path in updates:
        if path.exists():
            snap[path]=(path.read_bytes(),metadata(path))
            atom(backup/path.name,snap[path][0])
        else:snap[path]=None
    put(backup/'manifest.json',{str(k):None if v is None else list(v[1]) for k,v in snap.items()})
    atom(backup/'active.json',STATE.read_bytes());atom(backup/'migration.json',META.read_bytes())
    try:
        for path,content in updates.items():
            # Asterisk must be able to read configs even when the previous file was root:root.
            atom(path,content,0o640,0,gid())
        ok,out=cli('core reload',timeout=35)
        if not ok:die('Reload Asterisk non riuscito')
        for n in list(d['ext'])+list(d['trunks']):
            ok,out=cli('pjsip show endpoint '+n)
            if not ok or not re.search(r'(?m)^\s*Endpoint:\s+'+re.escape(n)+r'(?:[/\s]|$)',out):die('Endpoint non caricato: '+n)
        for n in set(old['ext'])|set(old['trunks']):
            if n not in d['ext'] and n not in d['trunks']:
                _,out=cli('pjsip show endpoint '+n)
                if re.search(r'(?m)^\s*Endpoint:\s+'+re.escape(n)+r'(?:[/\s]|$)',out):die('Endpoint non rimosso: '+n)
        ok,out=cli('dialplan show v3-internal')
        if not ok or 'v3-internal' not in out:die('Dialplan non caricato')
        if any(x['registration'] for x in d['trunks'].values()):
            ok,out=cli('pjsip show registrations')
            if not ok or any(n+'-reg/' not in out for n,x in d['trunks'].items() if x['registration']):die('Registrazione PJSIP non caricata')
        if d['boxes']:
            ok,out=cli('voicemail show users for qv2-mail')
            if not ok or any(not re.search(r'(?m)^\s*(?:qv2-mail\s+)?'+re.escape(n)+r'\s',out) for n in d['boxes']):die('Caselle voicemail non caricate')
        for n in d.get('modern',{}).get('queues',{}):
            ok,out=cli('queue show qv4-'+n)
            if not ok or 'qv4-'+n not in out or 'no such queue' in out.lower():die('Coda non caricata: '+n)
        if d.get('modern',{}).get('parking'):
            ok,out=cli('dialplan show v4-parking')
            if not ok or 'v4-parking' not in out or '700' not in out:die('Parcheggio non caricato')
        ok,out=cli('dialplan show v4-cellular-out')
        if not ok or 'v4-cellular-out' not in out:die('Contesto cellulare non caricato')
        if cm.get('cell_mode')=='voice' and cm.get('cell_receive'):
            for context in ('v42-cellular-entry','v42-cellular-media'):
                ok,out=cli('dialplan show '+context)
                if not ok or context not in out:die('Contesto non caricato: '+context)
        meta['first']=False;put(META,meta);put(STATE,d)
    except Exception:
        for path,saved in snap.items():
            if saved is not None:atom(path,saved[0],*saved[1])
            elif path.exists():path.unlink()
        atom(STATE,(backup/'active.json').read_bytes());atom(META,(backup/'migration.json').read_bytes())
        cli('core reload',timeout=35)
        raise
    return 'Configurazione applicata. Backup: '+backup.name
def job(state,msg):put(JOB,dict(state=state,message=msg,time=int(time.time())))
def lock():
    f=open(PR/'lock','a');fcntl.flock(f,fcntl.LOCK_EX);return f
def worker():
    with lock():
        if not PENDING.exists():return
        try:
            job('working','Attesa chiamate attive')
            end=time.monotonic()+180
            while active():
                if time.monotonic()>end:die('Chiamate attive: nessuna modifica applicata')
                time.sleep(3)
            job('working','Applicazione configurazione')
            msg=apply(get(PENDING),get(STATE))
            job('ok',msg)
        except Exception as e:job('error',str(e)[:300])
        finally:PENDING.unlink(missing_ok=True)
def sync():
    import urllib.request,urllib.parse
    d=get(STATE)
    if not d['feed_enabled']:die('Feed disabilitato')
    url='https://www.tellows.it/stats/partnerscoredata?'+urllib.parse.urlencode(dict(apikeyMd5=d['feed_key'],country='it',lang='it',numberformatinternational='1',minscore='7',mincomments='3'))
    try:
        with urllib.request.urlopen(url,timeout=25) as r:data=r.read(8*1024*1024+1)
        if len(data)>8*1024*1024:die('Feed troppo grande')
        rows=csv.reader(io.StringIO(data.decode('utf-8-sig')),delimiter=';');header=next(rows)
        if len(header)<2 or header[0].lower() not in ('nummer','number') or header[1].lower()!='score':die('Formato feed non riconosciuto')
        out={}
        for row in rows:
            if len(row)<2:continue
            n=normalize(row[0]);s=int(row[1]) if row[1].isdigit() else 0
            if n and 7<=s<=9:out[n]=s
        if not out:die('Feed vuoto: cache precedente conservata')
        put(RT/'tellows.json',dict(time=int(time.time()),numbers=out),True)
        return 'Feed aggiornato: '+str(len(out))+' numeri'
    except Exception:die('Aggiornamento tellows non riuscito; verificare licenza, rete e formato')
def config():
    d=get(STATE);return dict(config=public(d),revision=digest(STATE),job=get(JOB,{'state':'idle'}),first=get(META)['first'],prompts=[n for n in d['ivrs'] if (BASE/'prompts'/(n+'.wav')).is_file()],feed_time=(get(RT/'tellows.json',{}) or {}).get('time',0))
def status():
    import record_guard
    result={k:cli(cmd)[1] for k,cmd in {'version':'core show version','endpoints':'pjsip show endpoints','registrations':'pjsip show registrations','channels':'core show channels count','contacts':'pjsip show contacts','live_calls':'core show channels concise'}.items()}
    module_ok,text=run('asterisk','-rx','module show',max_output=180000)
    wanted=['chan_audiosocket','res_audiosocket','app_audiosocket','res_agi','app_senddtmf','app_voicemail','app_mixmonitor','bridge_simple','bridge_softmix','app_queue','app_confbridge','cdr_csv']
    wanted=list(dict.fromkeys(wanted+list(recording_dependencies())))
    result['components']={n:(bool(re.search(r'(?m)^'+re.escape(n)+r'\.so\s+.*\s+\d+\s+Running\s+',text)) if module_ok else None) for n in wanted}
    result['storage']=record_guard.health()
    result['timestamp']=int(time.time())
    return result
def save(args):
    if PENDING.exists():die('Un salvataggio è già in corso')
    with lock():
        if PENDING.exists():die('Un salvataggio è già in corso')
        if args['revision']!=digest(STATE):die('Configurazione modificata: ricaricare la pagina')
        d=validate(json.loads(args['payload']),get(STATE))
        put(PENDING,d);job('queued','Salvataggio in coda')
        try:subprocess.Popen([sys.executable,__file__,'worker'],stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)
        except Exception:PENDING.unlink(missing_ok=True);job('error','Worker non avviato');raise
    return {'ok':True}
def archive_policy():
    p=archive.settings(PR/'archive.json')
    return {'policy':p,'last':get(PR/'archive-cleanup.json',{}),'acl_available':bool(archive.shutil.which('setfacl'))}
def archive_save(args):
    with lock():
        p=archive.validate_policy(args)
        old=archive.settings(PR/'archive.json')
        if args.get('apply_access') is True:
            if active():die('Terminare le chiamate prima di cambiare i permessi')
            archive.apply_access(p['users'])
        elif p['users']!=old['users']:die('Confermare applicazione dei permessi SMB')
        put(PR/'archive.json',p)
        return archive_policy()
def archive_preview(args):
    days=integer(args.get('retention_days'),0,3650)
    return archive.retention(days)
def archive_cleanup():
    with lock():
        p=archive.settings(PR/'archive.json')
        if not p['retention_days']:return {'count':0,'bytes':0,'deleted':0}
        if active():die('Chiamate attive: pulizia rinviata')
        import record_guard
        if not record_guard.mounted():die('SSD non montato')
        r=archive.retention(p['retention_days'],True)
        put(PR/'archive-cleanup.json',dict(r,time=int(time.time())))
        return r
def main():
    cmd=sys.argv[1]
    if cmd=='migrate':migrate();return
    if cmd=='worker':worker();return
    if cmd=='feed-loop':
        while True:
            try:sync()
            except Exception:pass
            time.sleep(86400)
    if cmd=='archive-loop':
        while True:
            try:archive_cleanup()
            except Exception as e:
                print('Pulizia archivio rinviata: '+str(e)[:200],flush=True)
            time.sleep(3600)
    if cmd=='call':
        try:
            meth=sys.argv[2];args=json.load(sys.stdin) if meth in ('save','archive_list','archive_read','archive_save','archive_preview') else {}
            result={'config':config,'status':status,'save':lambda:save(args),'sync':lambda:{'message':sync()},'cellstatus':cellular.status,'cdr':modern.cdr,'archive_list':lambda:archive.search(args),'archive_read':lambda:archive.read(args),'archive_policy':archive_policy,'archive_save':lambda:archive_save(args),'archive_preview':lambda:archive_preview(args),'archive_cleanup':archive_cleanup}[meth]()
            print(json.dumps(result,ensure_ascii=False))
        except (ValueError,KeyError,TypeError) as e:print(json.dumps({'error':str(e)[:300]}))
        except Exception:print(json.dumps({'error':'Errore interno Telefonia VoIP'}))
if __name__=='__main__':main()
