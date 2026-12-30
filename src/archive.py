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
