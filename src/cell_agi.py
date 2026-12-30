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
