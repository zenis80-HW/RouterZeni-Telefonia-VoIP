# Collaudo sul router

Eseguire in una finestra di manutenzione; conservare una sessione SSH.

1. Verificare Asterisk e trunk attuali. Eseguire stage, verificare gli interni importati e attivare app.
2. Rientrare LuCI; controllare dashboard, password mascherate, trunk registrato, campo CELLULAR.
3. Primo salvataggio senza altre modifiche: attendere esito OK e verificare PJSIP e dialplan.
4. Verificare 201→202, 600, gruppo 200, chiamate SIP bidirezionali. Aggiungere CELLULAR davanti al trunk SIP e provare un numero ordinario autorizzato: nessuna chiamata modem; il trunk SIP deve essere usato. Non provare numeri di emergenza.
5. Creare un ring group con due interni registrati e testare simultaneo/sequenziale; predisporre messaggio IVR e voicemail, verificare fallback.
6. Creare una fascia oraria e provare sia aperto sia chiuso, con timezone corretta sul router. Verificare DID e IP autorizzati del provider.
7. Abilitare una sola funzione opzionale alla volta: coda, conferenza, pickup, parcheggio. Se una dipendenza manca, verificare che il salvataggio fallisca senza interrompere i trunk.
8. Testare deviazione e blocco chiamate esterne su un interno di prova.
9. Predisporre SSD e attivare registrazione solo previa autorizzazione. Provare chiamata SIP e CELLULAR in entrata/uscita, verificare etichetta chiamante, WAV bidirezionale e beep. Verificare /ssd/chiamate/GGMMAAAA/income e outcome, entrambe create alla prima chiamata. Provare segreteria su mancata risposta/occupato/non disponibile e rifiuto DID esplicito. Controllare che la dashboard aggiorni lo stato senza perdere i campi in modifica.
10. Verificare CDR se il CSV è disponibile. Testare blacklist con numeri propri, whitelist e cache Tellows autorizzata.
11. Testare un salvataggio con una chiamata attiva e verificare la coda/timeout.
12. Fonia cellulare nativa: seguire il collaudo dettagliato nel README. Verificare chiamate entranti/uscenti, rilascio da entrambi i lati, occupato, timeout, failover prima di Start, rifiuto antispam, modalità dati, riavvio PCM, DTMF opzionale e assenza di regressioni SIP.

## Comandi utili

    asterisk -rx 'core show version'
    asterisk -rx 'pjsip show endpoints'
    asterisk -rx 'pjsip show registrations'
    asterisk -rx 'dialplan show v4-cellular-out'
    asterisk -rx 'dialplan show v4-cellular-in'
    asterisk -rx 'dialplan show v3-internal'
    asterisk -rx 'queue show'
    asterisk -rx 'parking show'
    ubus call luci.telefoniavoip cellstatus '{}'

I test automatici di questo repository non sono sostitutivi del collaudo su hardware: simulano la CLI e verificano validazione, generazione, ordine failover, template e frontend.

## Verifiche 4.4
- Confermare che le ACL esistenti di Simone restino intatte dopo --activate; creare nuova data e provare SMB.
- Cercare una registrazione esistente da Archivio chiamate; riprodurre/scaricare un WAV <16 MiB dopo 45 s dalla chiusura. Verificare autenticazione LuCI, nomi, filtri e paginazione.
- Verificare il trunk dell'ultima chiamata nuova in uscita, inclusa una prova di failover autorizzata.
- Controllare Manutenzione: retention 0, nessuna eliminazione. Provare policy positiva solo in un archivio di test con backup; anteprima prima della cancellazione.
- Installare moduli mancanti senza aggiornare Asterisk e verificare stato Running. Riprovare segreteria e beep periodico.
