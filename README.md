# Ritvara Renewal

Automatizare macOS pentru reînnoirea instalării de dezvoltare Ritvara pe un iPhone personal. În configurația cu un cont Apple Personal Team, profilurile de semnare pot expira după șapte zile. Scriptul verifică termenele și reinstalează aplicația semnată înainte de expirare.

## Cum funcționează

1. Un LaunchAgent pornește la autentificarea pe Mac și la fiecare două ore. O verificare ratată în timpul repausului poate rula la trezire.
2. Componenta locală Ritvara Sync citește proiectul Xcode original și actualizează copia de lucru din `~/Library/Application Support/RitvaraRenewal`. Accesul la `Documents` se aprobă o singură dată prin dialogul macOS. Dacă sincronizarea eșuează, agentul poate folosi ultima copie validă.
3. Scriptul `renew-ios.sh` citește datele de expirare ale profilurilor încorporate în aplicație și în extensia Live Activity. În modul automat încearcă reînnoirea când mai sunt cel mult 72 de ore până la prima expirare.
4. Dacă iPhone-ul este disponibil, Xcode compilează proiectul cu semnare automată. Scriptul verifică dacă ambele profiluri au termene mai noi și suficiente, apoi instalează buildul pe iPhone cu `xcrun devicectl`. Agentul înregistrează buildul ca instalat numai după confirmarea instalării.
5. Dacă iPhone-ul este indisponibil, agentul reîncearcă la următoarea verificare.

## Condiții de rulare

- Mac cu Xcode configurat pentru semnarea proiectului și cu sesiunea utilizatorului deschisă.
- iPhone asociat cu Xcode și accesibil prin rețeaua locală pentru instalarea prin Wi-Fi.
- Acces la `Documents` pentru componenta de sincronizare, acordat prin setările standard de confidențialitate macOS.

## Verificare

Fluxul complet a fost testat prin LaunchAgent. Rularea a sincronizat sursele, a compilat și semnat aplicația și extensia, a instalat Ritvara pe iPhone prin rețeaua locală și a înregistrat noul build. Jurnalele locale se găsesc în `~/Library/Logs/Ritvara/`.

Acest repository conține sursele și documentația automatizării locale.

## Fișiere

| Fișier | Rol |
| --- | --- |
| [renew-ios.sh](renew-ios.sh) | Verifică profilurile, compilează și reinstalează aplicația. |
| [sync-sources.sh](sync-sources.sh) | Pornește sincronizarea și înlocuiește atomic copia de lucru. |
| [RitvaraSync.swift](RitvaraSync.swift) | Componenta locală care solicită acces la Documents și copiază proiectul. |
| [Info.plist](Info.plist) | Metadatele componentei Ritvara Sync și descrierea permisiunii macOS. |
| [com.ritvara.renew.plist](com.ritvara.renew.plist) | Șablon LaunchAgent cu programarea verificărilor. |

Configurația este specifică proiectului Ritvara. Pentru o instalare pe alt Mac, adaptează căile proiectului, schema, numele aplicației și al extensiei, precum și calea buildului inițial deja instalat. Înlocuiește `__HOME__` și `__DEVICE_ID__` din șablon cu valorile locale. ID-ul dispozitivului se poate afla cu `xcrun devicectl list devices`.

## Oprire și repornire

MacBook-ul poate fi închis și pornit normal. După autentificare, LaunchAgent verifică din nou sursele și profilurile. În repaus verificările așteaptă trezirea. Dacă Mac-ul rămâne oprit până după expirarea profilurilor, Ritvara poate deveni temporar indisponibilă până la o reînnoire reușită.

Pentru a opri automatizarea voluntar, așteaptă finalizarea unei eventuale compilări sau instalări înainte de a descărca agentul:

```bash
launchctl print gui/$(id -u)/com.ritvara.renew
launchctl bootout gui/$(id -u)/com.ritvara.renew
launchctl disable gui/$(id -u)/com.ritvara.renew
```

Pentru a reactiva automatizarea:

```bash
launchctl enable gui/$(id -u)/com.ritvara.renew
launchctl bootstrap gui/$(id -u) "$HOME/Library/LaunchAgents/com.ritvara.renew.plist"
```
