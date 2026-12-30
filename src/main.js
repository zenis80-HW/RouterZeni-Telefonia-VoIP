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
