#!/bin/sh
set -eu
umask 077
D=$(mktemp -d /tmp/routerzeni-v44-XXXXXXXX)
trap 'rm -rf "$D"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$D/src"
cat > "$D/install.sh" <<'ROUTERZENI_RELEASE_0'
#!/bin/sh
# RouterZeni Telefonia VoIP 4.4 – OpenWrt, existing Asterisk 23/PJSIP.
set -eu
umask 077
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BASE=/opt/quectel-voice/voip
STAGE="$BASE/v44-stage"
LIVE=/www/luci-static/resources/view/telefonia-voip/main.js
UI="$BASE/gui/main.js"
RPC=/usr/libexec/rpcd/luci.telefoniavoip
MENU=/usr/share/luci/menu.d/luci-app-telefonia-voip.json
ACL=/usr/share/rpcd/acl.d/luci-app-telefonia-voip.json
STATE="$BASE/private/active.json"
FEED=/etc/init.d/telefonia-voip-feed
CELL=/etc/init.d/telefonia-voip-cellular
ARCH=/etc/init.d/telefonia-voip-archive
fail(){ echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || fail 'Eseguire come root'
command -v python3 >/dev/null || fail 'Python 3 mancante'
command -v asterisk >/dev/null || fail 'Asterisk mancante'
grep -q '^asterisk:' /etc/group || fail 'Gruppo asterisk mancante'
oldpaths='/usr/libexec/rpcd/luci.quectelvoice
/usr/libexec/rpcd/luci.routerzeniphone
/usr/share/luci/menu.d/luci-app-quectelvoice.json
/usr/share/luci/menu.d/luci-app-routerzeni-phone.json
/usr/share/rpcd/acl.d/luci-app-quectelvoice.json
/usr/share/rpcd/acl.d/luci-app-routerzeni-phone.json
/www/luci-static/resources/view/quectelvoice/overview.js
/www/luci-static/resources/view/routerzeni-phone/main.js'
newpaths="$BASE/backend.py
$BASE/modern.py
$BASE/cellular.py
$BASE/cell_controller.py
$BASE/cell_agi.py
$BASE/cell_media.py
$CELL
$BASE/agi.py
$BASE/record_guard.py
$BASE/archive.py
$ARCH
$UI
$LIVE
$RPC
$MENU
$ACL
$FEED"
allpaths=$(printf '%s\n%s\n' "$newpaths" "$oldpaths")
clear_cache(){ rm -f /tmp/luci-indexcache /tmp/luci-indexcache.* 2>/dev/null || true; }
restore(){
    backup="$1"
    printf '%s\n' "$allpaths" | while IFS= read -r p; do
      if [ -f "$backup/files$p" ]; then mkdir -p "$(dirname "$p")"; cp -p "$backup/files$p" "$p"; else rm -f "$p"; fi
    done
    clear_cache
    /etc/init.d/rpcd restart
    if [ -f "$backup/files$CELL" ]; then "$CELL" enable; "$CELL" start; fi
    if [ -f "$backup/files$ARCH" ]; then "$ARCH" enable; "$ARCH" start; fi
}
case "${1:-}" in
 --restore-app)
   [ "$#" -eq 2 ] || fail 'Specificare il percorso del backup di attivazione'
   case "$2" in "$BASE"/private/v44-app-*) ;; *) fail 'Backup non valido';; esac
   [ -s "$2/state.sha256" ] && [ -d "$2/files" ] || fail 'Backup incompleto'
   sha256sum -c "$2/state.sha256" >/dev/null || fail 'Configurazione PBX cambiata dopo upgrade: ripristinare prima la configurazione coerente; nessuna modifica eseguita'
   if [ -x "$ARCH" ]; then "$ARCH" stop || true; "$ARCH" disable || true; fi; if [ -x "$CELL" ]; then "$CELL" stop || true; "$CELL" disable || true; fi
   restore "$2"; echo 'Applicazione precedente ripristinata. Rientrare in LuCI.'; exit 0;;
 --stage|--activate) ;;
 *) echo 'Uso: sh install.sh --stage | --activate | --restore-app BACKUP'; exit 0;;
esac
[ ! -f "$BASE/private/pending.json" ] || fail 'Salvataggio in corso; riprovare al termine'
mkdir -p "$BASE" "$BASE/private" "$BASE/runtime" "$BASE/prompts" "$BASE/gui" "$STAGE"
chmod 755 "$BASE";chmod 700 "$BASE/private" "$STAGE";chown root:asterisk "$BASE/runtime" "$BASE/prompts";chmod 750 "$BASE/runtime";chmod 770 "$BASE/prompts"
if [ "$1" = --stage ]; then
  for f in backend.py modern.py cellular.py cell_controller.py cell_agi.py cell_media.py agi.py record_guard.py archive.py archive-init main.js rpc menu.json acl.json feed-init cell-init; do
    [ -s "$ROOT/src/$f" ] || fail "Sorgente mancante: $f"
    cp "$ROOT/src/$f" "$STAGE/$f"
  done
  chmod 755 "$STAGE/backend.py" "$STAGE/agi.py" "$STAGE/record_guard.py" "$STAGE/rpc" "$STAGE/feed-init"
  python3 -m py_compile "$STAGE/"*.py
  if command -v node >/dev/null 2>&1; then node --check "$STAGE/main.js"; fi
  # The first stage can import a fresh configuration without modifying live Asterisk.
  python3 -B - "$STAGE" <<'PY'
import sys
sys.path.insert(0,sys.argv[1])
import backend as b
b.migrate()
d=b.get(b.STATE);v=b.validate(d,d);b.build(v)
print("Interni:", ", ".join(d["ext"]))
print("Trunk SIP:", ", ".join(d["trunks"]))
print("Sequenza attuale:", ", ".join(d["default"]))
print("Prima migrazione ancora da applicare:", b.get(b.META)["first"])
PY
  sha256sum "$STATE" "$BASE/private/migration.json" > "$STAGE/state.sha256"
  # Check the active app has not changed between stage and activation.
  : > "$STAGE/app.sha256"
  printf '%s\n' "$allpaths" | while IFS= read -r p; do
    if [ -f "$p" ]; then sha256sum "$p" >> "$STAGE/app.sha256"; fi
  done
  echo 'STAGE OK. Nessun reload Asterisk o rpcd. Procedere con --activate.'
  exit 0
fi
[ -s "$STAGE/state.sha256" ] && [ -f "$STAGE/app.sha256" ] || fail 'Eseguire prima --stage'
sha256sum -c "$STAGE/state.sha256" >/dev/null || fail 'Stato cambiato dopo stage'
if [ -s "$STAGE/app.sha256" ]; then sha256sum -c "$STAGE/app.sha256" >/dev/null || fail 'Applicazione cambiata dopo stage'; fi
# Require a quiet PBX before briefly restarting the controller.
python3 -B - "$STAGE" <<'PY2'
import sys
sys.path.insert(0,sys.argv[1])
import backend,cellular
if backend.active():raise SystemExit('Chiamate Asterisk attive: attendere la fine.')
m=backend.get(backend.STATE).get('modern',{})
if m.get('cell_mode')=='voice':
    c=cellular.status()
    if c.get('calls')!=0 or c.get('phase')!='idle':raise SystemExit('Modem non libero o stato non verificabile: riprovare a riposo.')
PY2
if [ -x "$CELL" ]; then "$CELL" stop || true; fi
if [ -x "$ARCH" ]; then "$ARCH" stop || true; fi
BACKUP=$(mktemp -d "$BASE/private/v44-app-XXXXXXXX")
mkdir -p "$BACKUP/files"
sha256sum "$STATE" "$BASE/private/migration.json" > "$BACKUP/state.sha256"
printf '%s\n' "$allpaths" | while IFS= read -r p; do
  if [ -f "$p" ]; then mkdir -p "$BACKUP/files$(dirname "$p")";cp -p "$p" "$BACKUP/files$p";fi
done
OK=0
rollback(){
 if [ "$OK" != 1 ]; then if [ -x "$ARCH" ]; then "$ARCH" stop || true; "$ARCH" disable || true; fi; if [ -x "$CELL" ]; then "$CELL" stop || true; "$CELL" disable || true; fi; restore "$BACKUP" || true; echo 'Attivazione fallita. Applicazione precedente ripristinata.' >&2; fi
}
trap rollback EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$(dirname "$LIVE")" "$(dirname "$RPC")" "$(dirname "$MENU")" "$(dirname "$ACL")"
# Correct the confirmed /opt 0700 /opt/quectel-voice 0700 failure, without recursive chmod.
python3 - <<'PY4'
import os,pwd,stat
u=pwd.getpwnam('asterisk')
for p in ('/opt','/opt/quectel-voice'):
    st=os.stat(p);mode=stat.S_IMODE(st.st_mode)
    if mode&0o001 or (st.st_gid==u.pw_gid and mode&0o010):continue
    if st.st_uid!=0 or st.st_gid not in (0,u.pw_gid) or mode&0o060:raise SystemExit('Permessi directory da verificare manualmente: '+p)
    os.chown(p,0,u.pw_gid);os.chmod(p,mode|0o010)
PY4
for f in backend.py modern.py cellular.py cell_controller.py cell_agi.py cell_media.py agi.py record_guard.py archive.py; do
  cp "$STAGE/$f" "$BASE/$f"; chmod 755 "$BASE/$f"
done
python3 - <<'PY5'
import os,pwd
u=pwd.getpwnam('asterisk')
os.initgroups(u.pw_name,u.pw_gid);os.setgid(u.pw_gid);os.setuid(u.pw_uid)
for p in ('cell_agi.py','agi.py','record_guard.py'):
    if not os.access('/opt/quectel-voice/voip/'+p,os.R_OK|os.X_OK):raise SystemExit('AGI non accessibile da Asterisk: '+p)
PY5
cp "$STAGE/main.js" "$UI";chmod 644 "$UI"
cp "$STAGE/main.js" "$LIVE";chmod 644 "$LIVE"
cp "$STAGE/rpc" "$RPC";chmod 755 "$RPC"
cp "$STAGE/menu.json" "$MENU";chmod 644 "$MENU"
cp "$STAGE/acl.json" "$ACL";chmod 644 "$ACL"
cp "$STAGE/feed-init" "$FEED";chmod 755 "$FEED"
cp "$STAGE/cell-init" "$CELL";chmod 755 "$CELL"
cp "$STAGE/archive-init" "$ARCH";chmod 755 "$ARCH"
printf '%s\n' "$oldpaths" | while IFS= read -r p; do rm -f "$p"; done
clear_cache
/etc/init.d/rpcd restart
sleep 2
ubus -t 10 call luci.telefoniavoip config '{}' > "$BACKUP/check.json"
python3 - "$BACKUP/check.json" <<'PY'
import sys,json
d=json.load(open(sys.argv[1]))
assert 'modern' in d['config'] and not d.get('error')
PY
rm -f "$BACKUP/check.json"
"$CELL" enable
"$CELL" start
sleep 1
python3 -B - "$BASE" <<'PY3'
import sys
sys.path.insert(0,sys.argv[1])
import cellular
assert cellular.controller_status().get('controller'), 'Controller cellulare non avviato'
PY3
"$ARCH" enable
"$ARCH" start
OK=1
# Do not restart the existing feed process on upgrades.
if [ ! -f "$BACKUP/files$FEED" ]; then "$FEED" enable; "$FEED" start; fi
echo 'Telefonia VoIP 4.4 installata. Rientrare in LuCI e premere Ctrl+F5.'
echo "Backup applicazione: $BACKUP"
echo 'Asterisk e dialplan non ricaricati. Salva e applica dalla GUI per attivare nuovi servizi.'
ROUTERZENI_RELEASE_0
cat > "$D/src/backend.py" <<'ROUTERZENI_RELEASE_1'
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
ROUTERZENI_RELEASE_1
cat > "$D/src/modern.py" <<'ROUTERZENI_RELEASE_2'
"""PBX features: strictly validated, no arbitrary dialplan input."""
import re, json, os, csv
from pathlib import Path
from collections import deque
CELL='CELLULAR'
def defaults():
    return dict(ringgroups={},queues={},schedules={},conferences={},forward={},shortcuts={},cell_in='reject',cell_mode='data',cell_send=False,cell_receive=False,cell_auto_pcm=True,cell_dtmf=False,cell_timeout=45,record_external=False,record_in=True,record_out=True,inbound_vm={},pickup=False,restricted=[],parking=False)
def die(s):raise ValueError(s)
def val(v,opts):
    if v not in opts:die('Destinazione/opzione non valida: correggere riferimenti')
    return v
def integer(v,a,b):
    if type(v) is not int or not a<=v<=b:die('Valore numerico fuori intervallo')
    return v
def boolean(v):
    if type(v) is not bool:die('Valore booleano non valido')
    return v
def label(v):
    if not isinstance(v,str) or not re.fullmatch(r"[A-Za-z0-9À-ÿ ._'-]{1,50}",v):die('Nome non valido')
    return v
def numeric(n,used):
    if not re.fullmatch(r'[1-9][0-9]{2,5}',n) or n in used:die('Numero servizio non valido o in conflitto: '+n)
    used.add(n)
def members(v,d):
    if not isinstance(v,list) or not v or len(v)>40 or len(set(v))!=len(v):die('Selezionare membri univoci')
    return [val(n,d['ext']) for n in v]
def validate(d,raw,old,used,targets):
    m=raw.get('modern',old.get('modern',defaults()));prev=old.get('modern',defaults());new=defaults()
    for k in ('ringgroups','queues','schedules','conferences','shortcuts','forward'):
        if not isinstance(m.get(k,{}),dict) or len(m.get(k,{}))>40:die('Limite servizi superato')
    parking=boolean(m.get('parking',False))
    if parking:
        slots={str(n) for n in range(700,710)}
        if used & slots:die('Numerazione 700–709 occupata: impossibile abilitare parcheggio')
        used.update(slots)
    alltargets=targets+['ring:'+n for n in m.get('ringgroups',{})]+['queue:'+n for n in m.get('queues',{})]+['time:'+n for n in m.get('schedules',{})]
    for n,x in m.get('ringgroups',{}).items():
        numeric(n,used)
        new['ringgroups'][n]=dict(name=label(x['name']),members=members(x['members'],d),strategy=val(x['strategy'],('parallel','sequential')),timeout=integer(x['timeout'],5,60),fallback=val(x['fallback'],alltargets))
    for n,x in m.get('queues',{}).items():
        numeric(n,used)
        new['queues'][n]=dict(name=label(x['name']),members=members(x['members'],d),strategy=val(x['strategy'],('ringall','rrmemory','leastrecent','fewestcalls')),timeout=integer(x['timeout'],10,180),fallback=val(x['fallback'],alltargets))
    for n,x in m.get('schedules',{}).items():
        numeric(n,used)
        days=x['days'];week=['mon','tue','wed','thu','fri','sat','sun']
        if not isinstance(days,list) or not days or len(set(days))!=len(days):die('Selezionare giorni univoci')
        days=[day for day in week if day in days] if all(day in week for day in days) else die('Giorni non validi')
        start=x['start'];end=x['end']
        if any(not isinstance(t,str) or not re.fullmatch(r'(?:[01]\d|2[0-3]):[0-5]\d',t) for t in (start,end)) or start>=end:die('Orario non valido; l’intervallo deve restare nello stesso giorno')
        new['schedules'][n]=dict(name=label(x['name']),days=days,start=start,end=end,open=val(x['open'],alltargets),closed=val(x['closed'],alltargets))
    for n,x in m.get('conferences',{}).items():
        numeric(n,used)
        pin=x.get('pin','') or prev.get('conferences',{}).get(n,{}).get('pin','')
        if not isinstance(pin,str) or (pin and not re.fullmatch(r'\d{6,12}',pin)):die('PIN conferenza: 6-12 cifre')
        new['conferences'][n]=dict(name=label(x['name']),pin=pin)
    for n,x in m.get('shortcuts',{}).items():
        numeric(n,used);new['shortcuts'][n]=dict(name=label(x['name']),target=val(x['target'],alltargets))
    for n,x in m.get('forward',{}).items():
        val(n,d['ext']);mode=val(x['mode'],('off','always','unavailable','dnd'))
        if mode!='off':new['forward'][n]=dict(mode=mode,target=val(x['target'],['reject']+['ext:'+k for k in d['ext'] if k!=n]+['box:'+k for k in d['boxes']]))
    new['cell_in']=val(m.get('cell_in','reject'),alltargets)
    new['cell_mode']=val(m.get('cell_mode','data'),('data','voice'))
    for k,default in [('cell_send',False),('cell_receive',False),('cell_auto_pcm',True),('cell_dtmf',False)]:
        new[k]=boolean(m.get(k,default))
    new['cell_timeout']=integer(m.get('cell_timeout',45),15,90)
    new['record_in']=boolean(m.get('record_in',True));new['record_out']=boolean(m.get('record_out',True))
    new['record_external']=new['record_in'] or new['record_out'];new['pickup']=boolean(m.get('pickup',False))
    restrict=m.get('restricted',[])
    if not isinstance(restrict,list) or len(set(restrict))!=len(restrict):die('Restrizioni interni non valide')
    new['restricted']=[val(n,d['ext']) for n in restrict]
    new['parking']=parking
    d['modern']=new
    return alltargets
