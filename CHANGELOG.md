# Changelog

## 4.4 — release candidata per collaudo
- Archivio WAV autenticato LuCI: filtri, paginazione, lettura a blocchi e riproduzione/download, nessun URL pubblico.
- Trunk uscita: metadato ultimo tentativo, compatibile con file precedenti.
- Gestione utenti SMB e conservazione con consenso esplicito, servizio di pulizia opzionale, ACL/SGID persistenti.
- Preflight dipendenze registrazione / CHANNEL e monitoraggio moduli realmente Running.
- Test di isolamento filesystem, lettura chunk, retention e regressione PBX.

## 4.3 — collaudo hardware richiesto
- Routing per sorgente SIP/CELLULAR, DID prioritari, etichetta Caller ID e regole voicemail per sorgente.
- Monitor componenti e chiamate con refresh automatico, telemetria IMS in sola lettura.
- Archivio SSD giornaliero income/outcome, registrazioni esterne configurabili per direzione, controllo mount, permessi e spazio.
- Upgrade a riposo senza reload Asterisk fino al salvataggio; correzione permessi di attraversamento AGI.

## 4.2 — sviluppo / collaudo hardware richiesto
- Trunk cellulare nativo, controller persistente procd, risposta su answer Asterisk, rilascio bidirezionale e protezione chiamata singola.
- Modalità dati/voce, ingressi/uscite indipendenti, PCM USB ripristinabile, stato grafico e routing con failover conservativo.
- Relay DTMF opzionale (SendDtmf e DtmfReceived/AMI), da collaudare sul firmware reale.
- Il gateway audio preesistente rimane intatto; test offline ampliati.

## 4.1 — development release
- Single LuCI interface with graphical dashboard, cellular telemetry and virtual CELLULAR trunk.
- Multi-DID, time conditions, ring groups, queues, conferences, internal forwarding/DND, short dial, pickup, parking, restricted internal dialplan and optional SSD recording.
- Read-only local CDR and retained anti-spam integration.
- Template-aware migration and consolidated source/install/test bundle.
- Real modem voice remains disabled in SIM-data mode; future native controller integration needs a voice SIM and hardware validation.
