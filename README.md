# Camere Rovinietă — aplicația pentru iPhone

Aplicația te anunță când te apropii de camerele de rovinietă de pe traseul Dej – Cluj – Sebeș – Sibiu – Râmnicu Vâlcea – Pitești – București (Jilava) și înapoi. Merge și cu ecranul blocat: îți arată o notificare, îți citește alerta cu voce și o repetă în fiecare minut până confirmi.

Nu ai nevoie de Mac. Aplicația se construiește gratuit pe GitHub (pe un Mac de-al lor) și o pui pe telefon cu **AltStore**, de pe laptopul cu Windows.

---

## Ce e în folder

| Fișier / folder | Ce e |
|---|---|
| `cameras.json` | Lista de camere. Aplicația o descarcă de aici la fiecare pornire. |
| `CameraAlert/Resources/route.json` | Traseul (polilinia de 513 km, de la Dej la Jilava). |
| `tools/build_route.py` | Scriptul care face `route.json` din OSRM și verifică traseul. |
| `tools/camere_pe_traseu.md` | Tabelul cu poziția fiecărei camere pe traseu și grupurile pe fiecare sens. |
| `CameraCore/` | Logica: traseul, sensul de mers, gruparea, alertele. Are teste. |
| `CameraAlert/` | Aplicația propriu-zisă (ecranele, notificările, vocea, GPS-ul). |
| `project.yml` | Descrierea proiectului pentru XcodeGen. |
| `.github/workflows/build.yml` | Rețeta după care GitHub construiește aplicația (`CameraAlert.ipa`). |

---

## Pasul 1. Faci repo-ul pe GitHub

1. Intră pe <https://github.com> și loghează-te.
2. Sus în dreapta: **+** → **New repository**.
3. La **Repository name** scrii de exemplu `camere-rovinieta`.
4. Alegi **Public**. E important:
   - aplicația poate descărca `cameras.json` doar dintr-un repo public;
   - pe repo public, build-urile pe Mac sunt gratuite (pe privat ai doar ~200 de minute pe lună).
   În repo nu e nimic personal: doar codul și lista de camere.
5. Apeși **Create repository**.

### Pui fișierele în repo

Cel mai simplu e cu **GitHub Desktop**:

1. Descarci de la <https://desktop.github.com> și îl instalezi. Te loghezi cu contul de GitHub.
2. **File → Clone repository** → alegi `camere-rovinieta` → la **Local path** alegi de exemplu `D:\GitHub`.
3. Copiezi **tot conținutul** folderului `D:\Rov Camera App\App` (inclusiv folderul `.github` și fișierul `.gitignore`) în `D:\GitHub\camere-rovinieta`.
4. În GitHub Desktop apar fișierele noi. Jos-stânga scrii la **Summary**: `Prima versiune`, apeși **Commit to main**, apoi sus **Push origin**.

---

## Pasul 2. Iei aplicația (`CameraAlert.ipa`) de pe GitHub

După fiecare Push, GitHub construiește singur aplicația (durează 5–10 minute).

1. Pe pagina repo-ului, apeși pe tab-ul **Actions**.
2. Vezi rularea **Build CameraAlert.ipa**. Aștepți să aibă bifă verde ✅. (Dacă are X roșu, deschide-o și trimite-mi ce scrie la pasul roșu.)
3. Intri în rulare. Jos, la **Artifacts**, apeși pe **CameraAlert-ipa-…**. Se descarcă un `.zip`.
4. Dezarhivezi zip-ul (clic dreapta → **Extract All**). Înăuntru e **`CameraAlert.ipa`**.

Poți porni build-ul și de mână: **Actions → Build CameraAlert.ipa → Run workflow**.

---

## Pasul 3. Instalezi AltServer pe laptop (o singură dată)

AltServer are nevoie de iTunes și iCloud **luate de pe site-ul Apple, nu din Microsoft Store** (variantele din Store nu merg cu AltServer).

1. Dacă ai iTunes sau iCloud din Microsoft Store, dezinstalează-le (Setări Windows → Aplicații).
2. Pe <https://faq.altstore.io> (secțiunea pentru Windows) sunt linkurile directe la iTunes și iCloud de pe site-ul Apple. Le descarci și le instalezi pe amândouă. Deschide iCloud o dată și loghează-te cu Apple ID-ul tău.
3. Descarci AltServer pentru Windows de pe <https://altstore.io> și îl instalezi.
4. Pornești **AltServer**. Apare o iconiță cu un romb în colțul din dreapta-jos (lângă ceas; poate fi ascunsă sub săgeata ^).

## Pasul 4. Pui AltStore pe iPhone (o singură dată)

