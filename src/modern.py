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
