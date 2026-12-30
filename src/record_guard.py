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
