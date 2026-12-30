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
