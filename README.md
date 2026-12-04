# OVH DNS Manager

[![License: GPL v3+](https://img.shields.io/badge/License-GPLv3%2B-blue.svg)](LICENSE)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)](https://learn.microsoft.com/powershell/)
[![Platform](https://img.shields.io/badge/Platform-Windows-0078D4)](#requirements)

[English](#english) | [Italiano](#italiano)

## Interface preview / Anteprima interfaccia

Actual Windows Forms screenshots with fictitious account names and DNS records. The interface layout and localized controls are preserved. These screenshots show v1.0.1, before the Edit record button was added.

Schermate reali di Windows Forms con nomi account e record DNS fittizi. Il layout e i controlli localizzati sono quelli originali. Le schermate mostrano la v1.0.1, prima del pulsante Modifica record.

### English UI

![OVH DNS Manager — English interface](docs/images/main-window-en.png)

### Interfaccia italiana

![OVH DNS Manager — interfaccia italiana](docs/images/main-window-it.png)


## English

A standalone PowerShell/Windows Forms utility for managing OVHcloud DNS zones without opening the OVHcloud control panel. No external PowerShell modules are required.

### Features

- Automatic discovery of accessible DNS zones and display of their records.
- Search and sort by record ID, subdomain, type, target and TTL.
- Add, edit and delete records, with confirmation before deletion. Edit records in place by selecting a row or double-clicking it; the record type is read-only.
- Record types available in the interface: A, AAAA, CAA, CNAME, DKIM, DMARC, DNAME, LOC, MX, NAPTR, NS, PTR, SPF, SRV, SSHFP, TLSA and TXT (subject to OVH API validation).
- Automatic publication after record changes, with manual publication available.
- Native `.zone` file export for one zone or all accessible zones, in timestamped folders.
- Restore a zone from a backup, with explicit confirmation, filename and optional `$ORIGIN` checks, mandatory pre-restore backup and import task monitoring.
- Signed REST API requests and automatic server time synchronization.
- Multiple named OVH accounts stored in Windows Credential Manager, with profile creation, editing/renaming, deletion, optional default profile and temporary sessions.
- Italian/English interface selected automatically from the Windows UI culture. English is the fallback.

### Requirements

- Windows with Windows PowerShell 5.1 or later (PowerShell 7 on Windows is also supported by design).
- STA execution mode and .NET Windows Forms.
- An OVHcloud account with API credentials and access to at least one DNS zone.
- HTTPS connectivity to the configured OVHcloud API endpoint.

Administrator privileges are not required. No installation or external module is needed.

### API credentials

Create an API token for your account region ([EU](https://eu.api.ovh.com/createToken/), [CA](https://ca.api.ovh.com/createToken/), [US](https://api.us.ovhcloud.com/createToken/)) and obtain the Application Key (AK), Application Secret (AS) and Consumer Key (CK).

For this utility, the following DNS-scoped rules are sufficient in scope (the account itself must also be authorized to perform the operations):

| Method | Path |
| --- | --- |
| GET | `/domain/zone*` |
| POST | `/domain/zone*` |
| PUT | `/domain/zone*` |
| DELETE | `/domain/zone*` |

`PUT` is required to edit existing records. Avoid granting unrestricted account-wide access (`/*`) to credentials dedicated to this utility.

For finer-grained permissions, use the following routes:

| Method | Path | Purpose |
| --- | --- | --- |
| GET | `/domain/zone` | List zones |
| GET | `/domain/zone/*/record` | List record IDs |
| GET | `/domain/zone/*/record/*` | Read records |
| POST | `/domain/zone/*/record` | Add record |
| PUT | `/domain/zone/*/record/*` | Edit record |
| DELETE | `/domain/zone/*/record/*` | Delete record |
| POST | `/domain/zone/*/refresh` | Publish changes |
| GET | `/domain/zone/*/export` | Export / pre-restore backup |
| POST | `/domain/zone/*/import` | Restore zone |
| GET | `/domain/zone/*/task/*` | Monitor import task |

The public `/auth/time` endpoint is used for clock synchronization. If OVH returns `403` / `This call has not been granted`, check the token permissions and regenerate the token if necessary.

### Configuration and launch

Download `OVH-DNS-Manager.ps1`. No API credentials belong in the script. The only optional language setting is:

```powershell
$OvhLanguage = 'auto'
```

On first launch, click **New**, choose a unique profile name and the API region (EU, CA or US), enter AK, AS and CK, and click **Save and connect**. The application verifies credentials by listing accessible DNS zones before saving. Choose the correct region for your account; available DNS features may differ by region.

- **Connect** connects to the selected saved profile. Selecting a different profile immediately disconnects the previous account and clears its zones and records.
- **Edit** updates credentials, endpoint or name after validation; the profile ID remains unchanged.
- **Delete** removes the local profile, not the token on OVHcloud.
- **Set default** selects the profile to connect automatically at startup; **Clear default** disables auto-connection.
- **Temporary** connects without saving credentials. **Disconnect** clears the current session but does not delete saved profiles.

Profiles are stored as generic credentials under `Leproide/OVH-DNS-Manager/Profiles/<GUID>`; their display name is the credential username. The separate `Leproide/OVH-DNS-Manager/Default` entry stores only the default profile ID. Windows protects these entries for the current user on the local machine. They are not exported with DNS backups or stored in the repository. You can also remove them from Windows Credential Manager. A process running as the same Windows user may read them; the store is not protection against same-user malware. API secrets are necessarily present in process memory during use.

Language values: `auto` (Italian for `it-*`, English otherwise), `it`, `en`. Native Windows dialogs and server-generated errors may follow the OS or API language independently.

From PowerShell in the script directory:

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File ".\OVH-DNS-Manager.ps1"
```

To create a desktop shortcut, use this target and replace the example path with the actual location:

```text
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Tools\OVH-DNS-Manager.ps1"
```

Use `pwsh.exe` instead of `powershell.exe` if you prefer PowerShell 7. The execution policy override applies only to the launched process; only run trusted scripts.

### Usage

1. Connect and select a DNS zone from the dropdown.
2. Use the record table and search field to locate records.
3. Click **Add record**, **Edit record** or **Delete record** as appropriate. Double-clicking an existing row also opens the edit dialog. Subdomain, target and TTL can be edited; OVH does not support changing the record type in place. Saving unchanged values does not send an update. For the zone apex, enter `@` or leave the subdomain empty. TTL `0` uses the zone default.
4. Changes are automatically submitted for publication. **Force publish** retries publication without repeating the underlying change. It publishes all pending changes in the selected zone, including changes made elsewhere.

### Backup and restore

**Backup zone** exports the selected zone; **Backup all zones** exports all accessible zones. Choose an output folder. Each run creates a timestamped `OVH-DNS-Backup_...` subfolder with one `<domain>.zone` file per successful export. Partial failures are recorded in `ERRORS.txt` (English) or `ERRORI.txt` (Italian).

Exports are native OVH zone files, saved directly from `GET /domain/zone/{zoneName}/export` as UTF-8 without BOM. They are not an application-specific backup format: you can also import them through the OVHcloud Control Panel (DNS zone → Import a file) or the OVH API. Other DNS providers and BIND may accept the zone file, subject to their syntax and record-type requirements.

**Restore zone** replaces the selected zone with the contents of a matching `<domain>.zone` backup. The script checks the filename, validates a declared initial `$ORIGIN` when present, rejects empty files, and asks for confirmation. It creates a mandatory backup in `OVH-DNS-PreRestore_...` alongside the source file; failure aborts the restore before sending an import request. The script waits for OVH's import task to finish before requesting publication.

**Warning:** restore replaces the zone; it does not merge records. Filename and `$ORIGIN` checks are not a full zone-file validation. If task monitoring times out or the outcome is uncertain, check OVH before retrying or publishing. A backup covers DNS zone contents, not domain registration settings, DNSSEC configuration or other account services. Publication does not guarantee immediate global DNS propagation.

### Security and limitations

- Keep API secrets out of Git repositories. If you used an earlier release with hardcoded credentials, delete the private copy when no longer needed and rotate/revoke exposed credentials. The new version does not migrate hardcoded credentials.
- Treat zone exports as potentially sensitive infrastructure information. Do not publish production backups.
- Only zones accessible through the OVH DNS zone API are listed, not every registered domain.
- API calls are synchronous, so large zones and restore tasks can temporarily make the GUI unresponsive.
- This project is independent and is not an official OVHcloud product.

## Italiano

Utility standalone in PowerShell e Windows Forms per gestire le zone DNS OVHcloud senza aprire il pannello web. Non richiede moduli PowerShell esterni.

### Funzionalità

- Rilevamento automatico delle zone DNS accessibili e visualizzazione dei record.
- Ricerca e ordinamento per ID, sottodominio, tipo, destinazione e TTL.
- Aggiunta, modifica e cancellazione dei record, con conferma prima della cancellazione. Modifica diretta tramite pulsante o doppio clic; il tipo rimane in sola lettura.
- Tipi disponibili nella GUI: A, AAAA, CAA, CNAME, DKIM, DMARC, DNAME, LOC, MX, NAPTR, NS, PTR, SPF, SRV, SSHFP, TLSA e TXT (soggetti alla validazione dell'API OVH).
- Pubblicazione automatica dopo le modifiche, con possibilità di pubblicazione manuale.
- Backup nativo `.zone` di una singola zona o di tutte le zone accessibili, in cartelle con data e ora.
- Ripristino da backup con conferma, verifica del nome del file e dell'eventuale `$ORIGIN`, backup preventivo obbligatorio e monitoraggio del task di importazione.
- Richieste REST firmate e sincronizzazione automatica dell'orario con OVH.
- Profili OVH multipli in Gestione credenziali di Windows: creazione, modifica/rinomina, eliminazione, profilo predefinito e sessioni temporanee.
- Interfaccia italiana o inglese in base alla lingua dell'interfaccia di Windows; inglese come fallback.

### Requisiti

Windows, Windows PowerShell 5.1 o successivo (compatibilità prevista anche con PowerShell 7 su Windows), modalità STA, Windows Forms, credenziali API OVHcloud e connettività HTTPS verso l'endpoint API configurato. Non servono privilegi amministrativi né installazione di moduli esterni.

### Credenziali API

Genera AK, AS e CK per la regione del tuo account: [EU](https://eu.api.ovh.com/createToken/), [CA](https://ca.api.ovh.com/createToken/), [US](https://api.us.ovhcloud.com/createToken/).

| Metodo | Path |
| --- | --- |
| GET | `/domain/zone*` |
| POST | `/domain/zone*` |
| PUT | `/domain/zone*` |
| DELETE | `/domain/zone*` |

Il permesso `PUT` è necessario per modificare i record esistenti. Per i permessi granulari consulta la [tabella nella sezione inglese](#api-credentials). Evita permessi sull'intero account (`/*`) se le credenziali servono solo per il DNS. In caso di `403` / `This call has not been granted`, verifica i permessi e rigenera il token se necessario.

### Configurazione e avvio

Scarica `OVH-DNS-Manager.ps1`. Non inserire credenziali nello script. L'unica impostazione opzionale della lingua è:

```powershell
$OvhLanguage = 'auto'
```

Al primo avvio premi **Nuovo**, scegli un nome univoco e l'endpoint (EU, CA o US), inserisci AK, AS e CK e premi **Salva e connetti**. Le credenziali vengono verificate tramite l'elenco delle zone accessibili prima di essere salvate. Seleziona la regione corretta per l'account; le funzioni DNS disponibili possono variare per regione.

- **Connetti** apre il profilo selezionato. Cambiare profilo disconnette immediatamente l'account precedente e azzera zone e record.
- **Modifica** aggiorna nome, credenziali o endpoint dopo la verifica, mantenendo lo stesso ID.
- **Elimina** rimuove il profilo locale, senza revocare il token OVHcloud.
- **Predefinito** abilita la connessione automatica all'avvio; **Togli predef.** la disabilita.
- **Temporaneo** connette senza salvare credenziali. **Disconnetti** azzera la sessione senza eliminare i profili.

I profili sono credenziali generiche `Leproide/OVH-DNS-Manager/Profiles/<GUID>`, con il nome del profilo nel campo Nome utente. La credenziale separata `Leproide/OVH-DNS-Manager/Default` conserva soltanto l'ID predefinito. Windows protegge queste voci per l'utente corrente sulla macchina locale. Non sono incluse nei backup DNS o nel repository. Puoi rimuoverle anche da Gestione credenziali di Windows. Un processo eseguito come lo stesso utente può leggerle: non è una protezione contro malware con gli stessi privilegi. Durante l'uso i segreti devono essere presenti in memoria.

Lingua: `auto` (italiano per `it-*`, inglese negli altri casi), `it`, `en`. Le finestre native di Windows e gli errori restituiti dall'API possono mantenere la lingua del sistema o del server.

Avvio da PowerShell nella cartella dello script:

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File ".\OVH-DNS-Manager.ps1"
```

Destinazione di un collegamento desktop (sostituisci il percorso):

```text
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Tools\OVH-DNS-Manager.ps1"
```

Per PowerShell 7 usa `pwsh.exe`. L'override della execution policy è limitato al processo avviato; esegui solo script attendibili.

### Utilizzo

1. Connettiti e seleziona la zona DNS dal menu a tendina.
2. Cerca i record nella tabella.
3. Usa **Aggiungi record**, **Modifica record** o **Elimina record**. Anche il doppio clic su una riga apre la modifica. Puoi cambiare sottodominio, destinazione e TTL; OVH non permette di cambiare il tipo direttamente. Se non cambi alcun valore non viene inviata una modifica. Per il dominio principale usa `@` o lascia vuoto il sottodominio. TTL `0` usa il valore predefinito della zona.
4. Le modifiche vengono inviate automaticamente per la pubblicazione. **Forza pubblicazione** permette di riprovare senza ripetere la modifica; pubblica tutte le modifiche pendenti della zona, anche quelle effettuate altrove.

### Backup e ripristino

**Backup zona** esporta la zona selezionata; **Backup tutte le zone** esporta tutte le zone accessibili. Scegli la cartella di destinazione. Ogni esecuzione crea una sottocartella `OVH-DNS-Backup_...` contenente un file `<dominio>.zone` per ogni esportazione riuscita. Gli eventuali errori vengono salvati in `ERRORI.txt` (italiano) o `ERRORS.txt` (inglese).

Le esportazioni sono file di zona nativi OVH, salvati direttamente dalla risposta di `GET /domain/zone/{zoneName}/export` in UTF-8 senza BOM. Non sono un formato proprietario dell’applicazione: puoi importarli anche dal Manager OVHcloud (Zona DNS → Importa un file) o tramite API OVH. BIND e altri provider DNS possono accettarli, previa verifica della sintassi e dei tipi di record supportati.

**Ripristina zona** sostituisce la zona selezionata con il contenuto del backup `<dominio>.zone`. Lo script controlla il nome del file, l'eventuale direttiva iniziale `$ORIGIN`, rifiuta file vuoti e chiede conferma. Prima dell'importazione crea un backup obbligatorio in una sottocartella `OVH-DNS-PreRestore_...` accanto al file sorgente. Se il backup fallisce, il ripristino viene annullato senza inviare modifiche. La pubblicazione viene richiesta soltanto dopo il completamento del task di importazione OVH.

**Attenzione:** il ripristino sostituisce la zona, non unisce i record. I controlli sul nome e su `$ORIGIN` non costituiscono una validazione completa del file. In caso di timeout o esito incerto, verifica il task su OVH prima di ripetere l'importazione o pubblicare. Il backup riguarda il contenuto della zona DNS, non registrazione, DNSSEC o altri servizi. La pubblicazione non garantisce una propagazione globale immediata.

### Sicurezza e limitazioni

- Non pubblicare credenziali API su GitHub. Se usavi una versione precedente con credenziali hardcoded, elimina le copie private non più necessarie e ruota/revoca eventuali credenziali esposte. La nuova versione non importa automaticamente i segreti dalle vecchie copie.
- I backup delle zone possono contenere informazioni infrastrutturali riservate. Non pubblicarli.
- Vengono elencate le zone accessibili tramite API, non necessariamente tutti i domini registrati.
- Le chiamate API sono sincrone; durante operazioni lunghe l'interfaccia può risultare temporaneamente bloccata.
- Progetto indipendente, non ufficiale OVHcloud.

## Author / Autore

Leproide — <https://github.com/Leproide>

## License / Licenza

Copyright (C) 2026 https://github.com/Leproide

SPDX-License-Identifier: `GPL-3.0-or-later`

Released under the GNU General Public License, version 3 or (at your option) any later version. See [LICENSE](LICENSE).

Distribuito secondo la GNU General Public License, versione 3 o, a scelta, qualsiasi versione successiva. Vedi [LICENSE](LICENSE).

## References / Riferimenti

- [OVHcloud API console](https://api.ovh.com/console/)
- [OVHcloud API token creation](https://auth.eu.ovhcloud.com/api/createToken)
- [GNU General Public License v3](https://www.gnu.org/licenses/gpl-3.0.html)

- [Windows Credential Manager: CREDENTIALW](https://learn.microsoft.com/windows/win32/api/wincred/ns-wincred-credentialw)
- [OVHcloud official API SDK endpoints](https://github.com/ovh/python-ovh)