def policies(d,raw):
    src=raw.get('modern',{}).get('inbound_vm',{})
    if not isinstance(src,dict) or len(src)>13:die('Regole segreteria non valide')
    valid={'CELLULAR'}|set(d['trunks'])
    result={}
    for n,x in src.items():
        if n not in valid:die('Sorgente segreteria non esistente')
        if not isinstance(x,dict):die('Regola segreteria non valida')
        mode=val(x.get('mode','off'),('off','fallback','always'))
        if mode=='off':continue
        box=val(x.get('box',''),d['boxes'])
        statuses=x.get('statuses',[])
        if not isinstance(statuses,list) or len(set(statuses))!=len(statuses) or any(t not in ('NOANSWER','BUSY','CHANUNAVAIL','CONGESTION') for t in statuses):die('Condizioni segreteria non valide')
        if mode=='fallback' and not statuses:die('Selezionare almeno una condizione segreteria')
        timeout=integer(x.get('timeout',25),5,90)
        if n=='CELLULAR' and mode=='fallback':
            t=d['modern']['cell_in'];total=timeout
            if t.startswith('ring:'):
                g=d['modern']['ringgroups'][t[5:]]
                if g['strategy']=='sequential':total*=len(g['members'])
            if (t=='group' or t.startswith(('ext:','ring:'))) and total+3>=d['modern']['cell_timeout']:die('Timeout cellulare deve superare il tempo di squillo della segreteria di almeno 4 secondi')
        result[n]=dict(mode=mode,box=box,statuses=statuses,timeout=timeout)
    d['modern']['inbound_vm']=result

def inbound_screen(d,source,dest,target,base):
    """One trusted ingress context. Preserve antispam, source policy overrides ring behavior only when enabled."""
    m=d.get('modern',defaults());policy=m.get('inbound_vm',{}).get(source,{})
    q=['exten => s,1,Set(V3_ACTION=ALLOW)',' same => n,Set(V43_CALLER_LABEL=Sconosciuto)',f' same => n,AGI({base}/agi.py)',
       ' same => n,GotoIf($["${V3_ACTION}"="BLOCK"]?blocked)',
       ' same => n,Set(CALLERID(name)=${V43_CALLER_LABEL})']
    if m.get('record_in',False):q += [f' same => n,Gosub(v4-record,s,1(income,{source}))']
    q += [' same => n,GotoIf($["${V3_ACTION}"="VM"]?mail)']
    mode=policy.get('mode','off')
    if mode=='always':
        q += [' same => n,'+target('box:'+policy['box'])]
    elif mode=='fallback' and (dest.startswith(('ext:','ring:')) or dest=='group'):
        timeout=policy['timeout'];sequential=False
        if dest.startswith('ext:'):members=[dest[4:]]
        elif dest=='group':members=d['group']
        else:
            group=m['ringgroups'][dest[5:]];members=group['members'];sequential=group['strategy']=='sequential'
        condition=' | '.join('"${DIALSTATUS}"="'+st+'"' for st in policy['statuses'])
        q += [' same => n,Set(V43_VM_HIT=0)']
        attempts=[['PJSIP/'+n] for n in members] if sequential else [['PJSIP/'+n for n in members]]
        for attempt in attempts:
            q += [f' same => n,Dial({"&".join(attempt)},{timeout},t)',
                  ' same => n,GotoIf($["${DIALSTATUS}"="ANSWER"]?done)',
                  f' same => n,ExecIf($[{condition}]?Set(V43_VM_HIT=1))']
        q += [' same => n,GotoIf($["${V43_VM_HIT}"="1"]?fallback)',
              ' same => n(done),Hangup()',
              ' same => n(fallback),'+target('box:'+policy['box'])]
    else:q += [' same => n,'+target(dest)]
    q += [' same => n(mail),'+target('box:'+d['group_box'] if d['group_box'] else 'reject'),' same => n(blocked),Hangup(21)']
    return q

def verify_graph(d):
    m=d['modern'];g={}
    for n,x in d['ivrs'].items():g['ivr:'+n]=[x['fallback']]+[t for t in x['digits'].values() if t!='none']
    for n,x in m['ringgroups'].items():g['ring:'+n]=[x['fallback']]
    for n,x in m['queues'].items():g['queue:'+n]=[x['fallback']]
    for n,x in m['schedules'].items():g['time:'+n]=[x['open'],x['closed']]
    for n,x in m['forward'].items():g['ext:'+n]=[x['target']]
    visited=set()
    def walk(v,path):
        if v in path:die('Ciclo di instradamento: '+v)
        if v in visited:return
        for t in g.get(v,[]):walk(t,path|{v})
        visited.add(v)
    for v in g:walk(v,set())
def target(t):
    if t.startswith(('ring:','queue:','time:')):
        k,n=t.split(':',1)
        return 'Goto(v4-'+k+'-'+n+',s,1)'
    return None
def internal(d):
    m=d.get('modern',defaults());q=[]
    for k,kind in [('ringgroups','ring'),('queues','queue'),('schedules','time'),('conferences','conf'),('shortcuts','shortcut')]:
        for n in m[k]:q.append(f'exten => {n},1,Goto(v4-{kind}-{n},s,1)')
    if m['parking']:q += ['include => v4-parking']
    if m['pickup']:q += ['exten => *8,1,Pickup()',' same => n,Hangup()']
    return q
def extension(d,n,target):
    m=d.get('modern',defaults());x=m['forward'].get(n,{})
    mode=x.get('mode','off');dest=x.get('target','reject')
    if mode in ('always','dnd'):return [f'exten => {n},1,'+target(dest)]
    q=[f'exten => {n},1,Dial(PJSIP/{n},25,t)']
    if mode=='unavailable':q += [' same => n,'+target(dest)]
    elif n in d['boxes']:q += [f' same => n,VoiceMail({n}@qv2-mail,u)']
    q += [' same => n,Hangup()'];return q
def contexts(d,target,base):
    m=d.get('modern',defaults());q=[]
    port=9021 if m.get('cell_dtmf') else 9020
    if m.get('cell_mode')=='voice' and m.get('cell_send'):
        q += ['', '[v4-cellular-out]','exten => s,1,NoOp(CELLULAR native outgoing)',
              ' same => n,Set(CELL_RESULT=CHANUNAVAIL)',' same => n,Ringing()',
              f' same => n,AGI({base}/cell_agi.py,out,${{ARG1}})',
              ' same => n,GotoIf($["${CELL_RESULT}"="ACTIVE"]?connected)',
              ' same => n,Set(DIALSTATUS=${CELL_RESULT})',' same => n,Return()',
              f' same => n(connected),Dial(AudioSocket/127.0.0.1:{port}/${{CELL_UUID}}/c(slin16),10)',
              f' same => n,AGI({base}/cell_agi.py,finish,${{CELL_TOKEN}})',
              ' same => n,Set(DIALSTATUS=ANSWER)',' same => n,Return()']
    else:
        q += ['', '[v4-cellular-out]','exten => s,1,NoOp(CELLULAR disabled)',' same => n,Set(DIALSTATUS=CHANUNAVAIL)',' same => n,Return()']
    q += ['', '[v42-cellular-clean]','exten => s,1,NoOp(CELLULAR release)',
          f' same => n,AGI({base}/cell_agi.py,finish,${{ARG1}})',' same => n,Return()']
    if m.get('cell_mode')=='voice' and m.get('cell_receive'):
        q += ['', '[v42-cellular-entry]','exten => _9.,1,Set(CELL_RESULT=NOANSWER)',
              f' same => n,AGI({base}/cell_agi.py,entry,${{EXTEN}})',
              ' same => n,GotoIf($["${CELL_RESULT}"="OK"]?route)',' same => n,Hangup(21)',
              ' same => n(route),Set(CALLERID(num)=${CELL_CALLER})',
              ' same => n,Goto(v4-cellular-in,s,1)',
              '', '[v42-cellular-media]','exten => _9.,1,Set(CELL_RESULT=NOANSWER)',
              f' same => n,AGI({base}/cell_agi.py,accept,${{EXTEN}})',
              ' same => n,GotoIf($["${CELL_RESULT}"="ACTIVE"]?connected)',' same => n,Hangup(38)',
              f' same => n(connected),Dial(AudioSocket/127.0.0.1:{port}/${{CELL_UUID}}/c(slin16),10)',
              f' same => n,AGI({base}/cell_agi.py,finish,${{EXTEN}})',' same => n,Hangup()']
    q += ['', '[v4-cellular-in]']+inbound_screen(d,'CELLULAR',m['cell_in'],target,base)
    for n,x in m['ringgroups'].items():
        q+=['',f'[v4-ring-{n}]','exten => s,1,NoOp(Ring group)']
        if x['strategy']=='parallel':q += [' same => n,Dial('+ '&'.join('PJSIP/'+k for k in x['members'])+','+str(x['timeout'])+',t)']
        else:
            for k in x['members']:q += [f' same => n,Dial(PJSIP/{k},{x["timeout"]},t)']
        q += [' same => n,'+target(x['fallback'])]
    for n,x in m['queues'].items():
        q+=['',f'[v4-queue-{n}]','exten => s,1,Answer()',f' same => n,Queue(qv4-{n},tr,,,{x["timeout"]})',' same => n,'+target(x['fallback'])]
    for n,x in m['schedules'].items():
        q+=['',f'[v4-time-{n}]','exten => s,1,NoOp(Time condition)']
        for day in x['days']:q += [f' same => n,GotoIfTime({x["start"]}-{x["end"]},{day},*,*?open)']
        q += [' same => n,'+target(x['closed']),' same => n(open),'+target(x['open'])]
    for n,x in m['conferences'].items():
        q+=['',f'[v4-conf-{n}]','exten => s,1,Answer()']
        if x['pin']:q += [f' same => n,Authenticate({x["pin"]})']
        q += [f' same => n,ConfBridge({n})',' same => n,Hangup()']
    for n,x in m['shortcuts'].items():q += ['',f'[v4-shortcut-{n}]','exten => s,1,'+target(x['target'])]
    if m.get('record_in') or m.get('record_out'):
        q+=['','[v4-record]','exten => s,1,Set(V4_RECORD=)',f' same => n,AGI({base}/record_guard.py,${{ARG1}},${{ARG2}})',' same => n,GotoIf($["${V4_RECORD}"=""]?done)',' same => n,MixMonitor(${V4_RECORD},B(15))',' same => n(done),Return()']
    return q
def queues(d):
    q=['; Managed by RouterZeni VoIP']
    for n,x in d.get('modern',defaults())['queues'].items():
        q+=['',f'[qv4-{n}]','strategy='+x['strategy'],'timeout=20','retry=3','maxlen=20','joinempty=no','leavewhenempty=yes','ringinuse=no']
        q += ['member => PJSIP/'+k for k in x['members']]
    return '\n'.join(q)+'\n'
def dependencies(d):
    m=d.get('modern',defaults());a={'AGI'} if m['cell_in']!='reject' else set()
    if m.get('cell_mode')=='voice' and (m.get('cell_receive') or m.get('cell_send')):a.update(('AGI','Ringing','Set','Dial'))
    if m['queues']:a.add('Queue')
    if m['schedules']:a.add('GotoIfTime')
    if m['conferences']:a.add('ConfBridge')
    if any(x['pin'] for x in m['conferences'].values()):a.add('Authenticate')
    if m['pickup']:a.add('Pickup')
    if m['parking']:a.update(('Park','ParkedCall'))
    if m.get('record_in') or m.get('record_out'):a.update(('AGI','MixMonitor'))
    if m.get('inbound_vm'):a.add('VoiceMail')
    if any(v.get('mode')=='fallback' for v in m.get('inbound_vm',{}).values()):a.add('ExecIf')
    return sorted(a)
def parking(d):
    if not d.get('modern',defaults())['parking']:return '; Parking disabled\n'
    return ('; RouterZeni managed parking\n[qv4-parking]\nparkext=700\nparkpos=701-709\ncontext=v4-parking\nparkingtime=60\ncomebacktoorigin=yes\n')
def cdr():
    paths=[Path('/var/log/asterisk/cdr-csv/Master.csv'),Path('/ssd/telefonia/cdr/Master.csv')]
    p=next((x for x in paths if x.is_file()),None)
    if not p:return {'available':False,'rows':[]}
    out=[]
    try:
        # Bounded read of the end of the CDR file. Never read arbitrary user paths.
        with p.open('rb') as f:
            size=f.seek(0,2);f.seek(max(0,size-524288));data=f.read().decode('utf-8','replace')
        if size>524288:data=data.split('\n',1)[-1]
        for r in deque(csv.reader(data.splitlines()),maxlen=100):
            if len(r)>=14:out.append(dict(src=r[1][:80],dst=r[2][:80],start=r[9][:32],duration=r[12][:16],result=r[14][:32] if len(r)>14 else ''))
        return {'available':True,'rows':list(reversed(out))}
    except Exception:return {'available':False,'rows':[]}
