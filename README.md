# RouterZeni Telefonia VoIP 4.4

Centralino Asterisk/PJSIP amministrabile da un'unica applicazione LuCI su OpenWrt, progettato per Banana Pi R4 e Quectel RM502Q-GL. Il progetto non contiene dati di installazioni reali, password, chiavi o IMEI.

**Stato:** release di sviluppo / collaudo di laboratorio. Il codice e i generatori sono verificati offline; le funzioni opzionali richiedono test su Asterisk reale e moduli corrispondenti.

## Funzioni

- Dashboard grafica con interni, registrazioni PJSIP, contatti, canali, operatore e segnale cellulare.
- Interni con password SIP, G.711 / G.722, contatti multipli, trasferimento, restrizione delle chiamate esterne.
- Trunk SIP registrati o autenticati, origini IPv4 autorizzate, DID multipli, formato numero, percorso predefinito senza prefisso di accesso e regole per prefisso con failover ordinato.
- Trunk nativo **CELLULAR** con chiamate entranti e uscenti tramite ModemManager e AudioSocket; abilitazione esplicita, failover SIP e modalità SIM dati non invasiva.
- IVR multipli con 10 selezioni DTMF, messaggio registrabile da interno, fallback; caselle voicemail, PIN e accesso 604.
- Gruppi multipli simultanei/sequenziali, code ACD native con agenti statici e strategie, condizioni orarie, numeri brevi, conferenze interne con PIN opzionale.
- Deviazioni interne, DND, pickup (*8), parcheggio facoltativo 700/701–709, registrazione esterna facoltativa con beep periodico e controllo SSD.
- Blacklist, whitelist, filtro anonimi, Tellows (feed autorizzato), registro CDR CSV se disponibile, diagnostica tecnica.
- Salvataggio unico con validazione, rilevamento chiamate attive, backup, reload e rollback verificato a livello di file e comandi CLI.

## Prerequisiti

OpenWrt con Python 3, Asterisk 23/PJSIP configurato e in esecuzione, account/gruppo asterisk, LuCI/rpcd. I moduli necessari dipendono dalle funzioni abilitate; non vengono installati automaticamente. Verificare con i comandi CLI Asterisk e apk search 'asterisk*'. Pacchetti tipici: voicemail, AGI, AudioSocket, Queue, ConfBridge, Pickup, res_parking e MixMonitor secondo il repository OpenWrt della propria versione. Non eseguire aggiornamenti indiscriminati.

L'installatore conserva il transport transport-udp, il contesto principale interni, i test audio esistenti e la configurazione SIP importata. Non configura servizi di emergenza; usare un altro dispositivo per chiamate di emergenza.

## Installazione / upgrade

Trasferire la cartella intera al router, oppure usare l'installatore autosufficiente generato in release/.

    cd /tmp/routerzeni-telefonia-voip-v4.4
    sh install.sh --stage
    sh install.sh --activate

Per l'installatore singolo:

    sh routerzeni-telefonia-voip-v4.4.sh --stage
    sh routerzeni-telefonia-voip-v4.4.sh --activate

La fase stage importa/seleziona lo stato presente, valida, prepara i sorgenti. L'attivazione aggiorna l'applicazione LuCI, riavvia rpcd e riavvia il controller cellulare a centralino inattivo, conservando la modalità già configurata (dati per upgrade da 4.1); non riavvia Asterisk, modem o rete. In caso di errore RPC ripristina i file precedenti. Rientrare in LuCI e aprire **Servizi > Telefonia VoIP**. Controllare interni, trunk, percorso di uscita e salvare. I nuovi servizi entreranno nel dialplan solo dopo il completamento del job.

Il ripristino dell'applicazione precedente è possibile prima di modificare lo stato PBX:

    sh install.sh --restore-app /opt/quectel-voice/voip/private/v44-app-XXXXXXXX

Non ripristinare un backend vecchio su uno stato nuovo. I backup di ogni applicazione Asterisk sono in /opt/quectel-voice/voip/private/backup-*. Contengono credenziali: mantienili privati.

## Cellulare (nuovo in 4.2)

Sul sistema di riferimento sono state verificate le chiamate automatiche entranti e uscenti e l’audio bidirezionale con la versione 4.2. Le modifiche 4.3 richiedono un nuovo collaudo sul router. Il DTMF cellulare non è ancora verificato. I test automatizzati simulano modem e Asterisk.

