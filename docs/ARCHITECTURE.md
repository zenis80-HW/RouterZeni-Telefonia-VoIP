# Architettura

LuCI (luci.telefoniavoip RPC) → backend Python → stato privato JSON → validazione e generazione → Asterisk.

Il backend conserva un hash dello stato per respingere salvataggi da pagine obsolete; usa un lock e un job in background per serializzare gli aggiornamenti. I file precedenti sono copiati prima del reload. Un errore di verifica provoca il ripristino dei file e un nuovo reload. Le chiamate attive fanno attendere il job fino al timeout. Non esiste una garanzia assoluta di continuità in caso di guasto o chiamata iniziata durante il reload.

## Routing

- interni include v3-internal; gli interni con chiamate esterne vietate entrano invece in v4-restricted, che contiene le sole funzioni locali.
- I pattern numerici 7–15 cifre passano a v3-out-N. Il prefisso più specifico ha precedenza. Il numero rimane intatto salvo formato esplicito scelto per trunk.
- CELLULAR invoca Gosub(v4-cellular-out,s,1(numero)) e riceve CHANUNAVAIL in modalità dati. I failover successivi si attivano per CONGESTION/CHANUNAVAIL, non per occupato/non risposta.
- I trunk SIP in ingresso sono identificati mediante IP esatti. Ciascun DID autorizzato va in un contesto filtro AGI; poi a un target interno, gruppo, coda, IVR, casella o orario. Non accettano chiamate esterne in uscita.
- v4-cellular-in è un contesto di integrazione privata per il controller nativo; non viene collegato ad alcun endpoint PJSIP pubblico.

## Gestione feature

Ring group, ACD, orari, forwarding, IVR sono connessi da riferimenti tipizzati; il validatore rifiuta cicli, numeri in conflitto, destinazioni non esistenti e overflow dei limiti configurati. Code e parcheggio hanno include generati separatamente. I moduli vengono verificati prima di scrivere la configurazione.

## Dati persistenti

/opt/quectel-voice/voip/private: stato, revisione, job, backup e chiavi. runtime: dati condivisi minimi per AGI, cache Tellows. prompts: WAV registrati dal titolare. v3-pjsip.conf, v3-dialplan.conf, v3-voicemail.conf sono mantenuti come nomi compatibili per gli upgrade; v4-queues.conf e v4-parking.conf sono nuovi. Le registrazioni esterne sono su SSD e non vengono copiate nei backup applicativi.

## Voce nativa 4.2
Il controller root procd espone un socket Unix limitato al gruppo asterisk. AGI avvia e monitora la chiamata; in ingresso il controller origina un canale Local via AMI, poi accetta il modem quando il dialplan risponde. I contesti v42-cellular-entry/media e v42-cellular-clean sono interni e non inclusi nei contesti SIP. AudioSocket 9020 resta diretto, 9021 è il relay DTMF facoltativo. Numero e token sono validati, il controller possiede al massimo una chiamata.