ROUTERZENI_RELEASE_2
cat > "$D/src/cellular.py" <<'ROUTERZENI_RELEASE_3'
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
ROUTERZENI_RELEASE_3
cat > "$D/src/cell_controller.py" <<'ROUTERZENI_RELEASE_4'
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
ROUTERZENI_RELEASE_4
cat > "$D/src/cell_agi.py" <<'ROUTERZENI_RELEASE_5'
#!/usr/bin/python3
"""AGI adapter; unprivileged Asterisk process, no access to modem or AMI secret."""
import json,re,socket,sys,time,uuid
SOCK='/var/run/telefonia-cellular/control.sock'
def rpc(**args):
    try:
        with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
            s.settimeout(35)
            try:s.connect(SOCK)
            except OSError:return {'result':'DOWN'}
            s.sendall((json.dumps(args)+'\n').encode())
            with s.makefile('rb') as f:return json.loads(f.readline(4096))
    except (OSError,ValueError):return {'result':'UNKNOWN'}
def agi(cmd):
    print(cmd,flush=True)
    if not sys.stdin.readline():raise EOFError
def setvar(k,value):
    agi('SET VARIABLE '+k+' "'+value+'"')
def main():
    env={}
    for l in sys.stdin:
        if not l.strip():break
        k,_,v=l.partition(':');env[k]=v.strip()
    op=sys.argv[1];token=sys.argv[2] if len(sys.argv)>2 else ''
    ch=env.get('agi_channel','')
    if op=='finish':
        rpc(op='finish',token=token);return
    setvar('CELL_RESULT','NOANSWER')
    if op=='out':
        if not re.fullmatch(r'\+?[0-9]{7,15}',token):setvar('CELL_RESULT','CHANUNAVAIL');return
        number=token;token='9'+uuid.uuid4().hex
        # Register token on the channel before starting the remote call.
        setvar('CELL_TOKEN',token)
        agi('EXEC Set CHANNEL(hangup_handler_push)=v42-cellular-clean,s,1('+token+')')
        r=rpc(op='start',token=token,channel=ch,number=number)
        while r.get('result')=='WAIT':
            time.sleep(.5);r=rpc(op='poll',token=token,channel=ch)
        result=r.get('result')
        if result!='ACTIVE':
            rpc(op='finish',token=token)
            setvar('CELL_RESULT','CHANUNAVAIL' if result in ('CHANUNAVAIL','DOWN') else 'NOANSWER');return
    elif op in ('entry','accept'):
        if not re.fullmatch(r'9[0-9a-f]{32}',token):return
        agi('EXEC Set CHANNEL(hangup_handler_push)=v42-cellular-clean,s,1('+token+')')
        r=rpc(op=op,token=token,channel=ch)
        if op=='entry' and r.get('result')=='OK':
            caller=r.get('caller','')
            if not re.fullmatch(r'\+?[0-9]{1,15}',caller):caller=''
            setvar('CELL_CALLER',caller);setvar('CELL_RESULT','OK');return
        if r.get('result')!='ACTIVE':return
    else:return
    try:u=str(uuid.UUID(r['uuid']))
    except (KeyError,ValueError):return
    setvar('CELL_UUID',u);setvar('CELL_RESULT','ACTIVE')
if __name__=='__main__':
    try:main()
    except (EOFError,BrokenPipeError,IndexError):pass
ROUTERZENI_RELEASE_5
cat > "$D/src/cell_media.py" <<'ROUTERZENI_RELEASE_6'
"""Optional DTMF relay; leaves the tested PCM gateway on port 9020 untouched."""
import json,queue,re,shutil,socket,socketserver,struct,subprocess,threading,uuid
from cell_agi import rpc

def exact(s,n):
    data=bytearray()
    while len(data)<n:
        chunk=s.recv(n-len(data))
        if not chunk:raise EOFError
        data.extend(chunk)
    return bytes(data)
def frame(s):
    head=exact(s,3);kind,n=struct.unpack('!BH',head)
    return kind,exact(s,n),head

class Relay(socketserver.BaseRequestHandler):
    def handle(self):
        stop=threading.Event();ast=self.request;gateway=None;monitor=None;workers=[];digits=queue.Queue(16)
        token=''
        def close():
            stop.set()
            for s in (ast,gateway):
                if s:
                    try:s.shutdown(socket.SHUT_RDWR)
                    except OSError:pass
        def forward_audio():
            try:
                while not stop.is_set():
                    kind,body,head=frame(gateway)
                    ast.sendall(head+body)
                    if kind==0:break
            except (OSError,EOFError):pass
            finally:close()
        def send_digits():
            while not stop.is_set():
                try:digit=digits.get(timeout=.2)
                except queue.Empty:continue
                rpc(op='tx-dtmf',token=token,digit=digit)
        def receive_digits():
            # ModemManager emits this signal only when supported by the modem.
            for line in monitor.stdout:
                if stop.is_set():break
                m=re.fullmatch(r'\s*string "([0-9A-D*#])"\s*',line)
                if m:rpc(op='rx-dtmf',token=token,digit=m[1])
        try:
            ast.settimeout(5);kind,body,head=frame(ast)
            if kind!=1 or len(body)!=16:return
            token='9'+uuid.UUID(bytes=body).hex
            r=rpc(op='media-open',token=token)
            if r.get('result')!='OK' or not re.fullmatch(r'\d+',r.get('id','')):return
            gateway=socket.create_connection(('127.0.0.1',9020),timeout=5);gateway.settimeout(None);ast.settimeout(None)
            gateway.sendall(head+body)
            for fn in (forward_audio,send_digits):
                t=threading.Thread(target=fn,daemon=True);t.start();workers.append(t)
            if shutil.which('dbus-monitor'):
                match="type='signal',interface='org.freedesktop.ModemManager1.Call',member='DtmfReceived',path='/org/freedesktop/ModemManager1/Call/"+r['id']+"'"
                try:
                    monitor=subprocess.Popen(['dbus-monitor','--system',match],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True)
                    t=threading.Thread(target=receive_digits,daemon=True);t.start();workers.append(t)
                except OSError:pass
            while not stop.is_set():
                kind,body,head=frame(ast)
                if kind==3:
                    if re.fullmatch(rb'[0-9A-D*#]',body):
                        try:digits.put_nowait(body.decode())
                        except queue.Full:pass
                else:gateway.sendall(head+body)
                if kind==0:break
        except (OSError,EOFError,ValueError):pass
        finally:
            close()
            if monitor:
                monitor.terminate()
                try:monitor.wait(timeout=2)
                except subprocess.TimeoutExpired:monitor.kill();monitor.wait()
            if gateway:gateway.close()
            for t in workers:t.join(timeout=.5)

class Server(socketserver.ThreadingTCPServer):
    daemon_threads=True
    allow_reuse_address=True
def serve():
    try:server=Server(('127.0.0.1',9021),Relay)
    except OSError:return None
    t=threading.Thread(target=server.serve_forever,daemon=True);t.start()
    return server
ROUTERZENI_RELEASE_6
cat > "$D/src/cell-init" <<'ROUTERZENI_RELEASE_7'
#!/bin/sh /etc/rc.common
START=96
STOP=10
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/python3 -u /opt/quectel-voice/voip/cell_controller.py
    procd_set_param respawn 3600 5 5
    procd_set_param term_timeout 20
    procd_set_param stdout 1
    procd_set_param stderr 1
    procd_close_instance
}
ROUTERZENI_RELEASE_7
cat > "$D/src/agi.py" <<'ROUTERZENI_RELEASE_8'
#!/usr/bin/python3
import sys,json,time,re
from pathlib import Path
rt=Path('/opt/quectel-voice/voip/runtime')
def get(n):return json.loads((rt/n).read_text())
def norm(n):
    n=re.sub(r'[\s().-]','',n)
    if n.startswith('00'):n='+'+n[2:]
    if not n.startswith('+') and re.fullmatch(r'[0-9]{6,13}',n):n='+39'+n
    return n if re.fullmatch(r'\+[1-9][0-9]{6,14}',n) else ''
def main():
    env={}
    for l in sys.stdin:
        if not l.strip():break
        k,_,v=l.partition(':');env[k]=v.strip()
    raw=env.get('agi_callerid','').strip()
    try:private=bool(int(env.get('agi_callingpres','0')) & 0x60)
    except ValueError:private=True
    label=raw if not private and re.fullmatch(r'\+?[0-9]{1,18}',raw) else 'Sconosciuto'
    print('SET VARIABLE V43_CALLER_LABEL '+label,flush=True);sys.stdin.readline()
    action='ALLOW'
    try:
        f=get('filter.json');n=norm(env.get('agi_callerid',''))
        if n and n in f['whitelist']:pass
        elif (not n and f['anonymous']) or n in f['blacklist']:action='BLOCK'
        elif f['enabled'] and n:
            cache=get('tellows.json')
            if 0<=time.time()-cache['time']<259200 and cache['numbers'].get(n,0)>=f['score']:
                action={'block':'BLOCK','voicemail':'VM','flag':'ALLOW'}[f['mode']]
                print('SET VARIABLE V3_SPAM 1',flush=True);sys.stdin.readline()
    except Exception:pass
    print('SET VARIABLE V3_ACTION '+action,flush=True);sys.stdin.readline()
if __name__=='__main__':main()
ROUTERZENI_RELEASE_8
cat > "$D/src/record_guard.py" <<'ROUTERZENI_RELEASE_9'
#!/usr/bin/python3
"""SSD-only call recording paths. AGI is unprivileged; root prepares storage on apply."""
import os,sys,re,shutil,time,pwd,stat,tempfile
from pathlib import Path
MOUNT=Path('/ssd')
MIN_FREE=512*1024*1024
def mounted():
    try:return MOUNT.is_dir() and not MOUNT.is_symlink() and any(len(l.split())>1 and l.split()[1]==str(MOUNT) for l in Path('/proc/mounts').read_text().splitlines())
    except OSError:return False
def root():return MOUNT/'chiamate'
def checked_dir(path,mode=0o750):
    path.mkdir(mode=mode,exist_ok=True)
    st=path.lstat()
    if not stat.S_ISDIR(st.st_mode):raise OSError('Cartella non valida o link simbolico: '+str(path))
    return path
def ast_access(path):
    u=pwd.getpwnam('asterisk')
    if os.geteuid()==u.pw_uid:return os.access(path,os.W_OK|os.X_OK)
    pid=os.fork()
    if pid==0:
        try:
            os.initgroups(u.pw_name,u.pw_gid);os.setgid(u.pw_gid);os.setuid(u.pw_uid)
            os._exit(0 if os.access(path,os.W_OK|os.X_OK) else 1)
        except Exception:os._exit(1)
    return os.waitpid(pid,0)[1]==0
def prepare_root():
    if not mounted():raise ValueError('/ssd non montato: registrazione non attivata')
    u=pwd.getpwnam('asterisk')
    d=root()
    # Do not expose contents of the SSD: only grant traversal for a private root-owned mount if necessary.
    st=MOUNT.stat()
    if st.st_uid==0 and st.st_gid==0 and not st.st_mode&0o001 and not st.st_mode&0o060:
        os.chown(MOUNT,0,u.pw_gid);os.chmod(MOUNT,stat.S_IMODE(st.st_mode)|0o010)
    if not d.exists() and not d.is_symlink():
        checked_dir(d,0o750);os.chown(d,u.pw_uid,u.pw_gid);os.chmod(d,0o750)
    else:
        checked_dir(d)
        if not ast_access(d) and d.stat().st_uid==0:
            os.chown(d,u.pw_uid,u.pw_gid);os.chmod(d,0o750)
    if not ast_access(d):raise ValueError('/ssd/chiamate non scrivibile da asterisk')
    if shutil.disk_usage(d).free<MIN_FREE:raise ValueError('Spazio SSD inferiore a 512 MiB')
    return d
def health():
    m=mounted();d=root();out={'mounted':m,'directory':False,'writable':False,'free_mb':None}
    if m:
        try:
            out['free_mb']=shutil.disk_usage(MOUNT).free//(1024*1024)
            out['directory']=d.is_dir() and not d.is_symlink()
            if out['directory']:out['writable']=ast_access(d)
        except (OSError,ValueError,KeyError):pass
    return out
def safe(v,n=42):
    return re.sub(r'[^A-Za-z0-9+._-]','_',v or '')[:n].strip('.') or 'unknown'
def path_for(direction,env,peer='',now=None):
    if direction not in ('income','outcome') or not mounted():return ''
    d=root()
    if not d.is_dir() or d.is_symlink() or not os.access(d,os.W_OK|os.X_OK) or shutil.disk_usage(d).free<MIN_FREE:return ''
    uid=env.get('agi_uniqueid','')
    if not re.fullmatch(r'[A-Za-z0-9._-]{1,100}',uid):return ''
    t=time.localtime() if now is None else now
    day=checked_dir(d/time.strftime('%d%m%Y',t))
    for k in ('income','outcome'):checked_dir(day/k)
    try:private=bool(int(env.get('agi_callingpres','0')) & 0x60)
    except ValueError:private=True
    caller='anonymous' if private else env.get('agi_callerid')
    filename=time.strftime('%H%M%S',t)+'_'+safe(caller)+'_'+safe(peer)+'_'+uid+'.wav'
    path=day/direction/filename
    # Do not overwrite or follow an existing file.
    if path.exists() or path.is_symlink():return ''
    return str(path)
def tag(path,trunk):
    """Last attempted outbound route (not a billing or answer indication)."""
    if not mounted() or not re.fullmatch(r'[A-Za-z0-9_-]{1,28}',trunk):return
    p=Path(path);d=root()
    try:day,k,n=p.relative_to(d).parts
    except ValueError:return
    if day!=time.strftime('%d%m%Y') or k!='outcome' or not re.fullmatch(r'[0-9]{6}_[A-Za-z0-9+._-]+\.wav',n):return
    if any(x.is_symlink() or not x.is_dir() for x in (d,d/day,d/day/k)):return
    fd,tmp=tempfile.mkstemp(prefix='.route-',dir=p.parent)
    try:
        with os.fdopen(fd,'w') as f:f.write(trunk+'\n')
        os.replace(tmp,str(p)+'.trunk')
    finally:
        if os.path.exists(tmp):os.unlink(tmp)
def main():
    os.umask(0o027)
    env={}
    for l in sys.stdin:
        if not l.strip():break
        k,_,v=l.partition(':');env[k]=v.strip()
    try:
        # Legacy context from 4.2 (before first save) keeps the old behavior.
        if len(sys.argv)==4 and sys.argv[1]=='tag':
            tag(sys.argv[2],sys.argv[3]);return
        if len(sys.argv)<2:
            d=MOUNT/'telefonia'/'recordings';uid=env.get('agi_uniqueid','')
            path=str(d/(uid+'.wav')) if mounted() and d.is_dir() and not d.is_symlink() and os.access(d,os.W_OK) and shutil.disk_usage(d).free>=MIN_FREE and re.fullmatch(r'[A-Za-z0-9._-]{1,100}',uid) else ''
        else:path=path_for(sys.argv[1],env,sys.argv[2] if len(sys.argv)>2 else '')
    except (OSError,ValueError):path=''
    if path:
        print('SET VARIABLE V4_RECORD '+path,flush=True);sys.stdin.readline()