Il controller procd `telefonia-voip-cellular` identifica dinamicamente il Quectel RM502Q-GL. Il servizio usa un socket Unix root:asterisk 0660; non espone servizi amministrativi sulla WAN. Le chiamate usano il gateway audio preesistente 127.0.0.1:9020, PCM mono 16 kHz. La ricezione usa il gestore AMI già configurato (127.0.0.1:5038, utente quectel-gateway, segreto in /opt/quectel-voice/ami.secret). Nessuna credenziale viene inclusa nel bundle. Gli script preesistenti non vengono sovrascritti, incluso call-manager.py che era un simulatore. Una copia di riferimento del gateway audio fornito dal proprietario è in extras/; non viene installata automaticamente.

### Attivazione raccomandata

1. Verificare che non vi siano chiamate o test 602 attivi e che il vecchio call-manager.py non sia in esecuzione.
2. Verificare:
   ```
   mmcli -L
   cat /proc/asound/cards
   netstat -lntp | grep -E '9020|5038'
   asterisk -rx "module show like audiosocket"
   asterisk -rx "manager show user quectel-gateway"
   /etc/init.d/telefonia-voip-cellular status
   ```
3. In **Servizi > Telefonia VoIP > Cellulare**, scegliere Dati + fonia, spuntare ingresso e uscita, scegliere Interno 201 (o altro destinatario esistente), lasciare il ripristino PCM attivo. Lasciare il relay DTMF disattivato per il primo test. Salvare. Se AMI o AudioSocket mancano, il backend rifiuta l'applicazione della configurazione voce.
4. In **Routing**, lasciare SIP primario e creare una regola di prefisso per il proprio numero di test con CELLULAR primario (opzionalmente SIP come failover). La regola non modifica le cifre composte. Salvare. In alternativa selezionare CELLULAR come unico trunk temporaneamente solo dopo aver verificato i servizi.
5. Chiamare la SIM da un secondo telefono: l'interno deve squillare prima che il modem risponda; verificare audio e chiusura da entrambi i lati. Poi chiamare il proprio secondo telefono dall'interno 201. Verificare suoneria, audio e chiusura. Solo dopo il collaudo impostare CELLULAR come primario predefinito o failover.
6. In caso di problemi, impostare modalità Solo dati e salvare. I trunk SIP non vengono eliminati. Il servizio non resetta il modem, non cambia APN, IMS, profilo MBN o modalità radio; con ripristino PCM attivo esegue soltanto AT+QPCMV? e, se necessario, AT+QPCMV=1,2 su ttyUSB3 dopo verifica porta.

### Comportamento e limiti

- Un solo collegamento voce alla volta, ingressi instradabili verso interni, gruppi, code, IVR, fasce orarie o voicemail. L'antispam opera prima della risposta. Nessun trunk SIP esterno può accedere ai contesti di controllo.
- Le utenze e le priorità già salvate sono mantenute. Con SIM dati, servizio irraggiungibile prima della composizione, modem occupato o audio non disponibile prima della chiamata, CELLULAR restituisce CHANUNAVAIL; il dialplan può passare al SIP successivo. Dopo un tentativo di Start con esito ambiguo o mancata risposta non prosegue su un altro trunk (evita chiamate duplicate); dopo risposta cellulare nessun failover, anche se il media fallisce.
- Il modem viene accettato quando Asterisk risponde al canale Local (interno, gruppo, IVR o voicemail); una coda risponde subito. Ring timeout 15–90 s. Le chiamate non possedute dal controller non vengono chiuse. Non eseguire contemporaneamente test manuali 602 o un secondo gestore.
- Il relay DTMF opzionale sulla porta loopback 9021 lascia il gateway 9020 invariato: inoltra i DTMF SIP tramite mmcli SendDtmf; per ricezione usa il segnale DtmfReceived via dbus-monitor (se disponibile) e AMI PlayDTMF, che richiede app_senddtmf e permessi AMI. Il supporto effettivo dipende da modem, firmware e rete. Non viene effettuato riconoscimento DTMF in banda; **non affidarsi a un IVR cellulare prima del collaudo**. Se il relay non funziona, disattivarlo, salvare e ritestare la voce con il gateway diretto.
- La registrazione IMS non viene dedotta dai test di chiamata né dallo stato audio. Non vengono modificati PIN2/FDN.
- Per diagnostica: `ubus call luci.telefoniavoip cellstatus '{}'`, `logread -e telefonia-voip-cellular`, `asterisk -rvvvvv`, `mmcli -m <indice> --voice-list-calls`. Non pubblicare i numeri o log privati.
- Se occorre fermare rapidamente il controller: `/etc/init.d/telefonia-voip-cellular stop` (chiude le chiamate gestite; usare a riposo). Disabilitare la voce in GUI per mantenere il fallback e poi riavviare il servizio. Non fermare ModemManager o il gateway audio.
- Se il servizio viene terminato brutalmente, una chiamata già attiva può richiedere chiusura manuale via mmcli; il riavvio non adotta chiamate attive sconosciute.