1. Legi iPhone-ul cu cablul la laptop. Pe telefon apeși **Ai încredere (Trust)** și bagi codul.
2. Deschizi **iTunes**, clic pe iconița telefonului, și bifezi **Sincronizează cu acest iPhone prin Wi-Fi**, apoi **Aplică**. (Asta îi permite lui AltServer să reînnoiască aplicația fără cablu.)
3. Clic pe iconița AltServer (romb) → **Install AltStore** → alegi iPhone-ul tău.
4. Bagi Apple ID-ul și parola. Merge un Apple ID gratuit. (Parola o trimite AltServer doar la Apple.)
5. Pe iPhone: **Setări → General → VPN și gestionarea dispozitivelor** → apeși pe Apple ID-ul tău → **Ai încredere**.
6. Pe iPhone: **Setări → Confidențialitate și securitate → Mod dezvoltator** → pornit → telefonul repornește → confirmi **Activează**.

## Pasul 5. Instalezi aplicația

1. Pui `CameraAlert.ipa` pe telefon. Cel mai ușor: îl copiezi în folderul **iCloud Drive** de pe laptop (`C:\Users\<tu>\iCloudDrive`) și îl găsești pe iPhone în aplicația **Fișiere → iCloud Drive**.
2. Deschizi **AltStore** pe iPhone → tab-ul **My Apps** → **+** sus-stânga → alegi `CameraAlert.ipa`.
3. Aștepți să se instaleze (telefonul și laptopul cu AltServer pornit trebuie să fie pe același Wi-Fi, sau cu cablu).
4. Când deschizi aplicația prima dată, răspunde la toate permisiunile:
   - **Locație: „Permite când se folosește aplicația”**, apoi, când te mai întreabă, **„Schimbă în Întotdeauna”**;
   - **Notificări: Permite**;
   - **Microfon** și **Recunoaștere vocală: Permite** (pentru confirmarea cu vocea).

Pentru o versiune nouă a aplicației faci la fel (pasul 2 și pasul 5); datele tale (camerele văzute, jurnalul) rămân.

## Pasul 6. Reînnoirea la 7 zile

Cu Apple ID gratuit, aplicațiile puse cu AltStore merg **7 zile**. Le reînnoiești așa:

- **Automat:** lași laptopul pornit cu AltServer (iconița cu romb) și telefonul pe același Wi-Fi. AltStore le reînnoiește singur, în fundal, din când în când.
- **De mână:** deschizi AltStore → **My Apps** → **Refresh All**. (Laptopul cu AltServer pornit, același Wi-Fi.)
- În **My Apps** vezi câte zile mai are fiecare aplicație. Fă Refresh înainte să pleci în cursă lungă.

**Dacă a expirat** (aplicația nu se mai deschide): nu o șterge! Pornești AltServer pe laptop, pui telefonul pe același Wi-Fi (sau cu cablu), deschizi AltStore și apeși **Refresh All**. Datele rămân.
**Dacă a expirat și AltStore:** clic pe iconița AltServer → **Install AltStore** din nou (ca la pasul 4), apoi Refresh All.

Alte lucruri de știut: cu Apple ID gratuit poți avea maximum 3 aplicații instalate prin AltStore (AltStore e una dintre ele). Ca să nu mai ai nevoie de laptop la reînnoire, există **SideStore**, dar e mai greu de pus.

---

## Cum folosești aplicația

**Ecranul principal:**
- sus: sensul de mers (**Spre București / Spre Cluj**, sau **În afara traseului**) și km-ul pe traseu;
- următoarea cameră de pe sensul tău și câți km mai sunt până la ea;
- **Alerte PORNITE / OPRITE** — când sunt oprite, nici GPS-ul nu mai merge (economisește bateria);
- butonul mare **Am văzut o cameră** — îl apeși când treci pe lângă o cameră; salvează locul, ora, viteza și sensul;
- **Camere văzute** → **Exportă ca JSON** — mi-l trimiți și corectăm `cameras.json`;
- **Jurnal** — ultimele 500 de evenimente (locații, alerte, când a fost oprită aplicația);
- jos: versiunea listei de camere.

**Alertele:**
- **cu 10 km înainte** de prima cameră din grup: notificare cu sunet, textul citit cu voce, ecran **roșu** în aplicație. Camerele mai apropiate de 10 km una de alta sunt un singur grup („Atenție: 3 camere în următorii 14 km — prima: A10 km 28”);
- **la 2,5 km după** ultima cameră din grup: notificare, voce, ecran **verde** („Ai trecut de cele 3 camere”);
- confirmi cu butonul **Am înțeles** (de pe ecran sau de pe notificare, și cu telefonul blocat: apeși lung pe notificare / o tragi în jos) sau **cu vocea**: după ce citește alerta, aplicația ascultă 8 secunde; spui „**am înțeles**”, „**ok**” sau „**gata**”, iar ea răspunde „Confirmat”;
- până confirmi, alerta se repetă **în fiecare minut**, de cel mult 10 ori. Alerta de dinainte se oprește și când treci de prima cameră;
- când stai pe loc (sub 10 km/h mai mult de 2 minute), nu vin alerte noi.