if __name__=='__main__':main()
ROUTERZENI_RELEASE_9
cat > "$D/src/archive.py" <<'ROUTERZENI_RELEASE_10'
"""Private archive RPC. No web-root copies, arbitrary paths or public audio URLs."""
import os,stat,re,time,datetime,pwd,grp,shutil,subprocess,base64,json
from contextlib import contextmanager
from pathlib import Path
import record_guard as rg
DIR_FLAGS=os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW
FILE_FLAGS=os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK
NAME=re.compile(r'[0-9]{6}_[A-Za-z0-9+._-]{1,42}_[A-Za-z0-9+._-]{1,42}_[A-Za-z0-9._-]{1,100}\.wav\Z')
CHUNK=32768
MAX_WEB=16*1024*1024
MAX_SCAN=100000
def datekey(s):
    if not isinstance(s,str) or not re.fullmatch(r'[0-9]{8}',s):raise ValueError('Data non valida (GGMMAAAA)')
    return datetime.datetime.strptime(s,'%d%m%Y').date()
def checkname(s):
    if not isinstance(s,str) or not NAME.fullmatch(s):raise ValueError('Nome registrazione non valido')
    return s
def direction(s):
    if s not in ('income','outcome'):raise ValueError('Direzione non valida')
    return s
@contextmanager
def rootfd():
    if not rg.mounted():raise ValueError('SSD non montato')
    m=os.open(rg.MOUNT,DIR_FLAGS)
    try:
        r=os.open('chiamate',DIR_FLAGS,dir_fd=m)
        try:
            if os.fstat(r).st_dev!=os.fstat(m).st_dev:raise ValueError('Archivio su mount inatteso')
            yield r
        finally:os.close(r)
    finally:os.close(m)
@contextmanager
def child(fd,name):
    n=os.open(name,DIR_FLAGS,dir_fd=fd)
    try:
        if os.fstat(n).st_dev!=os.fstat(fd).st_dev:raise ValueError('Mount annidato non gestito')
        yield n
    finally:os.close(n)
def stamp(st):return str(st.st_ino)+':'+str(st.st_size)+':'+str(st.st_mtime_ns)
def regular(fd,name):
    s=os.stat(name,dir_fd=fd,follow_symlinks=False)
    return s if stat.S_ISREG(s.st_mode) and s.st_dev==os.fstat(fd).st_dev and s.st_nlink==1 else None
def trunk_for(fd,n,k):
    if k=='income':
        return n[:-4].split('_',2)[-1].rsplit('_',1)[0]
    try:
        s=regular(fd,n+'.trunk')
        if not s or s.st_size>40:return ''
        x=os.open(n+'.trunk',FILE_FLAGS,dir_fd=fd)
        try:
            q=os.fstat(x)
            if not stat.S_ISREG(q.st_mode) or q.st_nlink!=1 or q.st_dev!=os.fstat(fd).st_dev:return ''
            v=os.read(x,40).decode('ascii').strip()
            return v if re.fullmatch(r'[A-Za-z0-9_-]{1,28}',v) else ''
        finally:os.close(x)
    except (OSError,UnicodeError):return ''
def rows(r,dayfrom=None,dayto=None,direct=''):
    visited=0
    days=[]
    for d in os.listdir(r):
        try:dt=datekey(d)
        except ValueError:continue
        if (dayfrom and dt<dayfrom) or (dayto and dt>dayto):continue
        days.append((dt,d))
    for dt,d in sorted(days,reverse=True):
        try:
            with child(r,d) as day:
                for k in ('income','outcome'):
                    if direct and k!=direct:continue
                    try:
                        with child(day,k) as f:
                            for n in os.listdir(f):
                                visited+=1
                                if visited>MAX_SCAN:raise ValueError('Archivio troppo grande: restringere le date')
                                if not NAME.fullmatch(n):continue
                                try:s=regular(f,n)
                                except OSError:continue
                                if s is not None:yield dt,d,k,n,s,trunk_for(f,n,k)
                    except (OSError,ValueError) as e:
                        if isinstance(e,ValueError) and str(e).startswith('Archivio troppo'):raise
        except OSError:continue
def settings(path):
    if not path.exists():return {'users':[],'retention_days':0}
    d=json.loads(path.read_text())
    return {'users':d.get('users',[]),'retention_days':d.get('retention_days',0)}
def search(args):
    a=args.get('start','');z=args.get('end','');direct=args.get('direction','');query=args.get('query','')
    if not isinstance(query,str) or len(query)>80:raise ValueError('Filtro non valido')
    if direct:direction(direct)
    a=datekey(a) if a else None;z=datekey(z) if z else None
    if a and z and a>z:raise ValueError('Intervallo date invertito')
    page=args.get('page',0)
    if type(page)is not int or not 0<=page<=4000:raise ValueError('Pagina non valida')
    items=[];total=0;size=0;allrows=[]
    with rootfd() as r:
        for dt,d,k,n,s,trunk in rows(r,a,z,direct):
            if query.casefold() not in (n+' '+trunk).casefold():continue
            allrows.append((dt,n,k,d,s,trunk))
            total+=1;size+=s.st_size
    allrows.sort(key=lambda x:(x[0],x[1],x[2]),reverse=True)
    for dt,n,k,d,s,trunk in allrows[page*25:(page+1)*25]:
        parts=n[:-4].split('_',2)
        items.append({'day':d,'direction':k,'name':n,'hour':n[:6],'caller':parts[1] if len(parts)>1 else '', 'peer':parts[2].rsplit('_',1)[0] if len(parts)>2 else '', 'trunk':trunk,'bytes':s.st_size,'stamp':stamp(s),'ready':time.time()-s.st_mtime>45 and s.st_size>44,'web':s.st_size<=MAX_WEB})
    return {'items':items,'total':total,'bytes':size,'page':page,'page_size':25}
def read(args):
    d=args['day'];datekey(d);k=direction(args['direction']);n=checkname(args['name']);off=args['offset']
    if type(off)is not int or off<0:raise ValueError('Offset non valido')
    with rootfd() as r,child(r,d) as day,child(day,k) as f:
        fd=os.open(n,FILE_FLAGS,dir_fd=f)
        try:
            s=os.fstat(fd)
            if not stat.S_ISREG(s.st_mode) or s.st_nlink!=1 or s.st_dev!=os.fstat(f).st_dev or s.st_size>MAX_WEB or s.st_size<=44:raise ValueError('File non disponibile via web; usare SMB')
            if stamp(s)!=args.get('stamp') or time.time()-s.st_mtime<=45 or off>s.st_size:raise ValueError('File ancora in uso o cambiato: aggiornare elenco')
            os.lseek(fd,off,os.SEEK_SET);data=os.read(fd,min(CHUNK,s.st_size-off))
            if stamp(os.fstat(fd))!=stamp(s):raise ValueError('File cambiato durante lettura')
            return {'data':base64.b64encode(data).decode('ascii'),'next':off+len(data),'size':s.st_size,'eof':off+len(data)==s.st_size}
        finally:os.close(fd)
def validate_policy(args):
    days=args.get('retention_days')
    if type(days)is not int or not 0<=days<=3650:raise ValueError('Conservazione: 0 (mai) o 1–3650 giorni')
    users=json.loads(args.get('users','[]')) if isinstance(args.get('users'),str) else args.get('users')
    if not isinstance(users,list) or len(users)>8 or len(set(users))!=len(users):raise ValueError('Massimo 8 utenti SMB distinti')
    for n in users:
        if not isinstance(n,str) or not re.fullmatch(r'[a-z_][a-z0-9_-]{0,31}',n):raise ValueError('Utente non valido')
        u=pwd.getpwnam(n)
        if u.pw_uid<1000 or n in ('root','asterisk'):raise ValueError('Specificare un utente locale SMB non di sistema')
    if users:
        u=pwd.getpwnam(users[0]);g=grp.getgrgid(u.pw_gid)
        if any(x not in users for x in g.gr_mem) or any(x.pw_gid==g.gr_gid and x.pw_name not in users for x in pwd.getpwall()):raise ValueError('Il gruppo primario del primo utente non è privato: scegliere un utente con gruppo dedicato')
    return {'users':users,'retention_days':days}
def apply_access(users):
    # Explicit admin action. Scope: archive root/date/direction and generated WAV only.
    if not shutil.which('setfacl'):raise ValueError('Installare pacchetto acl prima di gestire utenti SMB')
    ast=pwd.getpwnam('asterisk');gid=pwd.getpwnam(users[0]).pw_gid if users else ast.pw_gid
    # Operate on open descriptors, never follow path symlinks.
    def acl(fd,isdir):
        path='/proc/self/fd/'+str(fd)
        def run(*a):subprocess.run(['setfacl',*a,'--',path],pass_fds=(fd,),check=True,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,timeout=5)
        os.fchown(fd,ast.pw_uid,gid);run('-b')
        if isdir:run('-k')
        os.fchmod(fd,(0o2750 if users else 0o2700) if isdir else (0o640 if users else 0o600))
        if users:
            acc='r-x' if isdir else 'r--'
            run('-m',','.join(['u:'+u+':'+acc for u in users]+['g::'+acc,'m::'+acc,'o::---']))
            if isdir:run('-m',','.join(['d:u::rwx','d:g::r-x','d:m::r-x','d:o::---']+['d:u:'+u+':r-x' for u in users]))
    with rootfd() as r:
        acl(r,True)
        for d in os.listdir(r):
            try:datekey(d)
            except ValueError:continue
            with child(r,d) as day:
                acl(day,True)
                for k in ('income','outcome'):
                    try:
                        with child(day,k) as f:
                            acl(f,True)
                            for n in os.listdir(f):
                                if not NAME.fullmatch(n):continue
                                fd=os.open(n,FILE_FLAGS,dir_fd=f)
                                try:
                                    s=os.fstat(fd)
                                    if stat.S_ISREG(s.st_mode) and s.st_nlink==1 and s.st_dev==os.fstat(f).st_dev:acl(fd,False)
                                finally:os.close(fd)
                    except FileNotFoundError:continue
def retention(days,delete=False):
    if not days:return {'count':0,'bytes':0,'deleted':0}
    cutoff=datetime.date.today()-datetime.timedelta(days=days)
    count=size=deleted=0
    with rootfd() as r:
        for dt,d,k,n,s,trunk in rows(r,dayto=cutoff):
            if dt>=cutoff or time.time()-s.st_mtime<86400:continue
            count+=1;size+=s.st_size
            if delete:
                with child(r,d) as day,child(day,k) as f:
                    cur=regular(f,n)
                    if cur and stamp(cur)==stamp(s):
                        os.unlink(n,dir_fd=f);deleted+=1
                        try:
                            if regular(f,n+'.trunk'):os.unlink(n+'.trunk',dir_fd=f)
                        except FileNotFoundError:pass
    return {'count':count,'bytes':size,'deleted':deleted}