## Routing entrante e segreteria (4.3)

In **Routing**, assegnare per CELLULAR e per ciascun trunk SIP una destinazione predefinita: interno, gruppo 200, gruppo di squillo, IVR, coda, casella o orario. Per SIP indicare gli IP esatti delle sorgenti autorizzate e il DID, oppure accettare gli altri DID numerici con l'opzione dedicata. L'estensione s va autorizzata separatamente. Le eccezioni DID esplicite (inclusi i rifiuti) hanno precedenza. Non autorizzare IP arbitrari.

La segreteria può intervenire subito o in caso di mancata risposta, occupato, indisponibilità o congestione. Creare le caselle nel menu Caselle vocali e impostare timeout e condizioni per sorgente. La regola condizionale prevale su deviazioni/fallback dell'interno o gruppo diretto; IVR, code e orari conservano le proprie regole. Per CELLULAR il timeout di ricezione deve superare il tempo di squillo complessivo. Le caselle sono consultabili chiamando 604 con il PIN. Il nome del chiamante entrante è il suo numero, o Sconosciuto per identità non disponibile/riservata; non costituisce autenticazione del numero.

## Monitoraggio

Panoramica, Cellulare e Diagnostica mostrano aggiornamenti automatici circa ogni 10 secondi, senza sovrascrivere i campi in modifica. Stato Asterisk/PJSIP, canali, componenti, SSD, rete mobile, segnale, PCM, gateway, AMI, controller e DTMF. IMS è letto se disponibile, con interrogazione QMI in sola lettura a riposo e cache; InvalidOperation è indicato come non verificabile, non come prova di assenza VoLTE.

## Archivio e manutenzione (4.4)

Il menu **Archivio chiamate** mostra l'archivio privato su SSD, con ricerca per intervallo data, direzione, numero, trunk e nome, paginazione (25), spazio dei risultati, download e ascolto WAV tramite RPC autenticato LuCI. Non sono creati URL pubblici, file nella document root o copie permanenti. File fino a 16 MiB sono trasferiti a blocchi di 32 KiB; per file più grandi usare SMB. I file modificati negli ultimi 45 secondi non sono scaricabili via web. Per le vecchie chiamate in uscita il trunk non è ricostruibile; per quelle nuove si archivia l'ultimo tentativo (non garanzia di risposta o fatturazione).

**Manutenzione** gestisce una politica separata dal dialplan. Inizialmente non cambia alcun permesso e non cancella file. Per preservare l'installazione di riferimento già funzionante, non serve applicare nuovamente i permessi di Simone. Se si modificano gli utenti, inserire account SMB locali già esistenti (primo utente con gruppo primario privato) e confermare la modifica. Richiede il pacchetto acl. Solo l'archivio e le sue directory giornaliere/WAV generati sono interessati; non modifica Samba, non concede accesso al gruppo asterisk. Le ACL e setgid garantiscono l'ereditarietà. L'operazione amministrativa sui permessi può essere parziale se il filesystem restituisce un errore: controllare e ripetere a riposo. Non concedere accesso in scrittura alla share Chiamate; la share /ssd in scrittura può comunque consentire la ridenominazione della directory padre.

Conservazione 0 = disabilitata (default). Un valore positivo abilita la rimozione definitiva dei WAV più vecchi della soglia, con un margine di almeno 24 ore dall'ultima modifica; l'anteprima mostra il numero e lo spazio dei file candidati. Il servizio telefonia-voip-archive verifica ogni ora e rinvia se Asterisk ha canali attivi oppure SSD non disponibile. La pulizia non tocca altri file, link simbolici, messaggi vocali o cartelle. Non cancellare senza backup e autorizzazione.