**Modul de test** (ține apăsat 1–2 secunde pe titlul „Camere Rovinietă”): simulează cursa pe traseu, cu 1 km pe secundă, spre București, spre Cluj sau dus-întors. Vezi exact la ce km vin alertele, poți confirma cu butonul sau cu vocea și vezi lista grupurilor pe fiecare sens. **Fă testul ăsta înainte de prima cursă.**

**Înainte de prima cursă, verifică și:**
1. **Setări (din aplicație) → Notificare de probă peste 10 secunde** → blochezi telefonul și vezi că apare cu butonul „Am înțeles”.
2. **Setări → Probă voce + ascultare** → spui „am înțeles”.
3. În **Setări iPhone → Notificări → Camere Rovinietă**: toate pornite, „Banner persistent” e o idee bună. Dacă folosești **Concentrare / Nu deranja** la volan, adaugă aplicația la cele permise.
4. Dacă telefonul e pe **silențios**, notificarea nu sună, dar vocea se aude.

---

## Ce nu e sigur și cum afli

1. **Confirmarea cu vocea cu ecranul stins.** iOS nu lasă de obicei o aplicație să pornească microfonul când e în fundal. Aplicația încearcă oricum (sesiunea audio rămâne activă de la citirea alertei), iar rezultatul îl vezi în **Setări → Ascultare în fundal (ultima)**: „a mers” sau „NU a mers”. Dacă nu merge, confirmi cu butonul de pe notificare (de pe ecranul blocat). Cu aplicația deschisă pe ecran, ascultarea merge.
2. **Recunoașterea în română.** Dacă în **Setări → Recunoaștere în română** scrie „NU există”, confirmarea cu vocea nu se poate și rămâne butonul. Dacă scrie „prin internet”, merge doar cu date mobile.
3. **GPS-ul în fundal pe iOS 27.** Sunt plângeri că iOS oprește localizarea în fundal după câteva minute. Aplicația folosește trei surse de locație ca să nu se oprească, iar în **Jurnal** apare „⚠️ … s fără locații” sau „s-a închis brusc” dacă totuși s-a întâmplat. După primele curse, exportă jurnalul și trimite-mi-l.
4. **Notificările nu sunt „critice”** (cele care sună și pe silențios cer aprobare specială de la Apple, imposibilă cu cont gratuit).
5. **Coordonatele camerelor sunt estimate** (eroare 0,5–2 km). Folosește butonul **Am văzut o cameră**.

**Legal:** e amendă (870–1.160 lei, 4–8 puncte) dacă ții telefonul în mână la volan. Telefonul stă în suport; confirmi cu vocea sau apeși o dată pe ecran.

---

## Cum schimbi lista de camere (fără să refaci aplicația)

1. Pe GitHub, în repo, deschizi `cameras.json` → creionul ✏️ (Edit).
2. Schimbi coordonatele / adaugi camere. **Mărești `"versiune"`** (de exemplu din 1 în 2) — altfel aplicația nu ia lista nouă.
3. **Commit changes**.
4. La următoarea pornire, aplicația descarcă lista nouă (poate dura câteva minute până o vede GitHub). În Jurnal apare „Lista de camere actualizată… versiunea 2”. Sau: **Setări → Verifică acum dacă e o listă nouă**.

Câmpuri: `id` (unic), `nume`, `lat`, `lon`, `sens` (`spre_bucuresti`, `spre_cluj` sau `ambele`), `precizie_km`.
O cameră nouă trebuie să fie pe traseu (sub 1,5 km de el) ca să primești alertă cu 10 km înainte; altfel o prinzi doar în modul „în afara traseului”.

## Cum refaci traseul

Doar dacă se schimbă drumul. Pe laptop, cu Python instalat, în folderul repo-ului:

```powershell
python tools/build_route.py
```

Scriptul ia traseul de la OSRM, verifică ordinea drumurilor (DN1C → DN1N → DEx4 → A3 → A10 → A1 → DN7 → A1 → A0), că trece pe la Dedulești și nu pe la Curtea de Argeș, că nu se suprapune pe el însuși, și te avertizează dacă o cameră e la peste 2 km de traseu. Rescrie `route.json` și `tools/camere_pe_traseu.md`. Apoi Commit + Push și instalezi noul `.ipa`.

**Notă despre Someșeni:** traseul trece pe centura Apahida–Vâlcele (DN1N), fără să intre în Someșeni. Un dus-întors până în Someșeni ar face linia să treacă de două ori pe același drum și aplicația n-ar mai ști sensul. Când ești în Someșeni (la câțiva km de centură), aplicația e în modul „În afara traseului” și te anunță de camerele aflate la sub 10 km în linie dreaptă, dacă te apropii de ele.
