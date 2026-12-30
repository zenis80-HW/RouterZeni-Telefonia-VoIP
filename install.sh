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
