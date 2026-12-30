const fs=require('fs'),assert=require('assert'),path=require('path');
class N {
 constructor(tag,attrs,c){this.tag=tag;this.attrs=attrs||{};this.children=Array.isArray(c)?c:[c];this.isConnected=false;this.value=this.attrs.value;this.textContent='';}
 appendChild(n){this.children.push(n);return n;}
 replaceChildren(...n){this.children=n;}
}
function E(t,a,c){return new N(t,a,c);}
const src=fs.readFileSync(path.join(__dirname,'../src/main.js'),'utf8');
const raw={version:'Asterisk 23.1.0',endpoints:'Endpoint: 201/201 Not in use 0 of inf',contacts:'Contact: 201/sip:201@192.0.2.1:5060 id Avail 10.1',registrations:'sip1-reg/sip:sip.example.invalid:5060 sip1-auth Registered (exp. 60s)',channels:'0 active channels\n0 active calls'};
const rpc={declare:p=>()=>Promise.resolve(p.method==='cellstatus'?{operator:'Demo',signal:63,modem:true}:raw)};
const app=new Function('E','view','rpc','ui',src)(E,{extend:x=>x},rpc,{addNotification(){}});
app.scheduleStatus=()=>{};
const d={ext:{201:{name:'Demo',username:'201',codecs:'g722',maxcontacts:1}},boxes:{},ivrs:{},trunks:{sip1:{name:'Demo SIP',host:'sip.example.invalid',port:5060,registration:true,target:'reject',ips:'',did:'',accept_s:false}},default:['CELLULAR','sip1'],routes:[],group:['201'],group_box:'',blacklist:'',whitelist:'',feed_enabled:false,modern:{ringgroups:{},queues:{},schedules:{},conferences:{},forward:{},shortcuts:{},cell_in:'reject',record_external:false,pickup:false,parking:false,restricted:[]}};
app.render([{config:d,revision:'test',first:false,job:{state:'idle'},prompts:[]},raw]);
function nodes(n){return n instanceof N?[n,...n.children.flatMap(nodes)]:[];}
function words(n){return n instanceof N?n.children.map(words).join(' '):typeof n==='string'?n:'';}
assert(words(app.content).includes('CELLULAR'));assert.equal(nodes(app.content).filter(x=>x.tag==='pre').length,0);
app.tab='Routing';app.draw();assert(nodes(app.content).some(x=>x.tag==='option'&&x.attrs.value==='CELLULAR'));
for(const t of ['Cellulare','Gruppi e code','Orari','Funzioni PBX','Registro','Registrazioni','Archivio chiamate','Manutenzione','Diagnostica','Interni','Trunk SIP','IVR','Caselle vocali','Antispam']){app.tab=t;app.draw();assert(app.content.children.length>0,t);}
console.log('PASS: dashboard, trunk cellulare, tutti i menu e diagnostica');