ROUTERZENI_RELEASE_10
cat > "$D/src/archive-init" <<'ROUTERZENI_RELEASE_11'
#!/bin/sh /etc/rc.common
START=96
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/python3 -u /opt/quectel-voice/voip/backend.py archive-loop
    procd_set_param respawn 3600 10 5
    procd_set_param stderr 1
    procd_set_param stdout 1
    procd_close_instance
}
ROUTERZENI_RELEASE_11
cat > "$D/src/main.js" <<'ROUTERZENI_RELEASE_12'
'use strict';
'require view';
'require rpc';
'require ui';
/* Telefonia VoIP UI 3.1 — native LuCI, no external assets */
var navItems=[['Panoramica','▦'],['Interni','☎'],['Caselle vocali','✉'],['IVR','▤'],['Trunk SIP','🌐'],['Routing','⇄'],['Antispam','🛡'],['Cellulare','▮'],['Gruppi e code','☎'],['Orari','◷'],['Funzioni PBX','▦'],['Registro','▤'],['Registrazioni','◉'],['Archivio chiamate','▤'],['Manutenzione','⚙'],['Diagnostica','⚙']];
var css=[
'.qv31{--qv-accent:#237bba;--qv-line:rgba(127,140,155,.25);--qv-tint:rgba(35,123,186,.08);--qv-muted:#718096;max-width:1450px;margin:0 auto}',
'.qv31 *{box-sizing:border-box}.qv31 h2,.qv31 h3,.qv31 p{margin:0}.qv31 h2{font-size:clamp(20px,3vw,30px);line-height:1.2}.qv31 h3{font-size:16px;line-height:1.4}',
'.qv31 .qv-hero{display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap;border:1px solid var(--qv-line);border-radius:20px;padding:20px;background:linear-gradient(115deg,rgba(35,123,186,.14),rgba(22,166,156,.07));margin:6px 0 16px}',
'.qv31 .qv-title{display:flex;align-items:center;gap:14px}.qv31 .qv-sub{font-size:12px;opacity:.72;margin-top:5px}.qv31 .qv-icon{display:inline-flex;align-items:center;justify-content:center;flex:none;width:38px;height:38px;border-radius:12px;background:var(--qv-tint);color:var(--qv-accent);font-size:20px;font-weight:600;line-height:1}',
'.qv31 .qv-hero .qv-icon{width:53px;height:53px;border-radius:17px;background:#237bba;color:white;font-size:29px;box-shadow:0 6px 16px #237bba33}',
'.qv31 .qv-nav{display:grid;grid-template-columns:repeat(auto-fit,minmax(115px,1fr));gap:7px;margin:0 0 18px}.qv31 .qv-tab{display:flex;align-items:center;gap:8px;justify-content:center;min-height:44px;border:1px solid var(--qv-line);border-radius:12px;padding:7px 8px;font-size:12px;font-weight:600;background:transparent;color:inherit;cursor:pointer;white-space:normal;text-align:left}',
'.qv31 .qv-tab .qv-icon{width:25px;height:25px;border-radius:8px;font-size:16px}.qv31 .qv-tab:hover{background:var(--qv-tint)}.qv31 .qv-tab.on{background:#237bba;color:white;border-color:#237bba}.qv31 .qv-tab.on .qv-icon{background:#ffffff26;color:white}',
'.qv31 .qv-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,210px),1fr));gap:12px}.qv31 .qv-metrics{grid-template-columns:repeat(auto-fit,minmax(min(100%,165px),1fr));margin-bottom:20px}',
'.qv31 .qv-card,.qv31 .qv-metric,.qv31 .qv-object{border:1px solid var(--qv-line);border-radius:16px;padding:17px;margin:0 0 12px;box-shadow:0 2px 6px #00000008;background:rgba(127,140,155,.025);min-width:0}.qv31 .qv-grid>*{margin:0}.qv31 .qv-card h3{display:flex;align-items:center;gap:9px;margin-bottom:12px}.qv31 .qv-card .cbi-value{padding:10px 0;border-bottom:1px solid rgba(127,140,155,.12)}',
'.qv31 .qv-card .cbi-value:last-child{border-bottom:0}.qv31 .qv-card .cbi-value-field{min-width:0}.qv31 .qv-card .cbi-value-title{font-weight:550}',
'.qv31 input:not([type=checkbox]),.qv31 select,.qv31 textarea{border-radius:9px!important;max-width:100%;min-height:35px}.qv31 input[type=checkbox]{accent-color:#237bba}.qv31 .btn{border-radius:9px!important;white-space:normal;display:inline-flex;align-items:center;justify-content:center;gap:5px;line-height:1.35;max-width:100%}',
'.qv31 .qv-btn-icon{font-size:15px;line-height:1;flex:none}.qv31 .qv-section-title{display:flex;align-items:center;justify-content:space-between;gap:10px;margin:24px 0 10px}.qv31 .qv-section-title h3{font-size:17px}.qv31 .qv-section-title small{opacity:.68}',
'.qv31 .qv-metric-top,.qv31 .qv-object-head{display:flex;align-items:center;gap:10px}.qv31 .qv-metric-top span:last-child{opacity:.8;font-size:12px;font-weight:600}.qv31 .qv-value{font-size:30px;font-weight:700;letter-spacing:-.7px;line-height:1.2;margin:14px 0 4px;font-variant-numeric:tabular-nums}.qv31 .qv-note{font-size:12px;opacity:.72;line-height:1.45;overflow-wrap:anywhere}',
'.qv31 .qv-pill{display:inline-flex;align-items:center;gap:6px;padding:5px 9px;border-radius:99px;background:#64748b20;color:inherit;font-size:11px;font-weight:650;white-space:normal;line-height:1.2}.qv31 .qv-dot{width:8px;height:8px;border-radius:50%;background:currentColor;flex:none}.qv31 .qv-good{background:#0e9f6e18;color:#16865b}.qv31 .qv-bad{background:#dc45451a;color:#c54444}.qv31 .qv-warn{background:#d494181e;color:#a86f12}.qv31 .qv-blue{background:#237bba1a;color:#237bba}',
'.qv31 .qv-bar{height:6px;width:100%;overflow:hidden;border-radius:10px;background:#8293a327;margin-top:12px}.qv31 .qv-bar>span{display:block;height:100%;border-radius:10px;background:#169f6d}.qv31 .qv-object .qv-object-head>div:last-child{min-width:0;flex:1}.qv31 .qv-name{font-weight:700;overflow-wrap:anywhere}.qv31 .qv-object-foot{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:8px;margin-top:15px}',
'.qv31 .qv-path{display:flex;align-items:center;gap:8px;flex-wrap:wrap}.qv31 .qv-hop{display:flex;align-items:center;gap:10px;border:1px solid var(--qv-line);border-radius:12px;padding:10px;min-width:140px;max-width:100%;overflow-wrap:anywhere}.qv31 .qv-arrow{font-size:19px;opacity:.55}',
'.qv31 .qv-msg{padding:12px;border-radius:12px;margin:12px 0;background:var(--qv-tint);border:1px solid var(--qv-line);white-space:pre-wrap}.qv31 .qv-msg:empty{display:none}.qv31 .qv-actions{display:flex;justify-content:flex-end;flex-wrap:wrap;gap:8px;margin:20px 0 8px;padding:12px 0;border-top:1px solid var(--qv-line)}',
'.qv31 .qv-diagnostic{font-family:monospace;font-size:12px;overflow:auto;white-space:pre-wrap;overflow-wrap:anywhere;padding:12px;border-radius:10px;border:1px solid var(--qv-line);background:#8293a312;max-height:420px;user-select:text}.qv31 .qv-chain-row{display:flex;flex-wrap:wrap;gap:8px;align-items:center;padding:8px;margin:6px 0;border:1px solid var(--qv-line);border-radius:10px}.qv31 .qv-chain-row select{flex:1;min-width:120px}',
'@media(prefers-color-scheme:dark){.qv31 .qv-good{color:#55d5a5}.qv31 .qv-bad{color:#ff8585}.qv31 .qv-warn{color:#f6c361}.qv31 .qv-blue{color:#78c7ff}.qv31 .qv-icon{color:#78c7ff}}',
'@media(max-width:600px){.qv31 .qv-hero{padding:14px}.qv31 .qv-nav{grid-template-columns:repeat(2,minmax(0,1fr))}.qv31 .qv-tab{justify-content:flex-start}.qv31 .qv-grid.qv-metrics{grid-template-columns:repeat(2,minmax(0,1fr))}.qv31 .qv-metric{padding:12px}.qv31 .qv-metric .qv-icon{width:30px;height:30px;font-size:17px}.qv31 .qv-value{font-size:25px}.qv31 .qv-card .cbi-value-title,.qv31 .qv-card .cbi-value-field{width:100%;display:block;float:none;text-align:left}.qv31 .qv-card .cbi-value-field{margin:6px 0 0;padding-left:0}.qv31 .qv-actions{justify-content:stretch}.qv31 .qv-actions .btn{flex:1}}'
].join('\n');
function icon(s){return el('span',{'class':'qv-icon','aria-hidden':'true'},s);}
function iconFor(t){if(/^Interno/i.test(t))return '☎';if(/^Casella/i.test(t))return '✉';if(/^IVR/i.test(t))return '▤';if(/^(Ingresso|Uscita|Regola|Gruppo)/i.test(t))return '⇄';if(/^(Filtri|Tellows)/i.test(t))return '🛡';if(/^(qv-|Trunk)/i.test(t))return '🌐';return '⚙';}
function pill(txt,kind){return el('span',{'class':'qv-pill qv-'+(kind||'neutral')},[el('span',{'class':'qv-dot','aria-hidden':'true'}),txt]);}
function metric(sym,caption,value,note,bar){var a=[el('div',{'class':'qv-metric-top'},[icon(sym),el('span',{},caption)]),el('div',{'class':'qv-value'},String(value)),el('div',{'class':'qv-note'},note)];if(bar!=null)a.push(el('div',{'class':'qv-bar','role':'progressbar','aria-label':caption,'aria-valuenow':String(bar),'aria-valuemin':'0','aria-valuemax':'100'},el('span',{style:'width:'+Math.max(0,Math.min(100,bar))+'%'})));return el('div',{'class':'qv-metric'},a);}
function objectTile(sym,title,subtitle,state,kind,foot){return el('div',{'class':'qv-object'},[el('div',{'class':'qv-object-head'},[icon(sym),el('div',{},[el('div',{'class':'qv-name'},title),el('div',{'class':'qv-note'},subtitle)])]),el('div',{'class':'qv-object-foot'},[pill(state,kind),el('span',{'class':'qv-note'},foot||'')])]);}
function section(title,detail){return el('div',{'class':'qv-section-title'},[el('h3',{},title),el('small',{},detail||'')]);}
function listCount(s){return String(s||'').split(/\r?\n/).filter(function(x){return x.trim()&&!/^\s*#/.test(x);}).length;}
function deepCopy(o){return JSON.parse(JSON.stringify(o));}
function statusModel(s){
 var m={online:/\bAsterisk\s+\d+\.\d+/i.test(s.version||''),version:((s.version||'').match(/\bAsterisk\s+([\w.\-]+)/i)||[])[1]||'',eps:Object.create(null),contacts:Object.create(null),regs:Object.create(null),calls:null,channels:null};
 var x;
 (s.endpoints||'').split(/\r?\n/).forEach(function(line){
  var e=line.match(/^\s*Endpoint:\s+(\S+)\s+(.+?)\s+(\d+)\s+of\s+\S+/);
  if(e&&e[1][0]!=='<')m.eps[e[1].split('/')[0]]={state:e[2].trim(),channels:Number(e[3])};
 });
 (s.contacts||'').split(/\r?\n/).forEach(function(line){
  var c=line.match(/^\s*Contact:\s+([^/\s]+)\/\S+\s+\S+\s+(Avail|Unavail|Unknown|NonQual|Created|Removed)\s+(\S+)/i);
  if(c){var key=c[1],v={state:c[2].toLowerCase(),rtt:/^\d+(?:\.\d+)?$/.test(c[3])?Number(c[3]):null};if(!m.contacts[key])m.contacts[key]=[];m.contacts[key].push(v);}
 });
 (s.registrations||'').split(/\r?\n/).forEach(function(line){
  var r=line.match(/^\s*([^/\s]+)\/sip(?:s)?:\S+\s+\S+\s+(Registered|Unregistered|Rejected|Stopped|Trying|Failed|Unknown)\b/i);
  if(r)m.regs[r[1]]=r[2].toLowerCase();
 });
 x=(s.channels||'').match(/\b(\d+)\s+active calls?\b/i);if(x)m.calls=Number(x[1]);
 x=(s.channels||'').match(/\b(\d+)\s+active channels?\b/i);if(x)m.channels=Number(x[1]);
 return m;
}
function internalStatus(m,n){
 var e=m.eps[n],cs=m.contacts[n]||[],avail=cs.filter(function(c){return c.state==='avail';});
 if(!m.online)return {text:'Non verificato',kind:'neutral',up:false,foot:''};
 if(!e)return {text:'Non rilevato',kind:'neutral',up:false,foot:''};
 if(e.channels>0||/^(in use|busy|ringing|on hold)/i.test(e.state))return {text:/ringing/i.test(e.state)?'Squilla':'In chiamata',kind:'blue',up:true,foot:e.channels+' canali'};
 if(avail.length||/^not in use$/i.test(e.state))return {text:'Disponibile',kind:'good',up:true,foot:avail.length&&avail[0].rtt!=null?Math.round(avail[0].rtt)+' ms':''};
 if(/unavailable|invalid/i.test(e.state))return {text:'Non disponibile',kind:'bad',up:false,foot:''};
 if(cs.some(function(c){return c.state==='nonqual';}))return {text:'Registrato · non qualificato',kind:'warn',up:false,foot:''};
 return {text:'Stato non verificato',kind:'neutral',up:false,foot:''};
}
function trunkStatus(m,n,x){
 var cs=m.contacts[n+'-aor']||[],av=cs.filter(function(c){return c.state==='avail';}),reg=m.regs[n+'-reg'],e=m.eps[n],foot=av.length&&av[0].rtt!=null?Math.round(av[0].rtt)+' ms':'';
 if(e&&e.channels)foot+=(foot?' · ':'')+e.channels+' canali';
 if(!m.online)return {text:'Non verificato',kind:'neutral',up:false,foot:''};
 if(x.registration){
  if(reg==='registered')return {text:cs.length&&!av.length&&cs.some(function(c){return c.state==='unavail';})?'Registrato · contatto KO':'Registrato',kind:cs.length&&!av.length&&cs.some(function(c){return c.state==='unavail';})?'warn':'good',up:!(cs.length&&!av.length&&cs.some(function(c){return c.state==='unavail';})),registered:true,foot:foot};
  if(reg)return {text:({rejected:'Rifiutato',unregistered:'Non registrato',stopped:'Fermo',trying:'In registrazione',failed:'Errore',unknown:'Non verificato'})[reg]||reg,kind:reg==='trying'?'warn':'bad',up:false,foot:foot};
  return {text:'Registrazione non rilevata',kind:'neutral',up:false,foot:foot};
 }
 if(av.length)return {text:'Raggiungibile',kind:'good',up:true,foot:foot};
 return {text:cs.some(function(c){return c.state==='unavail';})?'Non raggiungibile':'Senza registrazione · non verificato',kind:cs.some(function(c){return c.state==='unavail';})?'bad':'neutral',up:false,foot:foot};
}

var api = {};
['config','status','sync','cellstatus','cdr'].forEach(function(n) {api[n]=rpc.declare({object:'luci.telefoniavoip',method:n,expect:{'':{}}});});
api.save=rpc.declare({object:'luci.telefoniavoip',method:'save',params:['revision','payload'],expect:{'':{}}});
function el(t,a,c){return E(t,a||{},c==null?[]:c);}
function button(t,fn,cls){var sym=/^Aggiungi/.test(t)?'+':/^Rimuovi/.test(t)?'−':/^Salva/.test(t)?'✓':/^Ricarica|^Aggiorna|^Sincronizza/.test(t)?'↻':'';return el('button',{'class':'btn '+(cls||''),'type':'button','click':fn},sym?[el('span',{'class':'qv-btn-icon','aria-hidden':'true'},sym),t]:t);}
function label(t,node){return el('div',{'class':'cbi-value'},[el('label',{'class':'cbi-value-title'},t),el('div',{'class':'cbi-value-field'},node)]);}
function input(o,k,type,placeholder){var attrs={type:type||'text',value:o[k]==null?'':o[k],placeholder:placeholder||'',class:'cbi-input-text',input:function(e){o[k]=type==='number'?Number(e.target.value):e.target.value;}};return el('input',attrs);}
function check(o,k){var node=el('input',{type:'checkbox',change:function(e){o[k]=e.target.checked;}});node.checked=!!o[k];return node;}
function area(o,k){return el('textarea',{rows:5,style:'width:100%;max-width:560px',input:function(e){o[k]=e.target.value;}},o[k]||'');}
function select(o,k,choices,cb){var v=o[k]||'',s=el('select',{class:'cbi-input-select',change:function(e){o[k]=e.target.value;if(cb)cb();}},choices.map(function(x){return el('option',{value:x[0]},x[1]);}));s.value=v;return s;}
function card(title,children,sym){return el('div',{'class':'qv-card'},[el('h3',{},[icon(sym||iconFor(title)),title])].concat(children));}
function pairs(o){return Object.keys(o).map(function(k){return [k,k+' — '+o[k].name];});}
function alert(t){ui.addNotification(null,el('p',{},t));}
/* V4.1: cellular trunk, modern PBX controls, no new LuCI menu. */
function cellTrunk(s){
 if(s.mode!=='voice')return {text:'SIM dati · failover',kind:'warn'};
 if(!s.outgoing)return {text:'Uscita disabilitata',kind:'neutral'};
 if(s.phase&&s.phase!=='idle')return {text:'Occupato',kind:'blue'};
 return s.voice_available?{text:'Disponibile',kind:'good'}:{text:'Non pronto · failover',kind:'warn'};
}
function vmFields(self,source){
 var m=self.d.modern;
 if(!m.inbound_vm)m.inbound_vm={};
 if(!m.inbound_vm[source])m.inbound_vm[source]={mode:'off',box:'',timeout:25,statuses:['NOANSWER','BUSY','CHANUNAVAIL','CONGESTION']};
 var v=m.inbound_vm[source],boxes=[['','Seleziona casella']].concat(pairs(self.d.boxes));
 var a=[label('Segreteria per sorgente',select(v,'mode',[['off','Regole della destinazione'],['fallback','Su condizione'],['always','Sempre / immediata']],function(){self.draw();}))];
 if(v.mode!=='off')a.push(label('Casella',select(v,'box',boxes)));
 if(v.mode==='fallback'){
  a.push(label('Tempo di squillo per tentativo (s)',input(v,'timeout','number')));
  a.push(label('Condizioni di intervento',multi(v,'statuses',[['NOANSWER','Mancata risposta'],['BUSY','Occupato'],['CHANUNAVAIL','Non raggiungibile'],['CONGESTION','Congestione']])));
  a.push(el('p',{'class':'qv-note'},'Si applica a interni e gruppi di squillo; prevale sulla deviazione o segreteria del singolo interno. IVR, code e orari mantengono le rispettive regole.'));
 }
 return a;
}
function componentPanel(self){
 var s=self.cellState||{},a=self.stat.components||{},disk=self.stat.storage||{};
 var tiles=[['Modem',s.modem],['Registrazione rete',s.registration?(/home|roaming/i.test(s.registration)):null],['USB Audio 16 kHz',s.alsa],['Gateway audio :9020',s.audio_gateway],['Controller',s.controller],['PCM pronto',s.ready],['AMI :5038',s.ami],['Relay :9021',s.dtmf_proxy],['Monitor D-Bus DTMF',s.dtmf_monitor],['SSD montato',disk.mounted],['Cartella registrazioni',disk.writable]];
 Object.keys(a).forEach(function(n){tiles.push([n.replace(/_/g,' '),a[n]]);});
 var list=tiles.map(function(x){return objectTile('⚙',x[0],'',x[1]===true?'Disponibile':x[1]===false?'Non disponibile':'Non verificato',x[1]===true?'good':x[1]===false?'warn':'neutral','');});
 list.push(objectTile('▮','IMS / VoLTE',s.technology||'',s.ims||'Non verificato','neutral',s.reason||''));
 return card('Monitor componenti',[el('div',{'class':'qv-grid'},list)],'⚙');
}
function liveCalls(self){
 var rows=(self.stat.live_calls||'').split(/\r?\n/).map(function(l){return l.split('!');}).filter(function(r){return r.length>=7&&/^(PJSIP|Local|AudioSocket)\//.test(r[0]);});
 if(!rows.length)return card('Canali telefonici attivi',[el('p',{'class':'qv-note'},'Nessun canale rilevato o stato non disponibile.')],'↔');
 var table=el('table',{'class':'table'},[el('tr',{},['Canale','Contesto','Stato','Applicazione','Chiamante'].map(function(t){return el('th',{},t);}))]);
 rows.forEach(function(r){var ch=r[0];if(ch.indexOf('Local/')===0)ch='Local (ponte)';table.appendChild(el('tr',{},[ch,r[1],r[4],r[5],r[7]||'—'].map(function(v){return el('td',{},v);})) );});
 return card('Canali telefonici attivi',[el('div',{'style':'overflow:auto'},table)],'↔');
}
function recordingHealth(self){
 var disk=self.stat.storage||{};
 return [pill(disk.mounted?'SSD montato':'SSD non montato / non verificato',disk.mounted?'good':'warn'),' ',pill(disk.writable?'Archivio scrivibile':'Archivio non ancora pronto',disk.writable?'good':'warn'),' ',String(disk.free_mb==null?'':disk.free_mb+' MiB liberi')];
}
function recordingPanel(self){
 var m=self.d.modern;
 self.recLive=el('div',{},recordingHealth(self));
 return [card('Registrazione chiamate esterne',[label('Chiamate in ingresso',check(m,'record_in')),label('Chiamate in uscita',check(m,'record_out')),label('Archivio',el('code',{},'/ssd/chiamate/GGMMAAAA/income · outcome')),
 el('p',{'class':'qv-note'},'Cartella principale creata al salvataggio se SSD montato; data e due sottocartelle create alla prima chiamata registrata del giorno. WAV con ora, chiamante, destinazione/sorgente e ID univoco. Audio misto, avviso acustico periodico. Informare i partecipanti prima della registrazione e definire una politica di conservazione. Il sistema non registra sull’overlay.'),
 self.recLive],'◉')];
}
function archiveRPC(n,params){api[n]=rpc.declare({object:'luci.telefoniavoip',method:n,params:params,expect:{'':{}}});}
archiveRPC('archive_list',['start','end','direction','query','page']);
archiveRPC('archive_read',['day','direction','name','stamp','offset']);
archiveRPC('archive_policy',[]);
archiveRPC('archive_save',['users','retention_days','apply_access']);
archiveRPC('archive_preview',['retention_days']);
archiveRPC('archive_cleanup',[]);
function checkedResult(r){if(!r||r.error)throw Error(r&&r.error||'Risposta non disponibile');return r;}
function humanSize(n){return n>=1048576?(n/1048576).toFixed(1)+' MiB':Math.ceil(n/1024)+' KiB';}
function archiveLoad(self,page){
 var f=self.archiveFilter; if(!f||self.archiveBusy)return;
 self.archiveBusy=true;self.archiveMessage='Ricerca…';
 return api.archive_list(f.start,f.end,f.direction,f.query,page).then(checkedResult).then(function(r){self.archiveData=r;self.archiveMessage='';}).catch(function(e){self.archiveMessage=e.message;}).finally(function(){self.archiveBusy=false;if(self.tab==='Archivio chiamate')self.draw();});
}
function archiveRelease(self){if(self.archiveURL){URL.revokeObjectURL(self.archiveURL);self.archiveURL=null;}self.archiveMedia=null;}
async function archiveFile(self,row,download){
 if(self.archiveTransfer)return;self.archiveTransfer=true;archiveRelease(self);self.archiveMessage='Caricamento…';self.draw();
 try{
  var offset=0,parts=[];
  while(offset<row.bytes){
   if(self.tab!=='Archivio chiamate')throw Error('Trasferimento interrotto');
   var r=checkedResult(await api.archive_read(row.day,row.direction,row.name,row.stamp,offset));
   if(r.next<=offset||r.size!==row.bytes)throw Error('File cambiato durante la lettura');
   var raw=atob(r.data),part=new Uint8Array(raw.length);for(var i=0;i<raw.length;i++)part[i]=raw.charCodeAt(i);
   parts.push(part);offset=r.next;self.archiveMessage='Caricamento '+Math.round(100*offset/row.bytes)+'%';
   if(self.archiveProgress)self.archiveProgress.textContent=self.archiveMessage;
  }
  self.archiveURL=URL.createObjectURL(new Blob(parts,{type:'audio/wav'}));
  self.archiveMedia={name:row.name,url:self.archiveURL};self.archiveMessage='';
  if(download){var a=document.createElement('a');a.href=self.archiveURL;a.download=row.name;a.click();}
 }catch(e){self.archiveMessage=e.message;}
 finally{self.archiveTransfer=false;if(self.tab==='Archivio chiamate')self.draw();}
}
function archivePanel(self){
 var f=self.archiveFilter||(self.archiveFilter={start:'',end:'',direction:'',query:''}),r=self.archiveData||{items:[],total:0,bytes:0,page:0,page_size:25};
 self.archiveProgress=el('p',{'class':'qv-note','role':'status'},self.archiveMessage||'');
 var filter=card('Cerca chiamate registrate',[label('Dal giorno (GGMMAAAA)',input(f,'start')),label('Al giorno (GGMMAAAA)',input(f,'end')),label('Direzione',select(f,'direction',[['','Tutte'],['income','Ingresso'],['outcome','Uscita']])),label('Numero, trunk o nome file',input(f,'query')),button('Cerca / aggiorna',function(){archiveLoad(self,0);}),self.archiveProgress],'◉');
 var rows=[el('tr',{},['Data e ora','Direzione','Chiamante','Sorgente / destinazione','Trunk','Dimensione','Azioni'].map(function(t){return el('th',{},t);}))];
 (r.items||[]).forEach(function(x){
  var enabled=x.ready&&x.web,play=button('Ascolta',function(){archiveFile(self,x,false);}),dl=button('Scarica',function(){archiveFile(self,x,true);});play.disabled=dl.disabled=!enabled||self.archiveTransfer;
  rows.push(el('tr',{},[el('td',{},x.day.slice(0,2)+'/'+x.day.slice(2,4)+'/'+x.day.slice(4)+' '+x.hour.slice(0,2)+':'+x.hour.slice(2,4)+':'+x.hour.slice(4)),el('td',{},x.direction==='income'?'Ingresso':'Uscita'),el('td',{},x.caller),el('td',{},x.peer),el('td',{},x.trunk||'—'),el('td',{},humanSize(x.bytes)),el('td',{},enabled?[play,' ',dl]:[pill(x.web?'In uso / non pronto':'Usa SMB','warn')])]));
 });
 var prev=button('← Precedente',function(){archiveLoad(self,r.page-1);}),next=button('Successiva →',function(){archiveLoad(self,r.page+1);});prev.disabled=r.page===0;next.disabled=(r.page+1)*25>=r.total;
 var a=[filter,card('Archivio',[el('div',{'class':'qv-grid'},[metric('◉','Registrazioni trovate',r.total,humanSize(r.bytes)),metric('▤','Pagina',r.page+1,'25 risultati per pagina')]),el('div',{style:'overflow:auto'},el('table',{'class':'table'},rows)),el('div',{},[prev,' ',next]),el('p',{'class':'qv-note'},'File fino a 16 MiB via LuCI; per file più grandi usare SMB. Il file deve essere stabile da almeno 45 secondi. Trunk in uscita: ultimo tentativo di routing; per registrazioni precedenti non disponibile.')],'▤')];
 if(self.archiveMedia)a.push(card('Riproduzione',[el('p',{},self.archiveMedia.name),el('audio',{controls:'controls',src:self.archiveMedia.url,style:'width:100%'}),button('Chiudi riproduzione',function(){archiveRelease(self);self.draw();})],'♫'));
 return a;
}
function archivePolicyLoad(self){
 return api.archive_policy().then(checkedResult).then(function(r){self.archivePolicy=r;self.archiveForm={users:(r.policy.users||[]).join(', '),retention_days:r.policy.retention_days,apply_access:false};self.archivePolicyMessage='';}).catch(function(e){self.archivePolicyMessage=e.message;}).then(function(){if(self.tab==='Manutenzione')self.draw();});
}
function archivePolicyPanel(self){
 var o=self.archiveForm||(self.archiveForm={users:'',retention_days:0,apply_access:false}),r=self.archivePolicy||{},last=r.last||{},a=[];
 function message(s){self.archivePolicyMessage=s;self.draw();}
 function action(p){p.then(checkedResult).then(function(x){message('Registrazioni: '+x.count+' · '+humanSize(x.bytes)+' · eliminate: '+(x.deleted||0));}).catch(function(e){message(e.message);});}
 a.push(card('Accesso SMB e conservazione',[pill(r.acl_available?'ACL disponibili':'ACL non verificate',r.acl_available?'good':'warn'),label('Utenti SMB (separati da virgola)',input(o,'users')),label('Applica anche i permessi ai file esistenti',check(o,'apply_access')),el('p',{'class':'qv-note'},'Gli utenti devono esistere già in OpenWrt/Samba. Il primo deve avere un gruppo primario privato. Accesso in sola lettura. Non cambia la configurazione Samba; senza conferma lascia intatti i permessi esistenti. Lista vuota + conferma rimuove l’accesso SMB al solo archivio.'),label('Conservazione giorni (0 = illimitata)',input(o,'retention_days','number')),el('p',{'class':'qv-note'},'Se maggiore di zero, abilita la cancellazione automatica delle registrazioni scadute. Il servizio salta la pulizia se Asterisk ha chiamate attive o SSD non montato.'),button('Salva politica archivio',function(){
  if(o.apply_access&&!confirm('Applicare nuovi utenti e permessi a tutte le registrazioni?'))return;
  if(o.retention_days>0&&!confirm('Abilitare eliminazione automatica definitiva dopo '+o.retention_days+' giorni?'))return;
  var users=o.users.split(/[,\s]+/).filter(Boolean);
  api.archive_save(JSON.stringify(users),o.retention_days,o.apply_access).then(checkedResult).then(function(){archivePolicyLoad(self);}).catch(function(e){message(e.message);});
 }),button('Ricarica politica',function(){archivePolicyLoad(self);})],'⚙'));
 a.push(card('Pulizia archivio',[el('p',{},last.time?'Ultima pulizia: '+new Date(last.time*1000).toLocaleString()+' · '+last.deleted+' file':'Nessuna pulizia eseguita'),button('Anteprima file scaduti',function(){action(api.archive_preview(o.retention_days));}),button('Esegui pulizia ora',function(){if(confirm('Eliminare definitivamente i file scaduti secondo la politica salvata?'))action(api.archive_cleanup());},'cbi-button-negative'),el('p',{'class':'qv-note','role':'status'},self.archivePolicyMessage||'')],'⚙'));
 return a;
}
function cellDash(self){
 var s=self.cellState||{},t=cellTrunk(s),phase=({idle:'Libero',ringing:'Squilla',dialing:'In uscita',active:'In chiamata',cleanup:'Chiusura'})[s.phase]||'—';
 return card('Rete cellulare — RM502Q-GL',[
 el('div',{'class':'qv-grid'},[
 metric('🌐','Operatore',s.operator||'—',s.technology||'Rete non verificata'),
 metric('▮','Segnale',s.signal==null?'—':s.signal+'%',s.registration||'Stato non verificato',s.signal==null?null:s.signal),
 metric('☎','Trunk CELLULAR',s.mode==='voice'?'Voce + dati':'SIM dati',t.text),
 metric('↔','Chiamate modem',s.calls==null?'—':s.calls,phase)]),
 button('Apri Cellulare',function(){self.tab='Cellulare';self.draw();cellRefresh(self);})
 ],'▮');
}
function cellRefresh(self){
 if(self.cellPending)return Promise.resolve();
 self.cellPending=true;
 return api.cellstatus().then(function(s){self.cellState=s&&!s.error?s:{};}).catch(function(){self.cellState={};}).then(function(){
 self.cellPending=false;if(self.root&&self.root.isConnected)self.updateLive();
 });
}
function cellPanel(self){
 var s=self.cellState||{},m=self.d.modern;
 function stat(ok){return pill(ok?'Disponibile':'Non verificato',ok?'good':'neutral');}
 self.cellLive=el('div',{},[cellDash(self),componentPanel(self)]);
 return [self.cellLive,
 card('Configurazione cellulare',[
 label('Modalità SIM',select(m,'cell_mode',[['data','Solo dati (nessuna chiamata automatica)'],['voice','Dati + fonia cellulare']])),
 label('Chiamate entranti',check(m,'cell_receive')),label('Chiamate uscenti',check(m,'cell_send')),
 label('Ripristino PCM USB automatico',check(m,'cell_auto_pcm')),
 label('Relay DTMF cellulare (sperimentale)',check(m,'cell_dtmf')),
 label('Monitor DTMF modem',stat(s.dtmf_monitor)),
 label('Timeout chiamata (15–90 s)',input(m,'cell_timeout','number')),
 button('Configura destinazione ingresso e segreteria',function(){self.tab='Routing';self.draw();}),
 el('p',{'class':'qv-note'},'Il modem gestisce una chiamata alla volta. Configurare CELLULAR come primario o fallback in Routing. La modalità dati non effettua chiamate. Non usare il test 602 durante una sessione automatica.'),
 button('Configura priorità in uscita',function(){self.tab='Routing';self.draw();}),
 el('p',{'class':'qv-note'},'Le impostazioni diventano operative con Salva e applica. DTMF cellulare: da collaudare.')
 ],'⇄')];
}
function addService(self,k,make){
 var id=prompt('Numero servizio (3–6 cifre)');
 if(!id)return;
 if(!/^[1-9][0-9]{2,5}$/.test(id)||Object.prototype.hasOwnProperty.call(self.d.modern[k],id)){alert('Numero non valido o già presente');return;}
 self.d.modern[k][id]=make(id);self.draw();
}
function rmService(self,k,n){if(confirm('Rimuovere '+n+'? Verificare anche i riferimenti di routing.')){delete self.d.modern[k][n];self.draw();}}
function multi(o,k,choices){
 var box=el('div',{'style':'display:flex;flex-wrap:wrap;gap:12px'});
 choices.forEach(function(a){var ck=el('input',{type:'checkbox',change:function(e){if(e.target.checked&&o[k].indexOf(a[0])<0)o[k].push(a[0]);else if(!e.target.checked)o[k]=o[k].filter(function(v){return v!==a[0];});}});ck.checked=o[k].indexOf(a[0])>=0;box.appendChild(el('label',{style:'display:inline-flex;align-items:center;gap:5px'},[ck,a[1]]));});return box;
}
function modernPanel(self,tab){
 var m=self.d.modern,ext=pairs(self.d.ext),tar=self.targets(false),a=[],fallback=function(x){return label('Fallback',select(x,'fallback',tar));};
 function add(k,title,make){a.push(button(title,function(){addService(self,k,make);},'cbi-button-add'));}
 function remove(k,n){return button('Rimuovi',function(){rmService(self,k,n);},'cbi-button-negative');}
 function nameField(x){return label('Nome',input(x,'name'));}
 if(tab==='Gruppi e code'){
  add('ringgroups','Aggiungi gruppo',function(n){return {name:'Gruppo '+n,members:[],strategy:'parallel',timeout:25,fallback:'reject'};});
  Object.keys(m.ringgroups).forEach(function(n){var x=m.ringgroups[n];a.push(card('Gruppo '+n,[nameField(x),label('Interni',multi(x,'members',ext)),label('Strategia',select(x,'strategy',[['parallel','Simultaneo'],['sequential','Sequenziale']])),label('Timeout per tentativo (s)',input(x,'timeout','number')),fallback(x),remove('ringgroups',n)],'☎'));});
  add('queues','Aggiungi coda ACD',function(n){return {name:'Coda '+n,members:[],strategy:'ringall',timeout:60,fallback:'reject'};});
  Object.keys(m.queues).forEach(function(n){var x=m.queues[n];a.push(card('Coda '+n,[nameField(x),label('Agenti statici',multi(x,'members',ext)),label('Strategia',select(x,'strategy',[['ringall','Tutti'],['rrmemory','Round robin'],['leastrecent','Meno recente'],['fewestcalls','Meno chiamate']])),label('Timeout totale (s)',input(x,'timeout','number')),fallback(x),remove('queues',n)],'▤'));});
 }
 if(tab==='Orari'){
  add('schedules','Aggiungi fascia oraria',function(n){return {name:'Orario '+n,days:['mon','tue','wed','thu','fri'],start:'08:00',end:'18:00',open:'reject',closed:'reject'};});
  Object.keys(m.schedules).forEach(function(n){var x=m.schedules[n];a.push(card('Orario '+n,[nameField(x),label('Giorni',multi(x,'days',[['mon','Lun'],['tue','Mar'],['wed','Mer'],['thu','Gio'],['fri','Ven'],['sat','Sab'],['sun','Dom']])),label('Inizio (HH:MM)',input(x,'start','time')),label('Fine (HH:MM)',input(x,'end','time')),label('Aperto',select(x,'open',tar)),label('Chiuso',select(x,'closed',tar)),remove('schedules',n)],'◷'));});
 }
 if(tab==='Funzioni PBX'){
  add('conferences','Aggiungi conferenza',function(n){return {name:'Conferenza '+n,pin:''};});
  Object.keys(m.conferences).forEach(function(n){var x=m.conferences[n];a.push(card('Conferenza '+n,[nameField(x),label('PIN opzionale',input(x,'pin','password',x.pin_set?'Invariato se vuoto':'6–12 cifre')),el('p',{'class':'qv-note'},'Accesso solo dalla numerazione interna.'),remove('conferences',n)],'▦'));});
  add('shortcuts','Aggiungi numero breve',function(n){return {name:'Scorciatoia '+n,target:'reject'};});
  Object.keys(m.shortcuts).forEach(function(n){var x=m.shortcuts[n];a.push(card('Numero breve '+n,[nameField(x),label('Destinazione',select(x,'target',tar)),remove('shortcuts',n)],'↪'));});
  a.push(card('Deviazioni e DND',Object.keys(self.d.ext).map(function(n){
   if(!m.forward[n])m.forward[n]={mode:'off',target:'reject'};var x=m.forward[n],t=tar.filter(function(y){return y[0]==='reject'||y[0].indexOf('box:')===0||(y[0].indexOf('ext:')===0&&y[0]!=='ext:'+n);});
   return el('div',{'class':'qv-card'},[el('h3',{},'Interno '+n),label('Modalità',select(x,'mode',[['off','Disattivata'],['always','Sempre'],['unavailable','Non risponde / indisponibile'],['dnd','Non disturbare']])),label('Destinazione',select(x,'target',t))]);
  }),'☎'));
  a.push(card('Servizi avanzati',[label('Pickup interno (*8)',check(m,'pickup')),label('Parcheggio 700, recupero 701–709',check(m,'parking')),label('Interni senza chiamate esterne',multi(m,'restricted',ext)),button('Configura registrazioni',function(){self.tab='Registrazioni';self.draw();})],'⚙'));
 }
 return a;
}
function cdrPanel(self){
 var a=[button('Aggiorna registro',function(){loadCDR(self);})],data=self.cdrData;
 if(!data||!data.available){a.push(el('p',{'class':'qv-note'},'Registro CDR CSV non disponibile. Verificare il modulo cdr_csv e il percorso dei log.'));return a;}
 var table=el('table',{'class':'table'},[el('tr',{},['Data','Origine','Destinazione','Durata','Esito'].map(function(t){return el('th',{},t);}))]);
 (data.rows||[]).forEach(function(r){table.appendChild(el('tr',{},[r.start,r.src,r.dst,r.duration+' s',r.result].map(function(v){return el('td',{},v);})));});
 a.push(el('div',{'style':'overflow:auto'},table));return a;
}
function loadCDR(self){return api.cdr().then(function(r){self.cdrData=r;}).catch(function(){self.cdrData=null;}).then(function(){if(self.tab==='Registro')self.draw();});}

return view.extend({
 load:function(){return Promise.all([api.config(),api.status().catch(function(){return {error:'Stato non disponibile'};})]);},
 render:function(r){
  if(r[0].error||!r[0].config)return el('div',{},r[0].error||'Backend non disponibile');
  var self=this;self.data=r[0];self.d=deepCopy(r[0].config);self.stat=r[1]||{};self.tab='Panoramica';self.busy=false;self.lastStatus=Date.now();self.statusError=!!self.stat.error;
  self.content=el('div');self.info=el('div',{'class':'qv-msg','role':'status'});self.saveBtn=button('Salva e applica',function(){self.persist();},'cbi-button-positive');
  self.nav=el('nav',{'class':'qv-nav','aria-label':'Telefonia VoIP'});
  self.live=el('div',{'class':'qv-note','aria-live':'polite'});
  self.root=el('div',{'class':'qv31'},[el('style',{},css),el('div',{'class':'qv-hero'},[el('div',{'class':'qv-title'},[icon('☎'),el('div',{},[el('h2',{},'Telefonia VoIP'),el('div',{'class':'qv-sub'},'RouterZeni · Telefonia VoIP 4.4')])]),self.live]),self.nav,self.info,self.content,el('div',{'class':'qv-actions'},[button('Ricarica dati',function(){if(confirm('Scartare le modifiche locali?'))location.reload();}),self.saveBtn])]);
  self.draw();
  if(['queued','working'].indexOf((self.data.job||{}).state)>=0){self.busy=true;self.saveBtn.disabled=true;self.poll();}
  self.scheduleStatus();
  cellRefresh(self);
  return self.root;
 },
 scheduleStatus:function(){var self=this;setTimeout(function(){if(!self.root||!self.root.isConnected)return;Promise.all([self.refreshStatus(),cellRefresh(self)]).finally(function(){if(self.tab==='Registro')loadCDR(self);self.scheduleStatus();});},10000);},
 updateLive:function(){
  var self=this,s=this.cellState||{},m=statusModel(this.stat||{});
  if(!this.live)return;
  this.live.replaceChildren(pill(this.statusError?'Stato non disponibile':'Monitoraggio automatico',''+(this.statusError?'warn':'blue')),el('div',{'class':'qv-sub'},'Asterisk '+(m.online?'online':'N/D')+' · '+(s.operator||'modem N/D')+' · '+(s.signal==null?'—':s.signal+'%')+' · '+(m.calls==null?'—':m.calls)+' chiamate · '+new Date(this.lastStatus).toLocaleTimeString()));
  if(this.tab==='Panoramica'||this.tab==='Diagnostica')this.draw();
  else if(this.tab==='Cellulare'&&this.cellLive)this.cellLive.replaceChildren(cellDash(this),componentPanel(this));
  else if(this.tab==='Registrazioni'&&this.recLive)this.recLive.replaceChildren(...recordingHealth(this));
 },
 refreshStatus:function(){var self=this;if(self.statusPending)return Promise.resolve();self.statusPending=true;return api.status().then(function(s){if(!s||s.error||typeof s.version!=='string')throw Error('Stato non disponibile');self.stat=s;self.lastStatus=Date.now();self.statusError=false;}).catch(function(){self.statusError=true;self.stat={};}).then(function(){self.statusPending=false;if(self.root&&self.root.isConnected)self.updateLive();});},
 dashboard:function(){
  var self=this,d=this.data.config,m=statusModel(this.stat),a=[],eids=Object.keys(d.ext),tids=Object.keys(d.trunks),es=eids.map(function(n){return internalStatus(m,n);}),ts=tids.map(function(n){return trunkStatus(m,n,d.trunks[n]);});
  var epKnown=!!Object.keys(m.eps).length||/No objects found/i.test(this.stat.endpoints||''),trKnown=epKnown&&(/No objects found/i.test(this.stat.registrations||'')||Object.keys(m.regs).length||!tids.some(function(n){return d.trunks[n].registration;})),en=es.filter(function(x){return x.up;}).length,tn=ts.filter(function(x){return x.up;}).length,regN=tids.filter(function(n){return d.trunks[n].registration;}).length,regUp=ts.filter(function(x){return x.registered;}).length;
  a.push(el('div',{'class':'qv-section-title'},[el('h3',{},'Stato centralino'),button('Aggiorna stato',function(){self.refreshStatus();})]));
  if(this.data.first)a.push(el('div',{'class':'qv-msg'},'Migrazione pronta: la configurazione importata sarà applicata al primo salvataggio.'));
  if(this.statusError)a.push(el('div',{'class':'qv-msg'},'Aggiornamento non riuscito: gli stati sono indicati come non verificati.'));
  a.push(el('div',{'class':'qv-grid qv-metrics'},[
   metric('⚙','Centralino',m.online?'Online':/unable to connect|connection refused/i.test(this.stat.version||'')?'Offline':'N/D',m.online?'Asterisk '+m.version:'Verificare in Diagnostica'),
   metric('☎','Interni disponibili',m.online&&epKnown?en+' / '+eids.length:'—',eids.length+' interni configurati',m.online&&epKnown&&eids.length?100*en/eids.length:null),
   metric('🌐','Trunk operativi',m.online&&trKnown?tn+' / '+tids.length:'—',regN?(m.online&&trKnown?regUp+' / '+regN+' registrati':'Registrazioni non verificate'):'Nessuna registrazione richiesta',m.online&&trKnown&&tids.length?100*tn/tids.length:null),
   metric('↔','Chiamate attive',m.calls==null?'—':m.calls,m.channels==null?'Canali: non verificati':m.channels+' canali attivi')
  ]));
  a.push(section('Interni SIP',eids.length+' configurati'));
  a.push(eids.length?el('div',{'class':'qv-grid'},eids.map(function(n,i){return objectTile('☎',n,d.ext[n].name,es[i].text,es[i].kind,es[i].foot);})):el('p',{'class':'qv-note'},'Nessun interno configurato.'));
  a.push(section('Provider VoIP',tids.length+' trunk'));
  a.push(tids.length?el('div',{'class':'qv-grid'},tids.map(function(n,i){return objectTile('🌐',d.trunks[n].name,d.trunks[n].host+':'+d.trunks[n].port,ts[i].text,ts[i].kind,ts[i].foot);})):el('p',{'class':'qv-note'},'Nessun trunk configurato.'));
  a.push(section('Instradamento predefinito','Priorità in uscita'));
  var chain=[];(d.default||[]).forEach(function(n,i){if(i)chain.push(el('span',{'class':'qv-arrow','aria-hidden':'true'},'→'));var st=n==='CELLULAR'?cellTrunk(self.cellState||{}):trunkStatus(m,n,d.trunks[n]||{});chain.push(el('div',{'class':'qv-hop'},[icon('⇄'),el('div',{},[el('div',{'class':'qv-name'},d.trunks[n]?d.trunks[n].name:n),el('div',{'class':'qv-note'},i?'Failover '+i:'Primario'),pill(st.text,st.kind)])]));});a.push(el('div',{'class':'qv-card'},chain.length?el('div',{'class':'qv-path'},chain):el('p',{'class':'qv-note'},'Nessun percorso di uscita configurato.')));
  a.push(cellDash(this));a.push(liveCalls(this));a.push(componentPanel(this));
  a.push(section('Servizi telefonici','Configurazione salvata'));
  a.push(el('div',{'class':'qv-grid'},[
   metric('✉','Caselle vocali',Object.keys(d.boxes).length,'Caselle configurate'),
   metric('▤','Risponditori IVR',Object.keys(d.ivrs).length,(this.data.prompts||[]).length+' messaggi rilevati'),
   metric('🛡','Blacklist',listCount(d.blacklist),listCount(d.whitelist)+' numeri in whitelist'),
   metric('🛡','Tellows',d.feed_enabled?'Attivo':'Off',d.feed_enabled?(this.data.feed_time?'Cache presente':'Cache non disponibile'):'Feed non abilitato')
  ]));return a;
 },
 targets:function(empty){var d=this.d,v=[['reject','Rifiuta / termina']];if(d.group.length)v.push(['group','Gruppo 200']);Object.keys(d.ext).forEach(function(n){v.push(['ext:'+n,'Interno '+n]);});Object.keys(d.boxes).forEach(function(n){v.push(['box:'+n,'Segreteria '+n]);});Object.keys(d.ivrs).forEach(function(n){v.push(['ivr:'+n,'IVR '+d.ivrs[n].name]);});[['ringgroups','ring:','Gruppo'],['queues','queue:','Coda'],['schedules','time:','Orario']].forEach(function(x){Object.keys(d.modern[x[0]]).forEach(function(n){v.push([x[1]+n,x[2]+' '+n+' — '+d.modern[x[0]][n].name]);});});if(empty)v.unshift(['none','Non assegnato']);return v;},
 add:function(kind,template){var id=prompt(kind==='ext'||kind==='boxes'?'Numero (3–6 cifre)':'Identificatore univoco (lettere, numeri, trattino)');if(!id)return;if(Object.prototype.hasOwnProperty.call(this.d[kind],id)||['__proto__','constructor','prototype'].indexOf(id)>=0){alert('ID già esistente o non valido');return;}if(!/^[a-zA-Z0-9_-]+$/.test(id)){alert('ID non valido');return;}this.d[kind][id]=template(id);this.draw();},
 remove:function(kind,id){if(!confirm('Rimuovere '+id+'? Correggere eventuali riferimenti prima del salvataggio.'))return;delete this.d[kind][id];if(kind==='trunks'){if(this.d.modern.inbound_vm)delete this.d.modern.inbound_vm[id];this.d.default=this.d.default.filter(function(n){return n!==id;});this.d.routes.forEach(function(r){r.chain=r.chain.filter(function(n){return n!==id;});});}if(kind==='ext'){this.d.group=this.d.group.filter(function(n){return n!==id;});var m=this.d.modern;delete m.forward[id];m.restricted=m.restricted.filter(function(n){return n!==id;});['ringgroups','queues'].forEach(function(k){Object.keys(m[k]).forEach(function(n){m[k][n].members=m[k][n].members.filter(function(x){return x!==id;});});});Object.keys(m.forward).forEach(function(n){if(m.forward[n].target==='ext:'+id)m.forward[n].target='reject';});}this.draw();},
 chain:function(a){var self=this,opts=[['','Selezionare trunk']].concat(pairs(this.d.trunks),[['CELLULAR','CELLULAR — Quectel']]),list=el('div');a.forEach(function(n,i){var o={v:n};list.appendChild(el('div',{'class':'qv-chain-row'},[el('span',{},i===0?'Primario':'Failover '+i),select(o,'v',opts,function(){a[i]=o.v;}),button('↑',function(){if(i>0){var x=a[i-1];a[i-1]=a[i];a[i]=x;self.draw();}}),button('↓',function(){if(i<a.length-1){var x=a[i+1];a[i+1]=a[i];a[i]=x;self.draw();}}),button('Rimuovi',function(){a.splice(i,1);self.draw();},'cbi-button-negative')]));});list.appendChild(button('Aggiungi trunk alla sequenza',function(){var n=Object.keys(self.d.trunks).concat(['CELLULAR']).filter(function(n){return a.indexOf(n)<0;})[0];if(n){a.push(n);self.draw();}else alert('Non ci sono altri trunk disponibili');}));return list;},
 draw:function(){var self=this,d=this.d;this.nav.replaceChildren();navItems.forEach(function(t){self.nav.appendChild(el('button',{'class':'qv-tab'+(self.tab===t[0]?' on':''),'type':'button','aria-current':self.tab===t[0]?'page':'false','click':function(){if(self.tab==='Archivio chiamate'&&t[0]!==self.tab)archiveRelease(self);self.tab=t[0];self.draw();if(self.tab==='Archivio chiamate')archiveLoad(self,0);if(self.tab==='Manutenzione')archivePolicyLoad(self);if(self.tab==='Panoramica'||self.tab==='Diagnostica')self.refreshStatus();if(self.tab==='Cellulare'||self.tab==='Panoramica')cellRefresh(self);if(self.tab==='Registro')loadCDR(self);}},[icon(t[1]),el('span',{},t[0])]));});this.content.replaceChildren();var a=[];
  this.live.replaceChildren(pill(this.statusError?'Stato non disponibile':'Monitoraggio automatico',this.statusError?'warn':'blue'),el('div',{'class':'qv-sub'},'Ultimo rilevamento: '+new Date(this.lastStatus).toLocaleTimeString()));
  if(this.tab==='Panoramica'){a=this.dashboard();}
  if(this.tab==='Cellulare'){a=cellPanel(this);}
  if(['Gruppi e code','Orari','Funzioni PBX'].indexOf(this.tab)>=0){a=modernPanel(this,this.tab);}
  if(this.tab==='Registro'){a=cdrPanel(this);}
  if(this.tab==='Registrazioni'){a=recordingPanel(this);}
  if(this.tab==='Archivio chiamate'){a=archivePanel(this);}
  if(this.tab==='Manutenzione'){a=archivePolicyPanel(this);}
  if(this.tab==='Diagnostica'){
   a.push(componentPanel(this));
   a.push(card('Diagnostica cellulare',[el('pre',{'class':'qv-diagnostic'},JSON.stringify(this.cellState||{},null,2))],'▮'));
   a.push(section('Diagnostica Asterisk','Output CLI'));
   a.push(button('Aggiorna stato',function(){self.refreshStatus();}));
   [['version','Versione Asterisk','core show version'],['registrations','Registrazioni SIP','pjsip show registrations'],['endpoints','Endpoint','pjsip show endpoints'],['channels','Canali e chiamate','core show channels count'],['contacts','Contatti SIP','pjsip show contacts'],['live_calls','Canali attivi','core show channels concise']].forEach(function(x){a.push(card(x[1],[el('p',{'class':'qv-note'},x[2]),el('pre',{'class':'qv-diagnostic'},self.stat[x[0]]||'Output non disponibile')]));});
  }
  if(this.tab==='Interni'){
   a.push(button('Aggiungi interno',function(){self.add('ext',function(n){return {name:'Interno '+n,username:n,password:'',codecs:'g711',maxcontacts:1};});},'cbi-button-add'));
   Object.keys(d.ext).forEach(function(n){var x=d.ext[n];a.push(card('Interno '+n,[label('Nome',input(x,'name')),label('Password SIP',input(x,'password','password',x.password_set?'Invariata se vuota':'Obbligatoria')),label('Codec',select(x,'codecs',[['g711','G.711 A/μ-law'],['g722','G.711 + G.722']])),label('Contatti massimi',input(x,'maxcontacts','number')),button('Rimuovi interno',function(){self.remove('ext',n);},'cbi-button-negative')]));});
  }
  if(this.tab==='Caselle vocali'){
   a.push(el('p',{},'Accesso da interno: 604. Regole per sorgente: Routing. Le caselle con numero uguale a un interno rimangono il fallback locale. La rimozione non cancella i messaggi su disco.'));
   a.push(button('Aggiungi casella',function(){self.add('boxes',function(n){return {name:'Casella '+n,pin:''};});},'cbi-button-add'));
   Object.keys(d.boxes).forEach(function(n){var x=d.boxes[n];a.push(card('Casella '+n,[label('Nome',input(x,'name')),label('PIN',input(x,'pin','password',x.pin_set?'Invariato se vuoto':'6–12 cifre')),button('Rimuovi casella',function(){self.remove('boxes',n);},'cbi-button-negative')]));});
  }
  if(this.tab==='IVR'){
   a.push(label('PIN amministratore registrazione',input(d,'admin_pin','password',d.admin_pin_set?'Invariato se vuoto':'6–12 cifre')));
   a.push(button('Aggiungi IVR',function(){self.add('ivrs',function(n){return {name:n,test:'603',record:'605',timeout:8,fallback:'reject',digits:{}};});},'cbi-button-add'));
   Object.keys(d.ivrs).forEach(function(n){var x=d.ivrs[n],rows=[label('Nome',input(x,'name')),label('Numero test',input(x,'test')),label('Numero registrazione messaggio',input(x,'record')),label('Timeout (s)',input(x,'timeout','number')),label('Fallback',select(x,'fallback',self.targets(false).filter(function(t){return t[0].indexOf('ivr:')!==0;}))),el('p',{},(self.data.prompts||[]).indexOf(n)>=0?'Messaggio presente':'Prima salva, poi chiama il numero registrazione e registra il messaggio; infine abilita ingresso.')];for(var i=0;i<10;i++){var k=String(i);if(!x.digits[k])x.digits[k]='none';rows.push(label('DTMF '+k,select(x.digits,k,self.targets(true).filter(function(t){return t[0]!=='ivr:'+n;}))));}rows.push(button('Rimuovi IVR',function(){self.remove('ivrs',n);},'cbi-button-negative'));a.push(card('IVR '+n,rows));});
  }
  if(this.tab==='Trunk SIP'){
   a.push(card('CELLULAR — Quectel RM502Q-GL',[pill(cellTrunk(self.cellState||{}).text,cellTrunk(self.cellState||{}).kind),el('p',{'class':'qv-note'},'Trunk cellulare nativo, gestito dal controller ModemManager. Selezionabile in Routing.'),button('Apri Cellulare',function(){self.tab='Cellulare';self.draw();cellRefresh(self);})],'▮'));
   a.push(button('Aggiungi trunk',function(){self.add('trunks',function(n){return {name:n,host:'',port:5060,user:'',auth:'',password:'',registration:true,format:'raw',ips:'',did:'',accept_s:false,target:'reject'};});},'cbi-button-add'));
   Object.keys(d.trunks).forEach(function(n){var x=d.trunks[n];a.push(card(n,[label('Nome',input(x,'name')),label('Registrar / proxy',input(x,'host')),label('Porta UDP',input(x,'port','number')),label('Account SIP',input(x,'user')),label('Utente autenticazione',input(x,'auth')),label('Password',input(x,'password','password',x.password_set?'Invariata se vuota':'Obbligatoria')),label('Registrazione SIP',check(x,'registration')),label('Formato numero',select(x,'format',[['raw','Invariato'],['plus','Internazionale + (00 → +)'],['it','Italia +39 (00 → +)']])),button('Rimuovi trunk',function(){self.remove('trunks',n);},'cbi-button-negative')],'🌐'));});
  }
  if(this.tab==='Routing'){
   a.push(section('Chiamate in ingresso','Destinazione predefinita per sorgente'));
   a.push(card('Ingresso — CELLULAR',[
    label('Destinazione predefinita',select(d.modern,'cell_in',self.targets(false)))].concat(vmFields(self,'CELLULAR')),'▮'));
   Object.keys(d.trunks).forEach(function(n){var x=d.trunks[n];if(!x.dids)x.dids=[];var rows=[label('IP sorgente esatti del provider (separati da spazio)',input(x,'ips')),label('DID principale',input(x,'did')),label('Accetta estensione s',check(x,'accept_s')),label('Usa destinazione predefinita anche per DID non elencati',check(x,'accept_unlisted')),label('Destinazione predefinita',select(x,'target',self.targets(false)))];x.dids.forEach(function(r,i){rows.push(el('div',{'class':'qv-card'},[label('DID aggiuntivo',input(r,'did')),label('Destinazione',select(r,'target',self.targets(false))),button('Rimuovi DID',function(){x.dids.splice(i,1);self.draw();},'cbi-button-negative')]));});rows.push(button('Aggiungi DID',function(){x.dids.push({did:'',target:'reject'});self.draw();},'cbi-button-add'));a.push(card('Ingresso — '+n,rows.concat(vmFields(self,n))));});
   a.push(card('Uscita predefinita — senza prefisso di accesso',[el('p',{},'I numeri da 7 a 15 cifre e +internazionali seguono questa sequenza. Failover solo per indisponibilità o congestione.'),self.chain(d.default)]));
   a.push(card('Regole specifiche di uscita',[el('p',{},'Il prefisso è parte del numero chiamato; non viene rimosso. Vince il più specifico.'),button('Aggiungi regola',function(){d.routes.push({prefix:'',chain:[]});self.draw();},'cbi-button-add')]));
   d.routes.forEach(function(r,i){a.push(card('Regola '+(i+1),[label('Prefisso',input(r,'prefix')),self.chain(r.chain),button('Rimuovi regola',function(){d.routes.splice(i,1);self.draw();},'cbi-button-negative')]));});
   a.push(card('Gruppo 200 / 610',Object.keys(d.ext).map(function(n){var o={v:d.group.indexOf(n)>=0};var ck=el('input',{type:'checkbox',change:function(e){if(e.target.checked&&d.group.indexOf(n)<0)d.group.push(n);else if(!e.target.checked)d.group=d.group.filter(function(s){return s!==n;});}});ck.checked=o.v;return label(n,ck);}).concat([label('Segreteria del gruppo',select(d,'group_box',[['','Nessuna']].concat(pairs(d.boxes))))])));
  }
  if(this.tab==='Antispam'){
   a.push(card('Filtri locali',[label('Whitelist (uno per riga)',area(d,'whitelist')),label('Blacklist (uno per riga)',area(d,'blacklist')),label('Rifiuta anonimi / non riconosciuti',check(d,'anonymous'))]));
   a.push(card('Tellows – feed con licenza',[label('Attivo',check(d,'feed_enabled')),label('Chiave API MD5',input(d,'feed_key','password',d.feed_key_set?'Invariata se vuota':'Chiave del servizio')),label('Soglia reputazione',input(d,'score','number')),label('Azione',select(d,'feed_mode',[['flag','Segnala nella variabile di canale'],['block','Rifiuta'],['voicemail','Segreteria del gruppo']])),el('p',{},this.data.feed_time?'Ultimo aggiornamento: '+new Date(this.data.feed_time*1000).toLocaleString():'Cache non presente'),button('Sincronizza feed salvato',function(){api.sync().then(function(r){alert(r.error||r.message);});})]));
  }
  a.forEach(function(x){self.content.appendChild(x);});
 },
 persist:function(){var self=this;if(this.busy)return;this.busy=true;this.saveBtn.disabled=true;this.info.textContent='Validazione e salvataggio…';api.save(this.data.revision,JSON.stringify(this.d)).then(function(r){if(r.error||!r.ok)throw Error(r.error||'Risposta non valida');self.poll();}).catch(function(e){self.info.textContent=e.message;self.busy=false;self.saveBtn.disabled=false;});},
 poll:function(){var self=this;setTimeout(function(){api.config().then(function(r){if(r.error)throw Error(r.error);var j=r.job||{};self.info.textContent=j.message||'In attesa';if(j.state==='queued'||j.state==='working'){self.poll();return;}self.busy=false;self.saveBtn.disabled=false;if(j.state==='ok'){self.data=r;self.d=deepCopy(r.config);self.draw();self.refreshStatus();}}).catch(function(e){self.info.textContent='Stato salvataggio non verificabile: '+e.message;self.busy=false;self.saveBtn.disabled=false;});},1800);},
 handleSave:null,handleSaveApply:null,handleReset:null
});
ROUTERZENI_RELEASE_12
cat > "$D/src/rpc" <<'ROUTERZENI_RELEASE_13'
#!/bin/sh
case "$1" in
list) printf '%s\n' '{"config":{},"status":{},"save":{"revision":"String","payload":"String"},"sync":{},"cellstatus":{},"cdr":{},"archive_list":{"start":"String","end":"String","direction":"String","query":"String","page":"Integer"},"archive_read":{"day":"String","direction":"String","name":"String","stamp":"String","offset":"Integer"},"archive_policy":{},"archive_save":{"users":"String","retention_days":"Integer","apply_access":"Boolean"},"archive_preview":{"retention_days":"Integer"},"archive_cleanup":{}}';;
call)
  case "$2" in
  config|status|save|sync|cellstatus|cdr|archive_list|archive_read|archive_policy|archive_save|archive_preview|archive_cleanup) exec /usr/bin/python3 /opt/quectel-voice/voip/backend.py call "$2";;
  *) echo '{"error":"Metodo non valido"}';;
  esac;;
esac
ROUTERZENI_RELEASE_13
cat > "$D/src/menu.json" <<'ROUTERZENI_RELEASE_14'
{"admin/services/telefonia-voip":{"title":"Telefonia VoIP","order":50,"action":{"type":"view","path":"telefonia-voip/main"},"depends":{"acl":["luci-app-telefonia-voip"]}}}
ROUTERZENI_RELEASE_14
cat > "$D/src/acl.json" <<'ROUTERZENI_RELEASE_15'
{
  "luci-app-telefonia-voip": {
    "description": "Gestione centralino Telefonia VoIP",
    "read": {
      "ubus": {
        "luci.telefoniavoip": [
          "config",
          "status",
          "cellstatus",
          "cdr",
          "archive_list",
          "archive_read",
          "archive_policy",
          "archive_preview"
        ]
      }
    },
    "write": {
      "ubus": {
        "luci.telefoniavoip": [
          "save",
          "sync",
          "archive_save",
          "archive_cleanup"
        ]
      }
    }
  }
}
ROUTERZENI_RELEASE_15
cat > "$D/src/feed-init" <<'ROUTERZENI_RELEASE_16'
#!/bin/sh /etc/rc.common
START=95
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/python3 /opt/quectel-voice/voip/backend.py feed-loop
    procd_set_param respawn 3600 10 5
    procd_close_instance
}
ROUTERZENI_RELEASE_16
sh "$D/install.sh" "$@"