Il salvataggio PBX controlla ora che MixMonitor, WAV, periodic hook, ChanSpy, CUT, GroupCount, URI, ExecIf, CHANNEL e Playback siano effettivamente operativi se necessari. Il router di riferimento ha richiesto questi pacchetti (installare solo quelli mancanti, non eseguire apk upgrade):

    apk add acl asterisk-app-mixmonitor asterisk-app-voicemail asterisk-format-wav asterisk-func-periodic-hook asterisk-app-chanspy asterisk-func-cut asterisk-func-groupcount asterisk-func-uri asterisk-app-exec asterisk-func-channel

I moduli sono monitorati in Diagnostica. Se autoload=yes e non esclusi con noload, saranno caricati al prossimo avvio; non occorre riavviare Asterisk per provare l'installatore.

## Registrazioni e CDR

Nel menu Registrazioni sono disponibili due interruttori indipendenti (ingresso/uscita), inizialmente abilitati nella nuova configurazione, effettivi al salvataggio. Vengono registrate le chiamate esterne accettate dal routing, SIP e CELLULAR, con audio misto WAV e avviso acustico periodico. Informare i partecipanti prima di attivare il servizio e impostare una politica di conservazione; il beep non sostituisce gli obblighi applicabili.

Al salvataggio viene creata /ssd/chiamate se assente, esclusivamente su SSD realmente montato e scrivibile. Alla prima registrazione della giornata vengono create entrambe le directory:

    /ssd/chiamate/30122026/income/
    /ssd/chiamate/30122026/outcome/

Il nome contiene ora, chiamante, sorgente o destinazione e ID univoco. La data segue l'ora locale del router. Se l'SSD non è pronto il salvataggio con registrazione attiva viene rifiutato; se diventa indisponibile prima di una chiamata, la registrazione viene saltata senza scrivere sull'overlay. Soglia minima all'avvio della registrazione: 512 MiB. Nessuna cancellazione automatica per impostazione iniziale; la politica di conservazione può essere abilitata in Manutenzione. I file precedenti non vengono spostati. Verificare su hardware che MixMonitor abbia accesso e che il beep sia udibile su entrambi i lati. Il registro CDR legge solo un CSV locale esistente; download autenticato LuCI; nessun download web pubblico.

## Sicurezza e limiti

Usare solo su rete fidata/VPN. Non esporre LuCI, AMI o SIP UDP indiscriminatamente a Internet. Autenticazione LuCI ACL e origine IP dei provider non equivalgono a un SBC. Impostare password robuste, rete firewall appropriata e limiti di spesa presso i provider. Il routing predefinito consente 7–15 cifre e numeri internazionali; nessun prefisso aggiunto. Le deviazioni e scorciatoie sono interne; il trunk cellulare non è un endpoint PJSIP. Le restrizioni per interno separano i contesti di chiamata, non sono una certificazione completa anti-frode.

Le funzionalità che richiedono ulteriori collaudi includono: suoneria/trasferimento/parking su client diversi, gestione dinamica agenti, conferenze, code, registrazioni, automazione voce cellulare e DTMF su hardware, TLS/SRTP, provisioning telefoni, notifiche voicemail, portali utente/alta disponibilità. Nessuna integrazione SMS o WhatsApp automatica inclusa.

## Sorgenti e test

- src/backend.py: validazione, migrazione, routing, transazione.
- src/modern.py: funzioni PBX e CDR.
- src/cellular.py: telemetria; src/cell_controller.py: gestione chiamate; src/cell_agi.py: adattatore AGI; src/cell_media.py: relay DTMF opzionale.
- src/main.js: frontend LuCI.
- src/agi.py, record_guard.py: filtro chiamate e controllo SSD.
- install.sh: stage, activate, rollback.
- tools/build-release.py: genera installatore autosufficiente.
- tests/: test offline; eseguire con Python 3 e Node.

    python3 -m unittest discover -s tests -v
    node --check src/main.js
    node tests/test_ui.js
    sh -n install.sh

Vedi [architettura](docs/ARCHITECTURE.md) e [piano di collaudo](docs/TEST-PLAN.md).

## Pubblicazione su GitHub

Estrarre l'archivio e pubblicare i sorgenti in un repository di propria proprietà. Non pubblicare mai active.json, backup, file di configurazione Asterisk reali, registrazioni, log o chiavi Tellows. Scegliere una licenza prima di rendere il repository pubblico; il bundle non attribuisce automaticamente una licenza a codice o componenti di terzi.
