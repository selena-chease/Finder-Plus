# Finder Plus – részletes felhasználói útmutató

2027. január 1. · Finder Plus 2.0

Rövid bemutató a [README](README.md) fájlban olvasható (angolul). Az útmutató [angolul](USER_GUIDE.en.md) is elérhető.

- [Bevezetés](#bevezetés)
- [A felület](#a-felület)
- [Kezdőlap és widgetek](#kezdőlap-és-widgetek)
- [Keresés és gyorskeresők](#keresés-és-gyorskeresők)
- [Mappák metszete, uniója és különbsége](#mappák-metszete-uniója-és-különbsége)
- [Fájlműveletek](#fájlműveletek)
- [Tárhely-optimalizálás: mit töröl és mit nem](#tárhely-optimalizálás-mit-töröl-és-mit-nem)
- [Tárhelylencse: mi foglalja a helyet?](#tárhelylencse-mi-foglalja-a-helyet)
- [Mappák rendbetétele](#mappák-rendbetétele)
- [Szinkronizálás](#szinkronizálás)
- [Címkék](#címkék)
- [Munkaterületek](#munkaterületek)
- [Gyűjtemények](#gyűjtemények)
- [Jelszavas védelem](#jelszavas-védelem)
- [iPhone, hálózat és Ejtőpolc](#iphone-hálózat-és-ejtőpolc)
- [Előnézet és megosztás](#előnézet-és-megosztás)
- [Fejlesztői eszközök](#fejlesztői-eszközök)
- [Beállítások és adatkezelés](#beállítások-és-adatkezelés)
- [Billentyűparancsok](#billentyűparancsok)
- [Hibaelhárítás és gyakori kérdések](#hibaelhárítás-és-gyakori-kérdések)
- [Tesztek](#tesztek)

## Bevezetés

A Finder Plus egy natív macOS fájlkezelő: ugyanazokat a fájlokat mutatja, mint a Finder, de lapokkal, több panellel, halmazműveletekkel, tárhely-optimalizálással és titkosítással egészíti ki. A fájljai a helyükön maradnak; a program nem épít belőlük saját könyvtárat.

Az útmutató a 2.0-s verzió forráskódja alapján készült. Minden funkciónál szerepel a használat, és az is, hogy a program mi alapján dönt.

### Telepítés

A programhoz macOS 15 vagy újabb kell. Forráskódból egy paranccsal elkészíthető; ehhez az Xcode parancssori eszközeire van szükség, teljes Xcode-projektre nem.

```bash
./build.sh
```

A kész `Finder Plus.app` a projekt mappájába kerül. Az alkalmazás helyben (ad hoc) van aláírva, megerősített futtatókörnyezettel (hardened runtime), és nem fut homokozóban, mert különben nem érné el a mappáit, a hálózati meghajtókat és a Terminalt.

### Engedélyek

A program engedély nélkül is elindul, de a macOS a védett mappáknál rákérdez, már akkor is, amikor csak megjelennek, mert a program minden mappa elemszámát és méretét kiolvassa. Ha ezt el szeretné kerülni, adjon neki **Teljes lemezhozzáférést**: Rendszerbeállítások → Adatvédelem és biztonság → Teljes lemezhozzáférés, majd indítsa újra a programot.

| Funkció | Kell hozzá Teljes lemezhozzáférés? |
| --- | --- |
| Böngészés, másolás, keresés névre | Nem, legfeljebb mappánként kérdez a macOS |
| A Kuka megnyitása, keresés a Kukában, visszahelyezés, ürítés | Igen |
| A Kuka kategória a tárhelytisztításban | Igen |
| Mail-mellékletek a tárhelytisztításban | Igen, a Mail mappája védett |

A Teljes lemezhozzáférés általában kiváltja a mappánkénti engedélyeket. Rendszergazdai jogot nem ad, a fájlok jogosultságait nem kerüli meg, és a helyi hálózat vagy az eszközök elérésére nem vonatkozik.

A tárhelytisztítás és a csomagok vizsgálata az eszköz megnyitásakor indul, nem a program indításakor. A Kezdőlapon bekapcsolt widgetek bármikor olvashatják a hozzájuk tartozó mappát.

### Mi megy ki az internetre?

A fájlkezelés, a keresés, a képkonvertálás és a titkosítás teljes egészében a gépen fut. A program az alábbi esetekben használ hálózatot:

- Az időjárás-widget a kiválasztott város koordinátáit küldi el az Open-Meteo szolgáltatásnak. Az Ön tartózkodási helyét nem kérdezi le.
- A hálózati szerverek keresése és csatolása csak akkor indul, ha Ön kéri.
- A Mac gépek közötti [szinkronizálás](#szinkronizálás-a-mac-gépek-között) alapesetben ki van kapcsolva. Bekapcsolva a program egyetlen fájlt ír az Ön iCloud Drive-jába, ezt a macOS tölti fel.
- A Markdown-dokumentumok távoli képeit letiltja, amíg egyenként be nem tölti őket.
- A [Git menü](#git) **Push** és **Pull** parancsa a tároló szerveréhez kapcsolódik, de csak akkor, ha Ön kiadja.
- Az [iPhone-hozzáférés](#iphone-hozzáférés) alapesetben ki van kapcsolva. Bekapcsolva az iPhone közvetlenül, a saját hálózatán belül kapcsolódik a Machez; semmi nem megy át az interneten, és a program csak a magánhálózati című eszközöknek válaszol.

## A felület

Az ablak négy részből áll: bal oldalon az oldalsáv, felül a lapok és a műveletek, középen a mappa tartalma, jobb oldalon a kikapcsolható infópanel. Az alsó sávban az útvonal, az elemek száma, a kijelölés mérete és a szabad hely látszik.

### Oldalsáv

Az oldalsáv csoportjai: Kezdőlap, Helyek, Meghajtók, Munkaterületek, Gyűjtemények, Kedvencek, Címkék, Hálózat és Eszközök. A **⌥⌘S** elrejti vagy visszahozza.

- A sorokat egy csoporton belül húzással rendezheti át.
- A **Helyek** egy sorára ejtett fájl abba a mappába kerül, a Kukára ejtett a Kukába.
- A **Kedvencek** közé ejtett fájl vagy mappa mindig új kedvenc lesz ott, ahol a vonal látszik. Az eredeti a helyén marad, és nem kerül a mutató alatti mappába.
- A szélességét a szélének húzásával állíthatja be, a program megjegyzi. A szélére duplán kattintva visszaáll az eredeti szélesség.
- A leválasztható meghajtók sora végén kiadás gomb van.
- Az AirDrop a fejlécben a **Megosztás** gomb mellett és a **Fájl** menüben van: a kijelölt fájlokat elküldi, kijelölés nélkül az [AirDrop-oldalt](#airdrop) nyitja meg, vagy a Finder AirDrop-ablakát, ha a Beállításokban azt választotta.
- A **Helyek** alatti **AirDrop** ugyanezt nyitja meg. A ráejtett fájlok az AirDrop-oldalon várnak, amíg el nem küldi őket; ha a Finder ablakát választotta, rögtön a macOS küldőablaka nyílik meg. A sor a **Beállítások → Funkciók** lapon vagy a helyi menüjének **Eltávolítás az oldalsávról** parancsával rejthető el.
- A Meghajtók csoport első sora a Mac neve: ez a [számítógép oldalát](#a-számítógép-oldala) nyitja meg.
- Az iPhone csak akkor látszik a Helyek között, ha csatlakoztatva van.
- Jobb kattintással átnevezheti vagy eltávolíthatja őket. Az átnevezés csak az oldalsáv feliratát érinti, a mappát nem.
- A **Helyek** és a **Meghajtók** sorainak más ikont is adhat: kattintson a sorra jobb gombbal, válassza az **Ikon módosítása…** parancsot, majd egy ikont a több mint 250 elemű listából. A sor azonnal változik, így többet is kipróbálhat. Az eredeti ikont a lista tetején az **Alapértelmezett** hozza vissza.
- Az eltávolított beépített sorokat a csoport fejlécén jobb kattintással, az **Eltávolított elemek megjelenítése** paranccsal hozhatja vissza.
- A **Beállítások → Ablak és lapok** lapon az [Ejtőpolcot](#ejtőpolc) az oldalsáv tetejére, a megnyitott lapokat pedig az oldalsávba teheti.
- A Munkaterületek, a Gyűjtemények, a Kedvencek és a Hálózat csoport teljesen elrejthető a **Beállítások → Funkciók** lapon. A mentett elemek megmaradnak, a csatlakoztatott szerver csatlakoztatva marad.

### Fejléc és állapotsor

A fejléc közepén az aktuális hely neve áll, bal oldalon az oldalsáv, valamint a vissza- és előrelépés gombjai. Jobb oldalon, a keresőmező mellett a mappa műveletei vannak: például a megosztás, az AirDrop, az új mappa, a rendrakás, a Terminal, a szerkesztő, a kedvencek, a rejtett fájlok és a frissítés. Ha az ablak keskenyebb lesz, a feliratok ikonokká alakulnak, az összetartozó gombok pedig menükbe kerülnek; a legkeskenyebb ablakban a keresőmező is rövidebb lesz.

Az új ablak a legutóbb használt ablak méretében nyílik meg, újraindítás után is. Az ablak 720 pont szélesre húzható össze, így egy MacBook képernyőjének felén is elfér. Az oldalak követik az ablakot: keskeny ablakban a Telepített csomagok oldal két sorban mutat egy csomagot, a Tárhelylencse a rajzot a lista fölé teszi, az MI-ügynökök oldalon a használat a helyi szerverek fölé kerül, az oldalcím melletti gombok pedig a cím alá. Ha egy oldalnak még így is több hely kell, mint amennyi az oldalsáv mellett marad, oldalra görgethető; az oldalsáv elrejtésével (**⌥⌘S**) több helyet kap.

Az alsó állapotsor bal oldalán az útvonal látszik; bármelyik részére kattintva oda léphet. A felhőmappák a megszokott nevükön szerepelnek (például iCloud Drive vagy Google Drive), az indítólemez pedig `/` helyett a saját nevén. Jobb oldalon az elemek száma, a kijelölés mérete és a lemez szabad helye áll. Amíg a program a mappát olvassa, a szám helyén a **Betöltés…** felirat látszik.

### Megjelenés és mozgás

A macOS 26-os és újabb változatain a fejléc gombcsoportjai, a keresőmező, a kiválasztott lap, a rövid üzenetek és a Bepillantás ablaka az Apple Liquid Glass üvegéből készülnek. A macOS 15-ön ugyanilyen alakúak, de egyszínűek. A fejlécen, az oldalsávon, a lapsávon és az állapotsoron kissé átdereng az íróasztal. A fájlok mindig egyszínű háttér előtt vannak.

A mappa tartalma kissé jobbról csúszik be, ha mélyebbre vagy előre lép, és balról, ha visszalép. A lapok a választott lap felőli oldalról csúsznak be, a nézetek és az oldalak pedig áttűnnek. Közben is kattinthat és gépelhet.

A program követi a macOS beállításait a **Rendszerbeállítások → Kisegítő lehetőségek** alatt: az **Átlátszóság csökkentése** vagy a **Kontraszt növelése** mellett ezek a sávok egyszínűek, a **Mozgás csökkentése** mellett pedig váltáskor semmi nem csúszik vagy tűnik be.

### Korábban megnyitott mappák

Ha visszatér egy mappába, az elemei azonnal megjelennek, úgy, ahogy a program legutóbb beolvasta őket. Ezután újra beolvassa a mappát, és megmutatja, ami változott, többnyire a másodperc töredéke alatt. Kilépésig legfeljebb 40 mappát jegyez meg, összesen 40 000 elemmel. Ebből semmi nem kerül a lemezre.

### A számítógép oldala

A **⇧⌘C** vagy az oldalsávon a Mac neve egy oldalon mutatja az indítólemezt, a cserélhető és a távoli köteteket, mindegyiket a szabad helyével. Ide jut akkor is, ha egy meghajtó legfelső mappájából a **⌘↑** billentyűvel feljebb lép.

- A meghajtók is megjeleníthetők mind az öt [nézetben](#nézetek), rendezhetők név, típus, dátum és méret szerint, ikonnézetben pedig csoportosíthatók is. Az oldal a saját nézetét használja, nem a mappákét. A panelek és az előnézeti panel is ugyanúgy működnek, mint a mappáknál.
- Ikonnézetben a meghajtók ikonmérete és távolsága ugyanaz, mint a fájloké. Az állapotsor jobb szélén lévő csúszka itt és a mappákban egyszerre állítja a méretet.
- Fa- és oszlopnézetben a meghajtók tartalma helyben is bejárható, és a benne lévő fájlokkal a szokásos műveletek végezhetők el.
- A nyilak, a gépelés, a **Szóköz**, a **⌘Y**, a **⌘↓** és a **⌘I** a kijelölt meghajtóra hatnak. A meghajtó infóablaka a kapacitást és a szabad helyet mutatja, a fájlokat nem számolja össze.
- A helyi menüből új lapon, a Terminalban vagy a szerkesztőben is megnyithatja a meghajtót, és a **Kiadás** paranccsal leválaszthatja.
- A kijelölt meghajtót a **Return** billentyűvel vagy a helyi menü **Átnevezés…** parancsával nevezheti át. A rajta megnyitott lapok és a kedvencek követik az új nevet. Távoli és csak olvasható kötet nem nevezhető át, és az átnevezés nem vonható vissza a ⌘Z-vel.
- A **Hálózat** ikon a szerverhez csatlakozás ablakát nyitja meg.
- Az oldal egy lapon vagy panelen belül nyílik meg, mint egy mappa, és a program a lappal együtt visszaállítja. Fájlt másolni vagy áthelyezni nem lehet rá, ezért a címkék, a megosztás és a törlés gombja itt nem látszik.

### Lapok

Minden lap saját mappával, nézettel és panelelrendezéssel rendelkezik. Új lap: **⌘T** vagy a **+** gomb, bezárás: **⌘W**, váltás: **⌃Tab** és **⌃⇧Tab**. Jobb kattintással rögzítheti, megkettőzheti, átnevezheti vagy színezheti a lapot. Húzással átrendezheti a lapokat: egy vonal mutatja, hová kerül a lap. A rögzített lapot a ⌘W nem zárja be. A program alapesetben a következő indításkor visszaállítja a lapokat.

Amire az oldalsávon kattint, az mindig a kiválasztott lapon és panelen nyílik meg, akkor is, ha egy másik lap már ugyanazt mutatja.

A **Kezdőlap** kivételével minden oldal lapon jelenik meg: a mappák, a számítógép oldala és a címkék mellett a Tárhelytisztítás, a Tárhelylencse, a munkaterületek, a gyűjtemények, a Markdown-fájlok és a többi eszköz is. Egy eszköz vagy munkaterület az egész lapot kitölti; a **Vissza** az ott lévő mappához vagy felosztott panelekhez visz vissza. A Kezdőlap kártyái saját lapon nyitják meg az oldalukat, vagy arra a lapra visznek, amelyik már mutatja.

A [keresés találatai](#keresés-és-gyorskeresők) is a kiválasztott lapon jelennek meg, és a lap a keresésről kapja a nevét. Minden lap megőrzi a saját keresését, amíg egy másikon dolgozik. A Kezdőlapon indított keresés a Kezdőlapon marad. A program az oldalakat a lapokkal együtt visszaállítja, a kereséseket viszont nem menti: az ilyen lap a mappájával nyílik meg.

Fájlt vagy mappát másik lapra is húzhat: tartsa egy pillanatig a lap füle fölött, és amikor a lap megnyílik, engedje el a mappában vagy annak egyik almappáján. Ha magán a fülön engedi el, semmi nem kerül át.

A lapok az ablak tetején vagy az oldalsávban lehetnek. A felső lapoknak három stílusuk van: **Liquid Glass**, a teljes szélességű **Finder** és a macOS Sequoia lapjaihoz hasonló **Klasszikus**. Mindkettőt a **Beállítások → Ablak és lapok → Lapok** részben választhatja ki.

Az új lap alapesetben az aktív panel másolata: ugyanaz a mappa, ugyanazzal a nézettel. A **Beállítások → Ablak és lapok → Új ablakok, lapok és panelek** részben azt is választhatja, hogy a [számítógép oldalával](#a-számítógép-oldala) nyíljon meg.

### Nézetek

| Nézet | Billentyű | Mire jó? |
| --- | --- | --- |
| Ikonok | ⌘1 | Áttekintés előnézeti képekkel; csak itt lehet csoportosítani |
| Lista | ⌘2 | Minden elem külön kártyán, kis előnézeti képpel, részletekkel, mérettel és dátummal |
| Galéria | ⌘3 | Képek és dokumentumok nagy előnézettel, a mappák és az alkalmazások egyetlen nagy ikonnal; az előnézet kitölti a helyét, magassága az alatta lévő sávval húzható, és a program megjegyzi |
| Oszlopok | ⌘4 | Mélyen egymásba ágyazott mappák. A kijelölt fájl előnézete jobb oldalon látszik, ha az infópanel nincs nyitva. Az oszlop utáni vonal húzásával állítható a szélesség, amelyet a program megjegyez; dupla kattintásra visszaáll az eredeti |
| Fa | ⌘5 | A mappák helyben nyílnak ki a → és ← billentyűvel; a program megjegyzi, melyik volt nyitva |

Ikonnézetben az üres területről indított húzás minden elemet kijelöl, amelyet a téglalap érint. A húzott elem ikonja akkora marad, mint a nézetben, és több elem az egymáshoz képesti helyét is megtartja. Üres területnek számít a kártyákon az ikon és a név körüli margó is. A **Hagyományos Finder** mappaikonokkal a kijelölés is olyan, mint a Finderben: szürke lap az ikon és színes sáv a név mögött. A **⇧** megtartja a korábbi kijelölést, a **⌘** megfordítja az érintett elemekét; a nézet szélénél a mappa magától gördül.

A jobb gombos kattintás, vagy a kattintás lenyomott **⌃** billentyűvel, úgy működik, mint a Finderben:

- **Kijelölt elemen:** a menü minden kijelölt elemre vonatkozik.
- **Más elemen, ikon- vagy galérianézetben:** csak azt az elemet jelöli ki. Lenyomott **⌘** billentyűvel a kijelölés nem változik.
- **Más elemen, listában, oszlopokban vagy fában:** a kijelölés nem változik. A menü csak arra az elemre vonatkozik, amelyre kattintott; ezt keret jelzi, amíg a menü nyitva van.
- **Üres területen:** a kijelölés nem változik, és a menü a mappára vonatkozik.

A kijelölés billentyűzettel is mozgatható, és a nézet követi:

- **Nyilak:** a szomszédos elemre lépnek. Listában és fában a ↑ és ↓, galériában a ← és →, oszlopokban a ← és → a szülő-, illetve az almappába visz.
- **⇧ + nyíl:** bővíti vagy szűkíti a kijelölést.
- **⌘-kattintás és ⇧-kattintás:** egy elemet vagy egy tartományt ad a kijelöléshez, minden nézetben.
- **Home, End:** az első, illetve az utolsó elem.
- **Gépelés:** a beírt betűkkel kezdődő nevű elemet jelöli ki; az ékezet és a kis- vagy nagybetű nem számít.
- **⌘↓:** megnyitja a kijelölt elemet, a **⌘↑** a szülőmappába visz, ahol az a mappa lesz kijelölve, amelyből jött. Egy meghajtó legfelső mappájából a [számítógép oldala](#a-számítógép-oldala) nyílik meg; ott és a Kezdőlapon a parancs nem elérhető.

### Rendezés és csoportosítás

Név, típus, módosítás, létrehozás, utolsó megnyitás, hozzáadás, méret, kiterjesztés, verzió, megjegyzés és címke szerint rendezhet. A mappák előre kerülnek, az egyenlő elemeket a program név szerint rendezi, a számokat értékük szerint (a „kép 2” megelőzi a „kép 10”-et). Csökkenő sorrendnél a teljes lista megfordul, így a mappák a végére kerülnek.

Listában a név alatti sor az elemet írja le: mappánál az elemek számát és a méretet, fájlnál a típust, képnél a méreteit, felvételnél a hosszát, programnál a verzióját is, meghajtónál a tárhelyet. A méretek, a hosszak és a verziók a Spotlightból származnak, ezért hiányoznak ott, ahol nincs indexe. Rendezni a felső sáv menüjével lehet.

Fában az oszlopok úgy működnek, mint a Finderben:

- **Rendezés:** kattintson az oszlop címére; újabb kattintásra megfordul a sorrend. A dátumok a legújabbal, a méretek a legnagyobbal kezdődnek.
- **Oszlopok megjelenítése és elrejtése:** kattintson jobb gombbal a fejlécre. Választható a módosítás, a létrehozás, az utolsó megnyitás és a hozzáadás dátuma, a méret, a típus, a verzió, a megjegyzések és a címkék. A név mindig látszik.
- **Oszlopok sorrendje:** húzza arrébb az oszlop címét.

A választás minden panelen közös, és a program megjegyzi. A Számítógép oldalnak saját oszlopai vannak, és a címkék oldalának is, ahol a hely is megjeleníthető.

Csoportosítás nélkül (**Nincs**) az ikonnézetben a mappák és a fájlok egy közös listában, elkülönítés nélkül látszanak. A többi nézet előre veszi a mappákat.

A csoportosítás ugyanezeket a tulajdonságokat használja:

- **Mappák és fájlok:** külön a mappák, külön a fájlok.
- **Fajta:** mappák, dokumentumok, képek stb., mindegyik saját elválasztó címmel.
- **Név:** az első betű, a nem betűvel kezdődők a „#” alatt.
- **Dátum:** naponként, külön Ma és Tegnap csoporttal.
- **Méret:** 1 GB felett, 100 MB–1 GB, 10–100 MB, 1–10 MB, 1 MB alatt.
- **Címke:** egy több címkés fájl minden címkéjénél megjelenik.

A méret mindenhol a lemezen ténylegesen elfoglalt helyet jelenti, ezért eltérhet a fájl névleges méretétől. A mappát a program folyamatosan figyeli, a változások kb. 0,3 másodperc múlva látszanak. A rejtett fájlokat a **⇧⌘.** kapcsolja be. Az Alkalmazások mappa a Finderhez hasonlóan a macOS saját alkalmazásait a telepítettekkel együtt mutatja. Nem látszanak benne azok az alkalmazások, amelyek ezen a Macen nem érhetők el (például a régió vagy a nyelv miatt); ezeket is a **⇧⌘.** mutatja meg.

Az iCloud Drive is úgy működik, mint a Finderben: megjeleníti az olyan programok mappáit, mint a Pages, a Numbers és a Parancsok, valamint az Íróasztalt és a Dokumentumokat, ha az iCloudban vannak. Egy program mappája nem nevezhető át, nem helyezhető át és nem törölhető, mert a program nem találná meg benne a dokumentumait.

### Több panel egy ablakban

A **⌘D** két panelre osztja az ablakot; a Panelelrendezés menüben egymás alatti, három- és négypaneles elrendezés is van. A **Tab** a következő panelre lép, a **⌘U** felcseréli őket. Az **F5** a kijelölt elemeket a következő panel mappájába másolja, az **F6** áthelyezi. Az elemeket húzással is átviheti egyik panelből a másikba. Minden lapnak saját elrendezése van. A gyakran használt elrendezést a **Jelenlegi elrendezés mentése…** paranccsal elmentheti, ebben a menüben vagy a **Nézet → Elrendezés** alatt; ez a panelek mappáit is megjegyzi.

Hogy a felosztáskor megjelenő új panelek mit mutassanak, a **Beállítások → Ablak és lapok → Új ablakok, lapok és panelek** részben választhatja ki:

- **Az aktív panel másolata:** ugyanaz a mappa, ugyanazzal a nézettel.
- **A számítógép meghajtóinak oldala:** a meghajtók listája; a megnyitott meghajtó ugyanabban a panelben jelenik meg. Amíg egy panel ezt mutatja, az **F5** és az **F6** nem tud oda másolni.
- **Az aktuális meghajtó gyökérmappája:** annak a meghajtónak a legfelső mappája, amelyen az aktív panel mappája van.
- **A lap eredeti panelje** (alapértelmezés): az a mappa, amellyel a lapot megnyitotta, vagy amelyet a panel legutóbb mutatott.

A már látható paneleket a beállítás nem változtatja meg, és a mentett elrendezések a saját mappáikkal nyílnak meg.

### Két mappa összehasonlítása

Nyissa meg a két mappát egymás mellett, majd kattintson a panelek fölötti sávban az **Összehasonlítás** gombra (⌃⌘C). A program az aktív panelt a következővel veti össze, és mindkettőben megjelöli az eltéréseket:

| Jel | Jelentése |
| --- | --- |
| Zöld plusz | Csak ebben a mappában van meg |
| Kék felfelé nyíl | Újabb, mint a másik mappában |
| Szürke lefelé nyíl | Régebbi, mint a másik mappában |
| Narancs ≠ | Eltér: más a mérete azonos dátummal, vagy a mappában van eltérés |
| Szürke kérdőjel | Nem sikerült összehasonlítani, például mert nem olvasható |

Az azonos elemek nem kapnak jelet. A gombok alatti sáv összesíti az eltéréseket; a számok az almappák tartalmát nem számolják külön.

- **Kijelölés:** mindkét panelben kijelöli a másikból hiányzó, a hiányzó vagy újabb, illetve az összes eltérő elemet. Ezután az **F5** az aktív panel kijelölt elemeit átmásolja a másikba. Ha ott már van ilyen nevű elem, a program rákérdez.
- **Csak az eltérések megjelenítése:** elrejti az azonos elemeket.
- **Almappákkal együtt:** az almappák tartalmát is összeveti. Kikapcsolva a mindkét helyen meglévő mappák nem kapnak jelet.
- **Fájlok tartalmának összehasonlítása:** a méret és a dátum helyett a teljes tartalmat nézi. Pontosabb, de nagy fájloknál lassabb. E nélkül két fájl akkor azonos, ha a méretük egyezik, és a dátumuk legfeljebb 2 másodperccel tér el.

A jelölés követi a paneleket: másik mappa megnyitásakor és a fájlok változásakor frissül. Az almappák mélyén történt változásokat a **⌘R** ellenőrzi újra. A rejtett elemeket abban a panelben jelöli, amelyik mutatja őket; az almappákban lévő rejtett fájlok mindig számítanak. Az összehasonlítás magától semmit nem másol és nem töröl.

### Infópanel

A **⇧⌘P** kapcsolja be. A szélességét a bal szélének húzásával állíthatja be, a program megjegyzi; a szélére duplán kattintva visszaáll az eredeti szélesség. Kijelölt fájlnál előnézetet, kijelölt mappánál kétszintű fát és a mappa fájljait mutatja; egy fájlra kattintva a Bepillantás nyílik meg. Mindkettőnél látszik még:

- **Címkék:** a nevét beírva adhat hozzá címkét, az ✕ leveszi. Gépelés közben a meglévő címkéket ajánlja fel, az ékezet nem számít.
- **Információ:** a dátumok, a tulajdonos és a jogosultságok, fájlnál a pontos méret is, fájltípustól függően pedig a képméret, a kamera, a hossz, az oldalszám vagy a szerző. Az iCloudban lévő elemnél az is, hogy le van-e töltve. Egy részük a Spotlight indexéből jön, ezért nem indexelt meghajtón hiányozhat.

Kijelölés nélkül az aktuális mappát elemzi:

- **Mi foglalja a helyet:** az almappák és fájltípusok közül az öt legnagyobb. Egy almappában legfeljebb 4000 fájlt mér, ezért nagyon nagy mappánál a szám alsó becslés. A végig nem számolt méretet „≥” jelöli, itt és mindenhol, ahol mappaméret látszik, az ikonnézet kivételével. Ott a méret mindig három számjegyű, jel nélkül (például 1,23 GB vagy 128 MB).
- **Javaslatok, telepítők:** a mappa összes DMG-, PKG- és MPKG-fájlja. Itt a program nem ellenőrzi, hogy az alkalmazás telepítve van-e.
- **Javaslatok, régi fájlok:** a 90 napnál régebben módosított fájlok. A gomb csak kijelöli őket, nem töröl.
- **Mappa rendbetétele…** (a Letöltésekben **Letöltések rendbetétele…**): megnyitja a mappa [rendbetételét](#mappák-rendbetétele).

[A számítógép oldalán](#a-számítógép-oldala) kijelölés nélkül azt mutatja, mennyire vannak tele a meghajtók, valamint a Mac chipjét, memóriáját, akkumulátorát, üzemidejét, kijelzőit és modelljét. **A Mac névjegye** gomb a részletes oldalt nyitja meg.

### Mappajegyzet

Minden mappához írhat jegyzetet az alsó sávból. A jegyzet átnevezéskor és áthelyezéskor is a mappával marad. A `- [ ] teendő` formájú sorok teendővé válnak, és a Kezdőlap Teendők widgetjében is megjelennek.

## Kezdőlap és widgetek

A Kezdőlap (**⇧⌘H**) a keresőt, a gyorskeresőket, a widgeteket, a legutóbb megnyitott elemeket (legfeljebb 40), a meghajtókat, a munkaterületeket és a címkéket gyűjti egy helyre. Minden szakasz a címére kattintva összecsukható, és a program megjegyzi az állapotát. A címkék az oldalsáv sorrendjét követik. A **Szerkesztés** gombbal a 18 widget ki- és bekapcsolható, húzással pedig átrendezhető. A Naptár, a Visszaszámláló, a Teendők, a Kedvencek, az MI-használat és a Helyi szerverek csak akkor jelenik meg, ha hozzáadja. A kikapcsolt widget nem olvassa a hozzá tartozó mappát.

A meghajtók és a legutóbb megnyitott mappák új lapon nyílnak meg. A legutóbbiak listáját a **Törlés** gomb üríti ki.

Sok widgetre rá is kattinthat: a Ma a Naptárat, az Időjárás az Időjárás appot, a Világóra az Óra appot, a Mac állapota pedig [A Mac névjegye](#a-mac-névjegye) oldalt nyitja meg.

| Widget | Honnan veszi az adatot? |
| --- | --- |
| Letöltések | A Letöltések mappában az elmúlt 7 napban létrehozott vagy módosított fájlok |
| Időjárás | Open-Meteo, a választott városra; alapértéke Budapest. 15 percenként frissül; Fahrenheitben ott, ahol a régió azt használja |
| Képkeret | A kiválasztott mappa felső szintjének képei; naponta egy, a nap sorszáma alapján körbejárva |
| Tárhely | A rendszerlemez szabad helye és a legutóbbi tárhelytisztító vizsgálat eredménye |
| Rögzített mappa | Az első rögzített mappa első négy eleme |
| Mac állapota | Akkumulátor, memória és működési idő, 10 másodpercenként frissítve |
| Szinkronizálás | A mentett szinkronok közül az első négy; egy kattintás elindítja |
| Gyorsjegyzet | A programban tárolt saját jegyzet |
| Teendők | A gyorsjegyzet és a mappajegyzetek nyitott `- [ ]` sorai; kattintásra a jegyzetben is kipipálja |
| MI-használat | A Claude Code és a Codex helyi naplói, az utolsó 7 napra |
| Helyi szerverek | A gépen figyelő hálózati portok, 30 másodpercenként |
| Ma, Világóra, Címkék, Ejtőpolc, Naptár, Visszaszámláló, Kedvencek | A program saját beállításai és a rendszeróra |

Háttérnek kilenc beépített rajz közül választhat (Sarki fény, Rét, Éjfél, Naplemente, Óceán, Erdő, Ősz, Cseresznyevirág és Karácsony), saját képet állíthat be, vagy ki is kapcsolhatja.

## Keresés és gyorskeresők

A Finder Plus kétféleképpen keres: az aktuális mappában közvetlenül a lemezt olvassa végig, minden más esetben a macOS Spotlight indexét kérdezi le. Ezért adhat a két mód eltérő eredményt ugyanarra a szóra.

A keresőt a **⌘F** nyitja meg. A keresés a gépelés után kb. negyed másodperccel magától indul. A ↑ és ↓ billentyűvel lépkedhet a találatok között, a **Return** megnyitja a kijelöltet, a **⌥Return** a tartalmazó mappában mutatja meg, kijelölve és odagörgetve, a **⌘C** a fájlt vagy mappát másolja, az **Esc** bezárja a keresőt. Ha a keresőmezőben szöveg van kijelölve, a **⌘C** azt másolja. A **Másolás** a találatok helyi menüjében is ott van.

### Keresés az aktuális mappában

Ha egy mappából indítja a keresést, a hatókör alapból maga a mappa („Itt: …”). A program ilyenkor nem használ indexet, ezért olyan meghajtón is talál, amelyet a Spotlight nem indexel.

| Kérdés | Működés |
| --- | --- |
| Mit vizsgál? | A fájl vagy mappa nevét; elég, ha a név tartalmazza a beírt szöveget. A kis- és nagybetű nem számít. |
| Milyen mélyen? | Az összes almappában. |
| Mit hagy ki? | A rejtett fájlokat, a csomagok (például alkalmazások) belsejét és a Fotók-könyvtárat. |
| Meddig megy? | Legfeljebb 50 000 elemet néz át, és legfeljebb 300 találatot ad. |
| Milyen a sorrend? | Elöl a mappa közvetlen elemei, azon belül a mappák, majd név szerint. |

A **Fájltartalom** kapcsolóval a szöveges fájlok belsejében is keres. Ilyenkor minden fájlnak az első 100 000 bájtját olvassa be, és csak ezeket a típusokat: txt, md, markdown, swift, py, js, ts, json, xml, yml, yaml, sh, c, h, m, csv, log, toml, html, css. PDF- és Word-fájlok tartalmát ez a mód nem látja; ahhoz az **Összes fájl** hatókör kell.

### A megnyitott mappa szűrése

A **⌘K** hatására a keresőmező keresés helyett a megnyitott mappát szűri. A mappa nézete, sorrendje és csoportosítása megmarad, és csak azok az elemek látszanak, amelyek nevében szerepel a szöveg. A kis- és nagybetű, illetve az ékezet nem számít. Az állapotsor mutatja, mennyi maradt, például „12 / 340 elem”.

A mező elején lévő gomb is vált a kettő között, a keresésre pedig a **⌘F** is visszavált. A beírt szöveg megmarad, így ugyanazt a szót az almappákban is megkeresheti.

- A **Return** vagy a **↓** a fájlokra lép, és kijelöli az elsőt, ha nincs kijelölt elem.
- Az **Esc** vagy a mezőben lévő × ismét minden fájlt megmutat. Ugyanez történik, ha másik mappát nyit meg.
- A szűrő által elrejtett elemek kijelölése megszűnik, így egyetlen parancs sem érhet el olyan fájlt, amelyet nem lát.
- A szűrő csak a megnyitott mappát nézi. A fa nézet a kibontott mappákban is szűr, az oszlopnézet pedig azt az oszlopot szűri, amelyikben a kijelölés van.
- Több panel esetén mindegyiknek saját szűrője van. A mező az aktív panelét mutatja; a másik szűrt panelt egy címke jelzi a sarokban.

A szűrő mappákban működik. A Kezdőlapon, a számítógép oldalán és a címkék oldalán használja a keresőt.

### Keresés az egész gépen

Az **Összes fájl** hatókör a Spotlightot kérdezi, és az első 500 találatot mutatja. A kis- és nagybetű, valamint az ékezet sem számít: az „arviz” megtalálja az „Árvíz” nevű fájlt. A **Fájltartalom** kapcsolóval mindenben keres, aminek a szövegét a Spotlight indexelte, így PDF-ben és irodai dokumentumokban is.

Ez a mód a fájlok mellett a munkaterületek nevét, jegyzeteit és hivatkozásait, a kedvencek nevét és útvonalát, a címkék nevét, valamint a telepített alkalmazásokat is átnézi. Amit a Spotlight nem indexel (például egyes külső és hálózati meghajtókat), az itt nem jelenik meg.

### Mi alapján működnek a gyorskeresők?

A kezdőlap gyorskeresői előre beállított szűrők. Keresőszó nélkül mindent felsorolnak, ami megfelel a feltételnek (a találati korlátig); ha gépelni kezd, a listán belül szűkítenek.

| Gyorskereső | Pontos feltétel | Amire figyeljen |
| --- | --- | --- |
| Ezen a héten | A tartalom utolsó módosítása az elmúlt 7 × 24 órában történt. | Nem a naptári hetet nézi, és nem azt, mikor került a fájl a gépre. Egy ma letöltött, de régen módosított fájl kimaradhat. |
| Képernyőképek | A macOS képernyőfotóként jelölte meg a fájlt, vagy olyan kép, amelynek a neve a képernyőfotó szokásos nevével kezdődik (például „Képernyőfotó” vagy „Screenshot”). | Az átnevezett képernyőfotót is megtalálja, amíg a macOS jelölése rajta van; másoláskor vagy küldéskor ez elveszhet. |
| Nagy fájlok | A méret nagyobb, mint 500 MB (500 000 000 bájt). | A Spotlight által nyilvántartott fájlméret számít. |
| PDF-ek | A fájl típusa PDF. | A típust a rendszer állapítja meg, nem a név. |
| Képek | A fájl típusa valamilyen kép (JPG, PNG, HEIC, nyers formátumok stb.). | A Spotlight által képnek ismert összes formátum beletartozik. |
| Videók | A fájl típusa valamilyen videó (MP4, MOV stb.). |  |
| Kukában | A Kuka mappáit közvetlenül olvassa: a sajátját, az iCloud Drive-ét és minden csatlakoztatott meghajtóét. | A Spotlight nem indexeli a Kukát. Teljes lemezhozzáférés nélkül a lista üres lehet. |

A Kukában talált dokumentumot a macOS nem engedi megnyitni, ezért a program ilyenkor csak megmutatja a helyét.

### Találatok szűrése és előnézete

A találatok fölötti címkékkel típus szerint szűkíthet: Alkalmazások, Kedvencek, Munkaterületek, Mappák, Címkék, Dokumentumok, Zene, Videók, Képek, Forráskódok, Egyéb. Mindegyik mellett látszik a darabszám, és a találatok is ebben a sorrendben követik egymást. Minden típus fejlécén külön választhat lista-, ikon- vagy galérianézetet; a program megjegyzi a választást. Tartalmi keresésnél a program a találat környezetét is megmutatja, a keresett szót félkövérrel. Ehhez szövegfájlból az első 200 000 bájtot, PDF-ből az első 30 oldalt olvassa el, tehát egy hosszú dokumentum végén lévő találatnál a részlet hiányozhat.

### Ugrás mappára

A **⌘L** egy ismert mappához visz el. Ha a beírt szöveg `/` vagy `~` jellel kezdődik, a program útvonalként kezeli, és a **Tab** billentyűvel kiegészíti. Egyébként mappanévre keres a Spotlighttal, és legfeljebb 24 mappát ajánl, elöl a pontos egyezéssel.

## Mappák metszete, uniója és különbsége

Két mappa metszetébe azok a fájlok kerülnek, amelyek mindkettőben ugyanazon a relatív útvonalon, ugyanazzal a névvel és bájtra azonos tartalommal szerepelnek. Ha a három feltétel közül egy is hiányzik, a fájl kimarad.

```mermaid
flowchart LR
    A["Ugyanaz a relatív útvonal?"] -->|igen| B["Ugyanaz a név?<br/>(kis/nagybetű nem számít)"]
    B -->|igen| C["Bájtra azonos a tartalom?"]
    C -->|igen| D["Bekerül a metszetbe"]
    A -->|nem| E["Kimarad a metszetből"]
    B -->|nem| E
    C -->|nem| E
```

### Használat

1. Jelöljön ki legalább két mappát.
2. Nyissa meg a **Fájl → Kijelölt mappák → Halmazműveletek** almenüt, és válassza ki a műveletet.
3. Az eredmény a vágólapra kerül. Illessze be **⌘V**-vel oda, ahová szeretné, akár a Finderben is.

Az eredeti mappák nem változnak. Ha nincs eredmény, a vágólap is a régi marad.

### A műveletek

| Művelet | Mi kerül az eredménybe? | Hány mappa? |
| --- | --- | --- |
| Metszet | Ami minden kijelölt mappában azonosan megvan. A példány az első mappából származik. | 2 vagy több |
| Unió | Minden. Az azonos fájl egyszer szerepel; az azonos nevű, de eltérő tartalmúból mindkét változat megmarad („név 2.txt”). | 2 vagy több |
| Különbség | Ami a megnevezett mappában megvan, de a másikban nincs, vagy ott más a tartalma. Mindkét irányban kérhető. | Pontosan 2 |
| Lapos másolás (a **Fájl → Kijelölt mappák** menüben is) | Minden fájl bármilyen mélységből, mappák nélkül egy szintre rendezve. Az ütköző nevek sorszámot kapnak. | 1 vagy több |

### Példa

| Fájl | „A” mappa | „B” mappa | Metszet | Unió | Különbség: csak „A” |
| --- | --- | --- | --- | --- | --- |
| jelentés.docx | megvan | ugyanaz | igen | egyszer | nem |
| képek/nyár.jpg | megvan | ugyanaz | igen, a „képek” mappával | egyszer | nem |
| terv.txt | régi változat | új változat | nem | mindkettő | igen, az „A” változata |
| számla.pdf | a gyökérben | a „régi” almappában | nem | mindkettő, a saját helyén | igen |
| jegyzet.md | megvan | nincs | nem | igen | igen |

### Hogyan dönti el, hogy két fájl azonos?

A program először a méretet hasonlítja össze, és csak egyezésnél olvassa végig a tartalmat, 1 MB-os darabokban. Ez pontos, de nagy fájloknál eltarthat egy ideig; közben megszakítható.

| Szempont | Számít? |
| --- | --- |
| Tartalom | Igen, bájtra pontosan |
| Név és relatív útvonal | Igen, de a kis- és nagybetű nem számít |
| Módosítás dátuma, címkék, jogosultságok | Nem |
| Rejtett fájlok | Igen, részt vesznek; csak a `.DS_Store` és a `.localized` marad ki |
| Alkalmazások és más csomagok | Egyetlen fájlnak számítanak; csak akkor azonosak, ha a teljes belsejük egyezik |
| Szimbolikus hivatkozások | Akkor azonosak, ha ugyanoda mutatnak |

Ebből következik, hogy az átnevezett vagy másik almappába tett másolatot a metszet nem ismeri fel. Az ilyen ismétlődések keresésére a tárhelytisztítás Ismétlődések kategóriája való, bár az csak három mappát vizsgál.

### Hol készül el az eredmény?

A változatlanul átvehető elemek eredeti példánya kerül a vágólapra. A részben egyező mappákat a program ideiglenesen összeállítja a `~/Library/Caches/Finder Plus/Set Operations` mappában. A korábbi összeállításokat egy óra után, a következő műveletnél törli, ezért az eredményt lehetőleg rögtön illessze be.

## Fájlműveletek

A legtöbb fájlművelet visszavonható: a program törlés helyett a Kukát használja, és ablakonként megjegyzi az utolsó 50 műveletet. A kivételeket a szakasz végén találja.

### Másolás és áthelyezés

A **⌘C**, **⌘X** és **⌘V** a Finderrel közös vágólapot használja. A kivágást azonban csak a Finder Plus érti: ha egy kivágott fájlt a Finderben illeszt be, ott másolat készül.

| Húzás | Eredmény |
| --- | --- |
| Ugyanazon a meghajtón | Áthelyezés |
| Másik meghajtóra | Másolás |
| ⌥ nyomva tartásával | Mindig másolás |
| ⌘ nyomva tartásával | Mindig áthelyezés |

**Mappa megnyitása húzás közben:** tartsa a fájlokat egy pillanatig egy mappa vagy meghajtó fölött. Kettőt villan, majd megnyílik, így továbbléphet az almappáiba, és ott engedheti el a fájlokat. Minden nézetben működik, a számítógép oldalán, a címkék oldalán és az oldalsávon is, a Kedvencek kivételével. Oszlopnézetben a következő oszlop nyílik meg, fanézetben a mappa helyben nyílik ki.

- Ha a megnyílt mappában a mutató alá is mappa kerül, az csak akkor nyílik meg, ha megmozdítja a mutatót.
- A várakozás hosszát a **Rendszerbeállítások → Kisegítő lehetőségek → Mutatóvezérlés** lapon állíthatja be, és ott ki is kapcsolhatja.
- Az indítólemez megnyílik, de közvetlenül rá nem ejthet fájlt.

A program nem engedi, hogy egy mappát önmagába másoljon, vagy hogy a csere felülírja a forrást tartalmazó mappát.

Másolás közben egy sáv mutatja, mennyi készült el eddig. Egy nagy fájl közepén is megszakíthatja: a félig átmásolt elemet a program eltávolítja. Ha egy csoportos művelet félbeszakad, az elkészült részt akkor is visszavonhatja.

### Ha már van ilyen nevű elem

| Választás | Mi történik? |
| --- | --- |
| Mindkettő megtartása | Az új elem sorszámot kap („név 2”). |
| Csere | A meglévő elem a Kukába kerül, az új a helyére. Visszavonható. |
| Meglévők kihagyása | Csak az ütközés nélküli elemek mennek át. |
| Egyesítés | Csak mappáknál. A két mappa tartalma összeolvad, és a program a belső ütközésekre külön rákérdez. |

### Létrehozás és átnevezés

- **Új mappa:** ⇧⌘N. Ha a szokásos név már foglalt, a program a következő szabad nevet ajánlja fel. **Új mappa a kijelölt elemekkel…:** ⌃⌘N; a mappa az első kijelölt elem mellé kerül.
- **Új fájl:** üres szövegfájl, a nevét rögtön megadhatja.
- **Duplikálás:** ⇧⌘D. **Alias létrehozása:** ⌃⌘A; az alias az eredeti áthelyezése után is működik.
- **Átnevezés:** Return. Ikonnézetben a név a helyén írható át, a többi nézetben külön ablakban. A név a kiterjesztés nélkül van kijelölve. A név nem tartalmazhat `/` és `:` karaktert.

### Csoportos átnevezés

Jelöljön ki több elemet, és nyomja meg a **Return** billentyűt. Két mód van:

- **Név és sorszám:** alapnév, kezdőszám és 1–6 számjegy. A sorrend lehet a látható sorrend, a név vagy a készítés dátuma. Az utóbbi a kép EXIF-adatából jön, ennek hiányában a fájl létrehozási dátumából.
- **Keresés és csere:** a néven belül cserél, a kiterjesztést nem érinti. Itt a kis- és nagybetű számít.

Az előnézet jelzi az érvénytelen, az ismétlődő és a már létező neveket. A kiterjesztés sosem változik, és egy Live Photo képe és videója közös sorszámot kap. Meglévő fájlt a program nem ír felül, és a mappajegyzetek az átnevezett mappákkal maradnak. A teljes csoport egyetlen visszavonással visszaállítható.

### Képek konvertálása

A **Képek konvertálása…** JPG, PNG vagy HEIC formátumba ment. Megnyitja a HEIC, RAW és DNG, JPEG, PNG, TIFF, WebP és a macOS által ismert többi képformátumot. Az új fájl az eredeti mellé kerül, meglévő fájlt nem ír felül, és megőrzi a tájolást, a színprofilt, a készítés dátumát és a GPS-adatokat. A `.jpeg` fájlból `.jpg` újratömörítés nélkül készül. JPG esetén az átlátszó részek fehérek lesznek. A már megfelelő formátumú képet a program kihagyja.

Az **Eredetik áthelyezése a Kukába** beállítással az eredetik az új fájlok elkészülte után a Kukába kerülnek; ez visszavonható. A fájlméret csökkentésénél is megvan ez a lehetőség.

### Fájlméret csökkentése

Képnél 100 KB, 250 KB, 500 KB, 1 MB vagy 2 MB a választható felső határ. A program először a JPG-minőséget csökkenti (92%-ról legfeljebb 60%-ig), és csak ha ez kevés, akkor kicsinyíti a kép méreteit. Az átlátszó kép PNG marad.

PDF-nél nincs célméret: a program csak a beágyazott képeket tömöríti, ezért a szöveg kijelölhető marad, a hivatkozások és az űrlapok pedig tovább működnek. Az eredményt csak akkor menti, ha legalább 5%-kal kisebb. Jelszóval védett PDF-et nem módosít. A végén a program kiírja a korábbi és az új méretet. Minden a gépen fut.

### Tömörítés és kicsomagolás

A **Tömörítés** ZIP-et készít, amely a macOS metaadatait is megőrzi; több elem egy közös archívumba kerül. A **Kicsomagolás** a ZIP, TAR (gz, bz2, xz, zst), 7z, GZ és BZ2 formátumot ismeri, a RAR-t nem. A `.tar.zst` fájlokhoz telepíteni kell a `zstd` programot, például a Homebrew-val. A tartalom az archívum melletti új helyre kerül, meglévő fájlt nem ír felül. Az internetről letöltött archívumból kicsomagolt fájlok megkapják az archívum macOS biztonsági jelölését (karantén). Ha ez nem sikerül, a program semmit nem csomagol ki. A szimbolikus hivatkozásokat nem követi. Az **Archívum tartalma…** kicsomagolás nélkül is felsorolja a fájlokat.

### Kuka

- **⌘⌫** a Kukába helyez, a Kukában pedig visszahelyez.
- A legtöbb fájlszerveren és néhány meghajtón nincs Kuka. Ott a program megkérdezi, hogy azonnal törölje-e az elemeket; ez nem vonható vissza.
- A visszahelyezés a program saját feljegyzéséből vagy a Finder adataiból tudja az eredeti helyet, ezért a Finderben törölt fájloknál is működik. Ha az eredeti mappa már nincs meg, hibát jelez.
- **⇧⌘⌫** véglegesen üríti a Kukát, a csatlakoztatott meghajtókét is. Megerősítést kér, és utána nincs visszavonás.

### Megnyitás másik alkalmazással

Jobb kattintás egy vagy több fájlra, majd **Megnyitás ezzel**. Elöl az alapértelmezett alkalmazás áll, utána azok, amelyek az összes kijelölt fájlt meg tudják nyitni; az **Egyéb…** paranccsal bármelyik másikat kiválaszthatja. A választás csak erre az egy megnyitásra szól, az alapértelmezett alkalmazás nem változik. Mappáknál, védett elemeknél és a Kukában a parancs nem jelenik meg.

### Mappa megnyitása új ablakban, lapon vagy panelen

Jobb kattintás a mappára, majd **Megnyitás itt → Új ablak**, **Új lap** vagy **Új panel**. Ha a lapok visszaállítása be van kapcsolva, az új ablak a mappát ezek mellett, külön lapon mutatja. Az új panel a meglévők mellé kerül; négy panelnél több nem fér el egy lapon.

### Gyorsműveletek

Jobb kattintás a fájlra, majd **Gyorsműveletek**:

- **Forgatás balra** és **Forgatás jobbra:** a kép a saját nevén fordul el, az eredeti a Kukába kerül, ezért a **⌘Z** visszahozza. Többoldalas TIFF-nek minden oldala elfordul; a zárolt képhez a program nem nyúl.
- **PDF létrehozása:** a kijelölt képekből és PDF-ekből egyetlen PDF készül az első fájl mellé. Jelszóval védett PDF nem használható hozzá.
- **Háttér eltávolítása:** a kép főszereplője átlátszó hátterű PNG-be kerül, az eredeti megmarad.
- Alattuk az Automatorban készített saját gyorsműveletei állnak, ha a kijelölt fájlokkal használhatók.

Amit a macOS beállításaiban a Finderhez kikapcsolt, az itt sem jelenik meg. A Finder kép- és PDF-jelölője, a vágás és a Parancsok appban készített műveletek nem szerepelnek a menüben.

### Speciális műveletek

A fájlok helyi menüjének **Speciális műveletek** pontjában található az új mappa a kijelölt elemekkel és a jelszavas védelem. Archívumoknál és szkripteknél a kibontás, a szerkesztés és a futtatás is itt van. A képek és PDF-ek átalakítása és kicsinyítése a **Konvertálás** almenüben érhető el.

### Hozzáadás ehhez

A fájlok, a mappák és az üres terület helyi menüjében is megvan a **Hozzáadás ehhez** almenü: fotógyűjtemény, munkaterület, **Kedvencek**, mappáknál pedig a **Rögzítettek** a Kezdőlapon. A pipa azt jelzi, hogy az elem már ott van; ha újra kiválasztja, lekerül onnan.

### Mappák

A mappák helyi menüjében színes körök sora mutatja az **Összes címke** oldal első tíz címkéjét; egy kattintás felteszi vagy leveszi a címkét. A mutató alatti címke neve a körök alatt látszik, a többi címke pedig az **Összes címke** almenüben van. A **Mappa testreszabása…** emojit vagy szimbólumot tesz a mappára, amelyet a Finder is megjelenít (macOS 26-tól). A **Beillesztés** a vágólap fájljait a mappába teszi.

A **Fájl → Kijelölt mappák** almenüben található a lapos másolás, a halmazműveletek és a mappa rendbetétele. Az új mappa a kijelölt elemekkel és a jelszavas védelem szintén a **Fájl** menüben van.

### Infó megjelenítése

A **⌘I** a méretet, a dátumokat, a címkéket és a megnyitó alkalmazást mutatja, több elemre összesítve is. Itt zárolhat egy elemet, módosíthatja a jogosultságokat, és kiszámíthatja egy fájl SHA-256 ellenőrző összegét, amellyel két fájl vagy egy letöltés azonossága igazolható. Zárat és jogosultságot csak az elem tulajdonosa módosíthat. Mielőtt a program egy mappa tartalmára is alkalmazná a jogosultságokat, kiírja, hány elem változik.

Ha inkább a Finder saját infóablakát használná, válassza a **Finder** lehetőséget a Beállítások **Ablak és lapok** lapján. A Finder elemenként külön ablakot nyit, ezért 10-nél több elem mindig a Finder Plus összesítő ablakában jelenik meg.

### Visszavonás

A **⌘Z** visszavon, a **⇧⌘Z** újra végrehajt. Egy másolás visszavonásakor a másolat a Kukába kerül. Új művelet után a korábbi „újra” lépések elvesznek.

A **Szerkesztés → Előzmények megjelenítése** (**⌥⌘Z**) vagy az oldalsávban az **Eszközök** alatti **Előzmények** az ablak utolsó 50 műveletét sorolja fel, a legújabbal kezdve.

- Egy műveletre kattintva látszanak a fájljai: hol volt, hová került, és ott van-e még. A mappa gomb megmutatja a fájlt a mappájában.
- Egy művelet gombja azt és minden utána következőt visszavon, mert a későbbi lépések épülhetnek a korábbiakra. A gomb kiírja, hány lépésről van szó, például **3 lépés visszavonása**.
- A visszavont műveletek **Visszavonva** jelzéssel a listában maradnak, amíg valami újat nem csinál. A gombjuk újra végrehajtja őket, az előttük lévő visszavont lépésekkel együtt.
- Ha egy lépés nem vonható vissza, például mert a régi nevet már másik fájl viseli, a program ott megáll, és megmondja az okát. Semmit nem ír felül.

Minden ablaknak saját előzményei vannak, és az ablak bezárásakor vagy a kilépéskor elvesznek. Az Ejtőpolc egyik mappájára ejtett fájlok nincsenek köztük; a polcnak saját **Visszavonás** gombja van.

Nem vonható vissza:

- a Kuka ürítése, a tárhelytisztításból indítva sem;
- a zárolás és a jogosultságok módosítása;
- a szinkronizálás által felülírt fájl;
- a címke átnevezése vagy törlése minden fájlon;
- a gyűjteményből törölt rekord.

## Tárhely-optimalizálás: mit töröl és mit nem

A tárhelytisztítás semmit sem töröl magától: kilenc kategóriában javaslatot tesz, és csak a jóváhagyott kategóriák elemeit helyezi a Kukába. Egyetlen kivétel van: a Kuka kategória véglegesen töröl.

Megnyitás: **⌥⌘K**, Eszközök az oldalsávon, vagy **Finder Plus → Tárhelytisztítás**. A vizsgálat megnyitáskor elindul.

### Menete

1. Nézze át a kategóriákat. A **Vizsgálat** gomb felsorolja az első 150 elemet, és megmutatja a helyüket.
2. Jelölje ki, amit törölne. Egész kategóriát lehet kijelölni, egyes fájlokat nem.
3. Erősítse meg. Utána a **Visszavonás** a Kukába helyezett elemeket visszateszi.
4. Ürítse a Kukát. A hely csak ekkor szabadul fel ténylegesen.

### Biztonságosan törölhető kategóriák

Ezek alapból ki vannak jelölve, mert a tartalmuk újra előállítható vagy újra letölthető.

| Kategória | Pontosan mi kerül bele? |
| --- | --- |
| Fejlesztői gyorsítótárak | Az Xcode (DerivedData, iOS DeviceSupport, szimulátor-gyorsítótár), az npm, a Homebrew, a pip, a Yarn és a CocoaPods gyorsítótárának tartalma |
| Telepítők | A Letöltések felső szintjén lévő DMG-, PKG- és MPKG-fájlok, ha a nevük egy telepített alkalmazás nevével kezdődik, **vagy** 30 napnál régebbiek |
| Alkalmazás-gyorsítótárak | A `~/Library/Caches` első 80 eleme, a fent említett fejlesztői mappák nélkül |

A telepítőknél a második feltétel önmagában is elég: egy 30 napnál régebbi telepítő akkor is bekerül, ha az alkalmazás nincs a gépen. Ha szüksége van rá, előbb tegye másik mappába.

Egy letöltés korát a program attól a naptól számítja, amikor a fájl a mappába került, vagy amikor utoljára módosult, a kettő közül a későbbitől. Az a fájl, amelyet ma másolt oda egy meghajtóról, vagy ma csomagolt ki egy archívumból, új, még ha a saját dátuma évekkel korábbi is.

A gyorsítótárak törlése után az érintett alkalmazások első indítása vagy az első fordítás lassabb lehet.

### Ön dönt: ezeket át kell nézni

Ezek nincsenek előre kijelölve, mert saját fájlokat is tartalmazhatnak.

| Kategória | Pontosan mi kerül bele? |
| --- | --- |
| Ismétlődések | A Letöltések, az Íróasztal és a Dokumentumok felső szintjén lévő, legalább 1 MB-os, bájtra azonos fájlok, egy megtartott példány kivételével |
| Kuka | A saját Kuka teljes tartalma. **Végleges törlés.** |
| Mail-mellékletek | A Mailben megnyitott mellékletek helyi másolatai; a levelekben a melléklet megmarad |
| Nagy fájlok | A Letöltések és az Íróasztal felső szintjén lévő, 500 MB-nál nagyobb fájlok |
| Nem használt alkalmazások | Az Alkalmazások mappa programjai, amelyeket a macOS adatai szerint több mint 180 napja nem nyitottak meg. Ha nincs ilyen adat, a program nem kerül a listára. |
| Régi letöltések | A Letöltések felső szintjén lévő, 90 napnál régebbi fájlok, a telepítők nélkül |

### Hogyan találja meg az ismétlődéseket?

A program méret szerint csoportosít, majd az azonos méretű fájlok teljes tartalmából SHA-256 ujjlenyomatot számol. A név nem számít, csak a tartalom. Az útvonal szerinti ábécérendben első példányt tartja meg, a többit javasolja törlésre.

Közvetlenül a törlés előtt újra összeveti a két fájlt. Ha közben bármelyik megváltozott, vagy a megtartandó példány is törlésre került volna, a fájlt kihagyja. Az almappákat, a rejtett fájlokat és a hivatkozásokat nem vizsgálja. Kimaradnak azok a fájlok is, amelyekre több merev hivatkozás (hard link) mutat, vagy amelyeknek az erőforrás-ágában (resource fork) is van adat.

Ha a Kukába helyezés félbeszakad, a már áthelyezett elemeket akkor is visszavonhatja.

### Amihez nem nyúl

- Az almappákban lévő dokumentumokhoz: a saját fájlokat kereső kategóriák csak a felső szintet nézik.
- A Képek, Zene és Filmek mappához, valamint a Fotók könyvtárához.
- A rendszer mappáihoz (/System, /Library). A saját Library mappájában lévő Apple-gyorsítótárak viszont bekerülhetnek az Alkalmazás-gyorsítótárak közé.
- Más felhasználók fájljaihoz.
- A Beállításokban megadott egyéni letöltési mappához; a tisztítás mindig a `~/Downloads` mappát vizsgálja.

### Mennyire pontosak a számok?

- A kategóriák mérete becslés, mert a program mappánként csak korlátozott számú fájlt mér meg.
- A végén a program megmondja, mennyi hely szabadult fel (a Kuka kategória), mennyi került a Kukába, és hány elemet nem tudott eltávolítani.
- A tárhelysáv három részt mutat: a kijelölt kategóriákkal felszabadítható helyet, a többi foglalt helyet és a szabad helyet. Az első a fenti becsléseken alapul.
- A Kuka mérete a benne lévő mappákat és különálló fájlokat is tartalmazza, de csak a saját Kukáét, a külső meghajtókét nem.

## Tárhelylencse: mi foglalja a helyet?

A Tárhelylencse egy mappa tényleges lemezfoglalását rajzolja ki, és bármit a Kukába helyezhet belőle. Alapból a saját mappából indul, de meghajtót vagy más mappát is választhat. A rajz melletti jelölőnégyzetes lista méret szerint rendezett, és ugyanúgy léphet vissza, előre és feljebb, mint egy mappában. A mérés eredménye megmarad, amíg az ablak nyitva van, így elhagyhatja a lapot és visszatérhet; a **Frissítés** gomb újra mér. A több névvel rendelkező fájl (hard link) egyszer számít.

- **Buborékok:** a kör területe arányos a mérettel. A 14 legnagyobb elem külön látszik, a többi az „Egyéb elemek” buborékban.
- **Napsugár-diagram:** egyszerre több mappaszintet mutat, mappánként legfeljebb 16 elemmel.

Mappára kattintva beljebb lép, fájlra kattintva kijelöli azt. Az **Áttekintés és eltávolítás** előbb felsorolja a kijelölt elemeket, majd a Kukába teszi őket; ez visszavonható. A mérés a rejtett fájlokat is számolja, a szimbolikus hivatkozásokat és a Fotók-könyvtárat viszont kihagyja (így a macOS nem kér hozzáférést a fotóihoz), ezért a végösszeg kisebb lehet a lemez foglaltságánál. Az eredményt a program megjegyzi; friss adathoz kattintson a **Frissítés** gombra.

## Mappák rendbetétele

A **Rendrakás** (**⌥⌘T**) egy mappa különálló fájljait típus szerinti almappákba helyezi. A Letöltésekhez készült, de bármelyik mappán működik: jelölje ki, majd **Fájl → Kijelölt mappák → A mappa rendbetétele…**.

A besorolás kizárólag a kiterjesztés alapján történik, a program nem olvas bele a fájlokba. Az almappák neve a lemezen angol:

| Almappa | Kiterjesztések |
| --- | --- |
| Images | png, jpg, jpeg, heic, gif, webp, tiff, bmp, svg |
| Videos | mp4, mov, mkv, avi, webm, m4v |
| Audio | mp3, m4a, flac, wav, aac, ogg |
| PDFs | pdf |
| Documents | doc, docx, xls, xlsx, ppt, pptx, pages, numbers, key, csv, txt, md, rtf |
| Archives | zip, tar, gz, tgz, 7z, rar, bz2, xz |
| Installers | dmg, pkg, mpkg |
| Code | swift, py, js, ts, json, html, css, sh, rs, go |
| Other | minden más |

A meglévő almappákat, a rejtett fájlokat és a folyamatban lévő letöltéseket (.download, .crdownload, .part, .tmp) nem mozgatja. Ha a célmappában már van ilyen nevű fájl, az elem a helyén marad. Az áthelyezés előtt előnézetet lát, utána visszavonhatja.

## Szinkronizálás

A szinkronizálás egyirányú: a forrásmappa új és megváltozott fájljait átmásolja a célba, de a célból soha nem töröl. Akkor fut, ha Ön elindítja, vagy a saját [ütemezése](#ütemezett-szinkronok) szerint.

1. Eszközök → Szinkronizálás → **Új szinkron**.
2. Adjon nevet, majd válassza ki a forrást és a célt. A **Szűrők**, a **Beállítások** és az **Ütemezés** rész kezdetben zárva van, kattintásra nyílik. Zárva is látszik, mi van beállítva benne.
3. Mentse, és kattintson a **Szinkronizálás most** gombra. A Kezdőlap widgetjéből is indítható.

A háttérben a macOS beépített `rsync` programja fut, `rsync -a` formában. Egy fájlt akkor másol át újra, ha a mérete vagy a módosítási ideje eltér a célban lévőtől. A FAT és exFAT meghajtókon, amelyek az időt kevésbé pontosan tárolják, egy másodperc eltérés nem számít.

Ha a forrásban mappa van ott, ahol a célban egy ugyanilyen nevű fájl, a szinkron még a másolás előtt megáll, és megnevezi az elemet: a mappa létrehozása törölné a fájlt. Nevezze át vagy helyezze át az egyiket. Ha a célban egy mappa valójában másik helyre mutató hivatkozás, a fájlok oda kerülnek.

A **Szűrők** azt döntik el, mely fájlokat másolja. Egy fájlnak minden beállított szűrőnek meg kell felelnie.

| Szűrő | Hatása |
| --- | --- |
| Kihagyás | A kihagyandó fájlok és mappák: vesszővel elválasztott minták, bármilyen mélységben. Alapértéke `.git`. |
| Név | A fájlnévben keresett [reguláris kifejezés](https://developer.apple.com/documentation/foundation/nsregularexpression); a kis- és nagybetű nem számít. A `\.(jpg\|png)$` csak képeket másol, a `^2026` a 2026-tal kezdődő nevűeket. |
| Módosítva | Az elmúlt 24 órában, 7 napban, 30 napban vagy 12 hónapban módosított fájlok. |
| Méret | Legfeljebb 10 MB-os, 100 MB-os, 1 GB-os vagy 4 GB-os fájlok. |
| Címkék | Fájlok, amelyeken a kiválasztott Finder-címkék közül legalább egy rajta van. A forrásban egy címkézett mappa mindennel együtt számít, ami benne van. |

Megfelelő fájl nélküli mappa nem jön létre a célban. Egy csomagot, például egy programot, egyetlen fájlként bírál el és másol. A korábban átmásolt fájl akkor is a célban marad, ha már nem felel meg a szűrőknek.

A **Beállítások** azt döntik el, hogyan másolja őket.

| Beállítás | Hatása |
| --- | --- |
| Csak a tartalom másolása | Bekapcsolva a fájlok közvetlenül a célba kerülnek; kikapcsolva a célban létrejön a forrásmappa. |
| A célban újabb fájlok megtartása | A célban frissebb fájlt nem írja felül. |
| A Finder-címkék másolása is | Alapesetben ki van kapcsolva. Bekapcsolva minden másolat pontosan az eredeti címkéit kapja meg, akkor is, ha csak a címke változott. A csak a célban módosított címkék elvesznek; a célban megtartott újabb fájlok címkéi nem változnak. |

A megváltozott fájl felülírja a célban lévő régit, és ez nem vonható vissza. Ha a célban is dolgozik, kapcsolja be az újabb fájlok megtartását. A forrásból törölt fájl a célban megmarad, ezért ez biztonsági másolatnak jó, tükrözésnek nem.

A program nem indítja el a szinkront, ha a forrás hiányzik, a célmeghajtó nincs csatlakoztatva, vagy a cél a forráson belül van.

### Ütemezett szinkronok

Nyissa meg a szinkron ablakában az **Ütemezés** részt, és válassza a **Naponta**, **Hetente** vagy **Havonta** lehetőséget, a nappal és az időponttal. A szinkron kártyáján látszik, mikor fut legközelebb.

- A Finder Plusnak nyitva kell lennie. Ha egy szinkron azért maradt ki, mert a program be volt zárva vagy a Mac aludt, a következő indításkor vagy ébredés után egyszer lefut.
- Ha a forrás vagy a cél abban az időpontban nem érhető el, például mert egy meghajtó nincs csatlakoztatva, a szinkron vár, és akkor fut le, amikor újra elérhető.
- Ha az időpont után kézzel futtatja a szinkront, az beleszámít.
- A 29., 30. vagy 31. napra állított havi szinkron a rövidebb hónapokban az utolsó napon fut.

Az ütemezett szinkron kérdés nélkül felülírja a célban lévő régebbi másolatokat, ahogy a kézzel indított is.

## Címkék

A Finder Plus a macOS saját címkéit használja, ezért a Finderben adott címke itt is látszik, és fordítva. Kivétel a szín: azt a Finder Plus külön tárolja, és a Finderben nem változik meg.

- Új címkét az oldalsáv **Címkék** fejlécén vagy az **Összes címke** oldalon hozhat létre, fájl kijelölése nélkül is. A Finderben akkor jelenik meg, ha hozzáadja egy fájlhoz vagy mappához.
- Címkét a helyi menü színes köreivel vagy az infópanelen adhat vagy vehet el. Több kijelölt fájlnál a pipa azt jelzi, hogy mindegyiken rajta van a címke, a vonal azt, hogy csak némelyiken. A szín nélküli címke üres karika. A sorban az **Összes címke** oldal első tíz, az oldalsávról el nem rejtett címkéje látható, alattuk pedig a mutató alatti címke neve. Az alatta lévő **Összes címke** almenüben és az infópanelen mindegyik megvan.
- Az oldalsáv címkéjére kattintva a program minden ilyen fájlt felsorol. A címke a kiválasztott lapon nyílik meg, a **Vissza** a korábbi mappához visz; a Kezdőlapon választott címke saját lapot kap. A kereséshez a program a Spotlight indexét használja. Az elemek mellett – a lista- és az oszlopnézet kivételével – minden címkéjük színes köre látszik.
- A címke oldalán ugyanúgy dolgozhat a fájlokkal, mint egy mappában: a **⌘**, a **⇧** vagy egy húzott téglalap több elemet jelöl ki, az üres területre kattintás megszünteti a kijelölést, és ugyanaz a húzás, a másolás, a kivágás, az átnevezés, a helyi menü és a billentyűk (nyilak, Home, End, **Szóköz**, **⌘A**, **⌘Y**, **⌘↓**) is. A helyi menü végén két további pont van: **Megjelenítés a mappában** és a címke eltávolítása. Beilleszteni csak egy ott felsorolt mappába lehet, mert az oldal maga nem mappa.
- A címke oldalán ugyanaz az öt nézet van, mint egy mappában; a felső sávon vagy a **⌘1**–**⌘5** billentyűkkel választható, és a címkék oldalai közösen jegyzik meg. Fanézetben a megnyitott címkézett mappában lévő címkézett fájl csak a mappán belül látszik. Listában minden elem külön kártyán látszik a mappájával, a méretével és a dátumával; a **Megjelenítés** megnyitja a mappáját. A felső sávon rendezni és csoportosítani is lehet. Galériában az előnézet alatti sáv mutatja, hol van a fájl.
- A felső sávon a panelelrendezés és az infópanel is elérhető. Felosztott lapon a címke az aktív panelen nyílik meg, a mappák mellette maradnak, így az **F5** és az **F6** a címke fájljait a következő panelbe másolja vagy helyezi át. Egy lapon egyszerre egy címke látható.
- Az **Ikonok** nézetben az állapotsor jobb szélén lévő csúszka állítja az ikonméretet, itt és a mappákban egyszerre.
- Húzással is adhat címkét: ejtse a fájlokat az oldalsáv egyik címkéjére vagy a címke oldalára. A fájlok a helyükön maradnak. Ha egy pillanatig a címke fölött tartja őket az oldalsávon, megnyílik az oldala. Az ott felsorolt mappára ejtett fájl abba a mappába kerül, és nem kap címkét.
- Az **Összes címke** oldalon az oldalsávról elrejtett címkék is megvannak. A címkéket itt és a Kezdőlapon is átrendezheti húzással; a sorrend közös az oldalsávéval. A fenti gombokkal **Kártyák**, **Tömör** (csak a nevek, sok címkéhez) és **Lista** nézet között válthat. A mellettük lévő nyilakkal az oldalt név vagy szín szerint rendezheti, növekvő vagy csökkenő sorrendben; az oldalsáv, a Kezdőlap és a menük megtartják az Ön sorrendjét. Húzni csak az **Egyéni sorrend** választásakor lehet.
- A címke akkor is a listában marad, ha egyetlen fájlon sincs rajta, feltéve, hogy itt hozta létre, színt adott neki, sorba rendezte a címkéket, vagy elrejtette az oldalsávról. A listából a törlésével tűnik el.
- Az átnevezés és a törlés minden érintett fájlon végigmegy. A törlés csak a címkét veszi le, a fájl megmarad.

Ha néhány fájlt nem sikerül módosítani, a címke megmarad, és a program kiírja, hány elem maradt ki.

## Munkaterületek

A munkaterület egy projekt anyagait gyűjti egy oldalra: mappákat, fájlokat, jegyzeteket és weboldalakat. Csak hivatkozásokat tárol, a lemezen semmi nem mozdul el. Az oldalnak borítója van, a tartalma pedig lapokkal szűrhető típus szerint.

Új munkaterület: **⌥⌘N**. Elemeket húzással vagy a Hozzáadás menüből vehet fel. A **⌃1–⌃9** az első kilenc munkaterület között vált. Eltávolításkor vagy a munkaterület törlésekor az eredeti fájlok megmaradnak. Ha egy fájlt a Finder Plusban helyez át, a hivatkozás követi; ha máshol, az elem eltűnik az oldalról.

## Gyűjtemények

Kétféle gyűjtemény van: az Emlékek a fényképek hivatkozásait rendezi, a privát rekordok pedig a gyűjteményben tárolják az adatot.

Új gyűjteményt az oldalsávon a Gyűjtemények melletti **+** gombbal hozhat létre. Jobb kattintással átnevezheti vagy a Kukába helyezheti. Minden gyűjteménynek saját méretkorlátja, mentése, keresője és helye van az oldalsávon.

A privát rekordokat a listában, az emlékeket a saját hónapjukon belül húzással rendezheti át.

### Emlékek

Fotókat, videókat és mappákat húzhat egy gyűjteménybe. A fájlok a helyükön maradnak. A gyűjtemény nem követi az áthelyezést: az átnevezett vagy elmozgatott fájl hiányzóként szerepel, és újra hozzá kell adni. A program hónapok szerint csoportosít, és fájlonként a létrehozás és a módosítás dátuma közül a korábbit használja, mert másoláskor a felvétel napja gyakran csak a módosítási dátumban marad meg. Hozzáadott mappából az almappák tartalma is bekerül, összesen legfeljebb 5000 elem.

Borítót, helyszínt és történetet is megadhat, és szűrhet fotókra, videókra és egyéb fájlokra. A **Lejátszás** az aktuális szűrő elemein léptet végig.

### Privát széf és privát rekordok

A széf jegyzetet, bejelentkezést, API-kulcsot, útlevelet, személyi igazolványt, bankkártyát és fájlt tárol. Importáláskor, vagy ha a nyitott széfbe ejt egy fájlt, másolat készül, az eredeti titkosítatlanul a helyén marad. A mesterjelszó ugyanaz, mint a [jelszavas védelemnél](#jelszavas-védelem); ha még nincs, a széf első megnyitásakor beállíthatja.

A **Szerkesztés** gombbal mappát, címkéket és lejárati dátumot adhat egy rekordnak. A képek, a PDF-ek és a kis szövegfájlok a széfben is megtekinthetők; ilyenkor a program csak a memóriában fejti vissza őket. Más formátumhoz előbb exportáljon titkosítatlan másolatot, és arra külön vigyázzon.

| Tulajdonság | Működés |
| --- | --- |
| Titkosítás | Létrehozáskor dől el, később nem módosítható. A Privát széf mindig titkosított. A gyűjtemény neve és típusa mindig látszik. |
| Méretkorlát | Gyűjteményenként 64 MiB, a mellékletekkel együtt |
| Lejáró | Minden, ami már lejárt vagy 30 napon belül lejár |
| Keresés | Címben, mappában, címkében és a típus angol nevében (például „Login”); a jelszavakban és jegyzetekben nem keres |
| Automatikus zárolás | Tétlenségnél (alapból 5 perc), a program elrejtésekor, alvásnál, képernyőzárnál és az oldal elhagyásakor |
| Vágólap | A kimásolt értéket alapból 30 másodperc után vagy a széf zárolásakor törli. A vágólapkezelő programok megőrizhetnek róla másolatot. |

Zároláskor a még el nem mentett szerkesztés elvész. Ha csak másik programra vált, a széf nyitva marad, így fájlokat húzhat bele. Az azonnali zárolás billentyűje **⌃⇧⌘L**. A titkosítatlan gyűjtemény jelszó nélkül nyílik meg. A rejtett mezői és a mentései is olvasható formában vannak a lemezen, ezért abba ne tegyen jelszót.

Két dologról készítsen mentést: a széfről a fogaskerék menüjében, a helyreállítási rekordról pedig a **Beállítások → Védelem** lapon. Új Macen először a helyreállítási rekordot állítsa vissza, és oldja fel a hozzá tartozó jelszóval. Egy mentést mindig ugyanolyan típusú gyűjteménybe állítson vissza.

A **Hiányzó elemek visszaállítása…** egy mentésből csak azt pótolja, ami nincs meg; a meglévő rekordokat nem írja felül.

## Jelszavas védelem

A védelem titkosított `.finderlock` másolatot készít egy fájlról vagy mappáról. Az eredeti alapesetben titkosítatlanul megmarad, ezért a védelem csak akkor teljes, ha azt is eltávolítja.

### Használat

1. Állítson be hosszú, máshol nem használt mesterjelszót: Beállítások → Védelem.
2. Mentse el a helyreállítási rekordot egy másik eszközre, a védett fájloktól külön.
3. Jobb kattintás a fájlra, majd **Speciális műveletek → Jelszavas védelem…**.
4. Feloldáshoz nyissa meg a `.finderlock` fájlt, és adja meg a jelszót. A program a választott mappában feloldott másolatot készít, felülírás nélkül, a titkosított fájl pedig megmarad. Ha a másolatot módosítja, védje le újra.

### Hogyan működik?

A program egy véletlen 256 bites mesterkulcsot hoz létre, és ezzel titkosít (AES-256-GCM). A jelszó csak ezt a kulcsot védi: a jelszóból és egy véletlen sóból 600 000 körös PBKDF2-számítás (HMAC-SHA256) készíti a zárat. A jelszót a program sehol nem tárolja.

- Jelszócserekor a védett fájlokat nem kell újratitkosítani, mert a mesterkulcs ugyanaz marad.
- Egy régi helyreállítási rekord a régi jelszóval továbbra is működik. Ha a régi jelszó kitudódott, a régi mentést is törölje.
- A titkosítás után a program visszaellenőrzi a kész fájlt. Az eredetit csak ezután helyezi a Kukába, és csak ha ezt kérte, és a fájl közben nem változott.
- A Kukába tett eredeti az ürítésig olvasható. Ez nem biztonságos törlés: a mentések, a többi másolat, a hivatkozások célja és a feloldott másolatok nem védettek.
- A mappák a rejtett fájljaikkal együtt titkosítódnak.
- A tartalom rejtve van, de a fájl neve és hozzávetőleges mérete látszik.

**Elfelejtett jelszó esetén nincs visszaállítás.** Másik gépen vagy újratelepítés után a helyreállítási rekord (`Protection/master-key.json`, lásd [Hol tárolja az adatokat?](#hol-tárolja-az-adatokat)) és a hozzá tartozó jelszó együtt kell. Új mesterjelszó beállítása nem nyitja meg a régi fájlokat.

## iPhone, hálózat és Ejtőpolc

### Saját iPhone

Csatlakoztassa a telefont USB-kábellel, és oldja fel. A program csak akkor olvassa a telefon tartalmát, amikor megnyitja. Ha sosem csatlakoztat telefont, kapcsolja ki a **Beállítások → Funkciók → iPhone** kapcsolót, és a program nem keresi. A fotókat és videókat napok szerint mutatja, és csak másol: a telefonon semmi nem változik. Egyszerre több elemet is másolhat, és a másolást visszavonhatja. A célmappa alapból a Képek mappa.

- **Még nincs a Macen:** azt mutatja, amit ezzel a programmal még nem másolt át. A Fotókba vagy más módon importált képeket nem ismeri fel.
- **Képernyőfotók:** minden PNG, valamint az, aminek a nevében szerepel a „screenshot” szó.
- **HEIC konvertálása JPG-be:** bekapcsolva a HEIC-fotók JPG-ként kerülnek a célmappába, a készítés dátumával és a GPS-adatokkal együtt. A telefonon az eredeti HEIC marad. Ha egy kép nem konvertálható, HEIC formátumban érkezik meg, és az állapotsor jelzi. Alapból ki van kapcsolva, és a program megjegyzi a választást.

### iPhone-hozzáférés

A Mac fájljait az iPhone-ján is megnézheti, kábel nélkül, és az App Store-ból sem kell semmit telepítenie. Mesterjelszó kell hozzá (Beállítások → Védelem).

**Beállítás, iPhone-onként egyszer:**

1. A Macen kapcsolja be a **Beállítások → iPhone-hozzáférés → A Mac böngészése iPhone-ról** kapcsolót. Ha a macOS megkérdezi, hogy a Finder Plus fogadhat-e bejövő kapcsolatokat, engedélyezze.
2. Kattintson a **Tanúsítvány küldése…** gombra, és küldje át a tanúsítványt az iPhone-ra AirDroppal. Ebből ismeri fel az iPhone a Macet, így a jelszó és a fájlok titkosítva utaznak.
3. Az iPhone-on telepítse itt: Beállítások → Általános → VPN- és eszközfelügyelet, majd kapcsolja be itt: Beállítások → Általános → Infó → Trust-tanúsítványok beállításai.
4. Olvassa be a lapon látható kódot az iPhone Kamerájával. A Safariban koppintson a Megosztás, majd a **Főképernyőhöz adás** lehetőségre. Ezután úgy nyílik meg, mint egy alkalmazás, azzal az ikonnal, amely a Finder Plusé akkor a Macen. Ha később másikat szeretne, távolítsa el a Főképernyőről, és adja hozzá újra.

**Az iPhone-on** adja meg a mesterjelszót. Az oldalsáv kedvenceit, helyeit és meghajtóit látja, ugyanabban a sorrendben, vagy csak azokat, amelyeket [megosztásra kiválasztott](#megosztás).

- A felülete a Fájlok appéhoz hasonlít, a Mac mappa- és fájlikonjaival. Az első oldalon egy címre koppintva az alatta lévő rész összecsukható.
- A mappák **⋯** gombja a Lista és az Ikonok nézet között vált, rendezi a mappát, és megjeleníti a Macen. A felső mező név szerint szűri a mappát.
- Ha egy fájlon vagy mappán nyomva tartja az ujját, megnyitás nélkül is látja, mit tehet vele: másolhatja, mentheti, vagy megnyithatja, illetve megjelenítheti a Macen.
- A képek (a HEIC is), videók, zenék, PDF-ek és szövegek az iPhone-on nyílnak meg. A képet két ujjal vagy dupla koppintással nagyíthatja, és húzással léphet a következőre.
- A dokumentumok is megnyílnak: a Word (a képernyőhöz igazodó egyetlen hasábban), az Excel az összes munkalapjával, a PowerPoint, az RTF, az OpenDocument-szöveg, a CSV-táblázat és a formázott Markdown. A bennük lévő hivatkozások az iPhone-on nem működnek. A ZIP-, TAR- és 7z-archívumoknak a tartalomjegyzéke látszik.
- A Pages-, Numbers-, Keynote- és e-könyvfájlokról, valamint az iPhone-on nem lejátszható videókról egy kép látszik. A szöveg- és forráskódfájloknak az első 512 KB-ja jelenik meg.
- A megnyitott fájl alatti sávban csak ikonok vannak: a nyilak az előző és a következő fájlra visznek, a többit az alábbiak írják le. Ugyanezek a műveletek a Megosztás kivételével a **⋯** alatt szöveggel is megtalálhatók.
- A **Megosztás…** (négyzet nyíllal) egy másik alkalmazásnak adja át a fájlt, 200 MB-ig. Hosszú fájlnál a gomb körüli gyűrű mutatja, mennyi érkezett meg; ha a gomb kitöltött lesz, koppintson rá újra.
- A **Másolás** (a **⋯** alatt, vagy a fájlt nyomva tartva) a képet, illetve a szöveg-, forráskód-, CSV- vagy Markdown-fájl szövegét az iPhone vágólapjára teszi, hogy egy másik alkalmazásba beilleszthesse. Más fájlt az iOS nem enged így másolni a webes alkalmazásoknak; ezekhez a **Megosztás…** vagy a **Másolás az iPhone Fájlok appjába** használható. A nagy képeket legfeljebb 3000 képpontos méretben, a szövegfájlokat 512 KB-ig másolja.
- A **Másolás az iPhone Fájlok appjába** (mappa nyíllal) másolatot ment az iPhone-ra. A Safariban hagyja jóvá a letöltést; a fájl a Fájlok app Letöltések mappájába kerül, és bármekkora lehet. A Főképernyőre tett appban a megosztási menü nyílik meg: ott válassza a **Mentés a Fájlokba** lehetőséget, 200 MB-ig.
- A **Megnyitás a Macen** (képernyő nyíllal) a Macen, a szokásos alkalmazásában nyitja meg a dokumentumot. A **⋯ → Megnyitás a Macen ezzel…** a Mac többi alkalmazását sorolja fel, amely meg tudja nyitni; a terminálok kimaradnak, mert lefuttathatnák a fájlt. Alkalmazás, szkript, archívum, lemezkép és webes hivatkozás nem nyitható meg az iPhone-ról; ezekhez a **Megjelenítés a Macen** (képernyő mappával) használható, amely új lapon mutatja meg az elemet a Finder Plusban.

**Mi védett, és hogyan?**

- Csak olvas. Az iPhone-ról semmi nem módosítható, helyezhető át, nevezhető át vagy törölhető.
- A rejtett fájlok, a Könyvtár és a Finder Plus adatai nem látszanak. A jelszóval védett elemek zárolva maradnak.
- Az iPhone 30 perc tétlenség után zárolódik, 12 óra után pedig mindenképpen. Az iPhone-on a lakat azonnal zárol, a beállításokban az **Összes zárolása** minden iPhone-t zárol. A mesterjelszó megváltoztatása ugyanezt teszi.
- Öt hibás jelszó után várni kell a következő próbálkozásig, minden alkalommal tovább.
- A tanúsítvány csak ehhez a Machez tartozik, és csak helyi hálózati címekre érvényes. A kulcsa soha nem hagyja el a Macet. Ha már nem használja az iPhone-hozzáférést, törölje a tanúsítványt az iPhone-on: Beállítások → Általános → VPN- és eszközfelügyelet.

A Macnek ébren kell lennie, futó Finder Plusszal, az iPhone-nal azonos hálózatban. A vendéghálózatokon és egyes munkahelyi hálózatokon az eszközök nem érik el egymást.

#### Megosztás

Az oldalsávban az **Eszközök** alatti **Megosztás** határozza meg, mely meghajtókat és mappákat láthatja az iPhone. Ugyanezt az oldalt nyitja meg a **Beállítások → iPhone-hozzáférés → Kiválasztás…** gomb is. A változások azonnal érvényesek, az éppen feloldott iPhone-on is.

- Kezdetben az oldalsávon lévő minden elem meg van osztva, a később csatlakoztatott meghajtók is. Az indítólemez egésze nincs.
- Amint átállít egy kapcsolót, csak az lesz megosztva, ami be van kapcsolva. A később csatlakoztatott meghajtók ekkor nem látszanak, amíg be nem kapcsolja őket. **Az oldalsáv teljes megosztása** visszaállítja a kezdeti állapotot.
- A megosztott mappával minden meg van osztva, ami benne van. Egy megosztott mappán belüli mappánál az **Ennek része: „…”** felirat látszik, és a kapcsolója nem állítható át. Ha például csak a Dokumentumokat szeretné megosztani, kapcsolja ki a saját mappáját, és kapcsolja be a Dokumentumokat.
- A **Mappa hozzáadása…** olyan mappát oszt meg, amely nincs az oldalsávon. Mappákat az oldalra is ejthet. Ezek a **További mappák** alatt jelennek meg, ahol az **✕** szünteti meg a megosztásukat.
- A megosztott meghajtó akkor is a listán marad **Nincs csatlakoztatva** felirattal, amikor nincs a gépben. Az alkalmazás magát a meghajtót ismeri fel, így egy másik, azonos nevű meghajtó nem lesz helyette megosztva. Szervereknél és annál a néhány meghajtónál, amelynek nincs azonosítója, ez nem működik; ezeket a nevük alapján ismeri fel.
- A rejtett fájlok, a Könyvtár és a Finder Plus adatai soha nem látszanak, akkor sem, ha a teljes indítólemezt megosztja.

### Hálózati szerverek

A **⇧⌘K** SMB-, AFP- vagy NFS-szerverhez csatlakozik, például `smb://szerver.local/megosztás` címmel. Az `smb://` előtag nélkül írt címet a program SMB-megosztásnak veszi. A **Közeli szerverek felderítése** a helyi hálózaton hirdetett SMB-szervereket keresi meg. A jelszót a macOS Kulcskarika tárolja, ha ezt kéri. Nevet és jelszót a címbe ne írjon: a program az ilyen címet elutasítja. Ha egy korábbi verzió mentett ilyet, a program törli belőle a jelszót, de a régi mentésekben még benne lehet, ezért érdemes a szerveren megváltoztatni. Egy mentett szerver eltávolítása a jelszavát is törli a Kulcskarikáról. A szervert a sorában lévő **⏏** gombbal választhatja le. A funkció béta állapotú, és a **Beállítások → Funkciók** lapon elrejthető.

### Ejtőpolc

Az Ejtőpolc fájlok ideiglenes gyűjtőhelye, amelyet a **⌥Szóköz** bármelyik alkalmazásból megnyit a képernyő tetején. Notchos Macen a notchból nyílik ki, és ha a **Beállítások → Funkciók → Ejtőpolc megnyitása a notchnál** be van kapcsolva, az egér vagy a húzott fájlok notchhoz mozgatása is megnyitja; ilyenkor bezárul, ha az egér elhagyja. A ráhúzott fájlokat csak megjegyzi, nem mozgatja, és onnan bárhová továbbhúzhatja őket. Ha a fájlt a polc egyik rögzített mappájára ejti, a program át is helyezi, a **⌥** nyomva tartásával pedig másolja; ez a polcról visszavonható.

Az oldalsáv Ejtőpolcán egy fájlra kattintva a program a vágólapra másolja a fájlt; a fájlok melletti területre kattintva az összeset.

Az oldalsávban az **Eszközök** alatti **Ejtőterület** ugyanezeket a fájlokat külön oldalon, egy lapon mutatja. Fájlokat az oldalon bárhová ejthet, a **Kiválasztás…** gombbal is hozzáadhat, vagy az oldalsáv sorára is ráejtheti őket; a sor kiírja, hány fájl van félretéve. Egy fájlt a listából húzva használhat fel, dupla kattintással megnyithatja, **Az összes másolása** pedig mindet a vágólapra másolja. Az **Eltávolítás** és a **Törlés** csak a listáról veszi le a fájlokat, maguk a fájlok megmaradnak. Az időközben áthelyezett vagy törölt fájlnál a **Már nincs ott** felirat látszik.

## Előnézet és megosztás

A **Szóköz** a Bepillantást, a **⌘Y** a macOS Gyorsnézetét nyitja meg. A ← és → mindkettőben az előző és a következő fájlra lép, ahogy a ↑ és ↓ is; Ikonok nézetben ezek egy sort lépnek. A kijelölés is követi. Oszlopok nézetben ugyanannak az oszlopnak a fájljai között lép. Ha a Gyorsnézet közben másik fájlt jelöl ki az ablakban, azt mutatja. A beállításokban választhatja, hogy a Szóköz is a Gyorsnézetet nyissa meg.

A Bepillantás a fájl adatait is mutatja. Innen megoszthatja, másik alkalmazással megnyithatja, vagy munkaterülethez adhatja a fájlt.

A szövegfájlokból az első 512 KB látszik. A program a képeket, PDF-eket, hangokat, videókat és szövegeket maga jeleníti meg, a többit a macOS megjelenítőjével.

A `.md` fájlok beépített szerkesztőben nyílnak meg, Előnézet, Szerkesztés és Osztott móddal. A szerkesztő 8 MB-ig nyit meg fájlt. Az előnézetben kipipált jelölőnégyzet azonnal mentődik. A szerkesztett szöveget a **Mentés** írja a fájlba, de a lap elhagyásakor és kilépéskor a program magától is ment. A mentés megőrzi a fájl címkéit, létrehozási dátumát és jogosultságait. Ha szerkesztés közben egy másik alkalmazás módosította a fájlt, a Mentés megkérdezi, melyik változat maradjon; a lap elhagyásakor vagy kilépéskor a szerkesztései ehelyett egy másolatba kerülnek a fájl mellé, és a program semmit nem ír felül. Ha nem kéri a módosítást, távozás előtt válassza a **Visszaállás** gombot. Az **Ezen az oldalon** a címsorokat sorolja fel; egyre kattintva odaugrik. Az internetes képeket a program letiltja, amíg egyenként be nem tölti őket.

A **Megosztás** a macOS saját megosztási menüje, és a teljes kijelölést egyben adja át. A fejlécben, a **Fájl** menüben, a Bepillantásban és a helyi menükben található, és nem érhető el, ha nincs kijelölt vagy előnézetben megnyitott fájl. A mellette lévő **AirDrop** gomb ugyanezeket a fájlokat közvetlenül AirDroppal küldi el.

### AirDrop

Az **Ugrás → AirDrop** (**⇧⌘R**) az AirDrop-oldalt nyitja meg. Ugyanezt teszi az oldalsáv **AirDrop** sora, valamint a fejléc AirDrop gombja, ha nincs kijelölt elem.

- **Küldés:** húzzon fájlokat és mappákat az oldalra, vagy kattintson a **Kiválasztás…** gombra. Ezek a **Küldésre kész** listába kerülnek, és más mappákból is tehet hozzájuk. A **Küldés…** a macOS ablakát nyitja meg, ahol az eszközt választhatja ki. Az elküldött fájlok lekerülnek a listáról; ha megszakítja a küldést, ott maradnak. Maguk a fájlok a helyükön maradnak.
- A **Fogadott fájlok** a Letöltések mappa utolsó 20, AirDroppal érkezett elemét mutatja, a legújabbal kezdve. Dupla kattintással megnyithatja, vagy megjelenítheti a mappájában.
- Az **AirDrop-beállítások** a Rendszerbeállításokat nyitja meg, ahol megadhatja, ki küldhet fájlokat erre a Macre.
- **A Finder AirDrop-ablaka** gomb a Finder ablakát nyitja meg, amely a közeli eszközöket mutatja. Ezt a listát a macOS más alkalmazásnak nem adja át, ezért az oldal nem tudja megjeleníteni.

Ha inkább a Finder ablakát használná, a **Beállítások → Ablak és lapok** lapon az AirDropnál válassza a **Beépített** lehetőséget. A gomb és a menü ezután azt nyitja meg.

## Fejlesztői eszközök

### Terminal, szerkesztő és szkriptek

A **⌥⇧⌘T** a kiválasztott Terminalt, a **⌥⇧⌘E** a szerkesztőt nyitja meg az aktuális mappában. Ha ki van jelölve egy mappa, azt használják. A helyi menü **Útvonal másolása** parancsa a kijelölt elemek útvonalát másolja, az üres területen pedig az aktuális mappáét.

Egy `.sh`, `.bash`, `.zsh` vagy `.command` fájl megnyitása **lefuttatja** a szkriptet a saját mappájában, az első sorában (`#!`) megadott értelmezővel. Ha csak megnézné, válassza a helyi menü **Speciális műveletek → Szkript szerkesztése** parancsát. Ha a szkripteknek mindig a szerkesztőben kell megnyílniuk, kapcsolja ki a **Szkriptek futtatása megnyitáskor** beállítást; futtatni ekkor a helyi menü **Speciális műveletek → Futtatás a Terminalban** parancsával lehet. Az internetről letöltött szkriptnél a program előbb rákérdez.

### Git

A menüsor **Git** menüje a megnyitott mappa tárolójával dolgozik, akkor is, ha annak egy almappájában van. Az első sora a tárolót és az ágat mutatja. Tárolón kívül a parancsok halványak.

- A **Commit…** felsorolja a teljes tároló módosult fájljait, és commitként menti őket. A Git által figyelmen kívül hagyott fájlok nem szerepelnek a listában.
- Az üzenet már ki van töltve, például „Update README.md”, „Add 2 files” vagy „Update 3 files”. Angol nyelvű, ahogy a commitoknál szokás. A **Return** elfogadja, de sajátot is írhat; az **⌥Return** új sort kezd.
- Ha egy másik eszközzel már előkészített (staged) módosításokat, csak azok kerülnek a commitba, hacsak be nem jelöli **A nem előkészített (unstaged) módosítások is** négyzetet.
- A **Commit és push** a commitot a szerverre is elküldi.
- A **Push** elküldi a commitjait. Ha az ág még nincs a szerveren, létrehozza ott. A program sosem írja felül a szerver újabb commitjait, hanem előbb pullt kér.
- A **Pull** letölti az új commitokat, és egyesíti őket az Ön ágával, vagy rebase-t végez, ha a Git így van beállítva. Ha mindkét oldalon ugyanazok a sorok változtak, minden marad, ahogy volt, és a program megnevezi a fájlokat. Az ilyen ütközést egy szerkesztőben vagy a Terminalban oldhatja fel.
- Az alul megjelenő üzenet **Mégsem** gombja leállítja a pusht vagy a pullt.

A Git lefuttathatja a tárolóhoz tartozó programokat, ezért a program tárolónként egyszer rákérdez, mielőtt ott Gitet használna. Csak akkor engedélyezze, ha megbízik a mappa forrásában.

A program a Macre telepített Gitet használja, annak beállításaival és bejelentkezésével. Jelszót nem tud kérni: ha a szervernek szüksége van rá, jelentkezzen be egyszer a Terminalban. A **⌘Z** nem vonja vissza a commitot, a pusht és a pullt.

### Telepített csomagok

Egy listában mutatja a Homebrew, npm, pip, Cargo és Go csomagjait. A törlési és takarítási parancsokat csak a vágólapra másolja, sosem futtatja.

- **Mással együtt jött:** olyan Homebrew-csomag, amelyet egy másik igényelt.
- **Két egyforma:** ugyanabból a csomagból több verzió is telepítve van.
- **Rég nem futott:** a csomag mappája 180 napnál régebben módosult. Ez a telepítés vagy frissítés ideje, nem a tényleges használaté.
- A pip-csomagok méretét a program nem méri, náluk 0 szerepel.
- **Lista mentése…:** fájlba menti a listát.

### MI-ügynökök

A lap a Claude Code és a Codex helyi naplóiból számolja a tokenhasználatot, felsorolja a gépen futó helyi szervereket és az ügynökökhöz beállított projekteket.

- A token-szám tájékoztató. Minden válasz egyszer számít, azon a napon, amikor született, akkor is, ha több naplóban szerepel, mint az alügynököknél és a folytatott munkameneteknél.
- A költség durva becslés: egységesen 4,2 dollár millió tokenenként, modelltől függetlenül.
- Projektnek az a mappa számít, amelyben van `CLAUDE.md`, `AGENTS.md`, `.mcp.json` vagy hasonló beállításfájl. A program a saját mappában két szint mélyen keres; mást kézzel vehet fel.
- A szerver leállítása megerősítést kér. A program leállás előtt ellenőrzi, hogy ugyanaz a folyamat figyel-e még a porton.

### A Mac névjegye

A gép típusát, chipjét, memóriáját, macOS-verzióját, működési idejét, akkumulátorának állapotát, lemezét, kijelzőit és biztonsági beállításait (FileVault, SIP és tűzfal) mutatja. Csak olvas, semmit nem módosít.

## Beállítások és adatkezelés

A beállítások (**⌘,**) nyolc lapon vannak: Általános, Megjelenés, Ablak és lapok, Funkciók, Védelem, iPhone-hozzáférés, Billentyűparancsok, Támogatás.

| Beállítás | Hol? | Megjegyzés |
| --- | --- | --- |
| Nyelv | Általános | 10 nyelv; az ablak azonnal vált, a menüsor a program újraindítása után |
| Terminal és szerkesztő | Általános | Csak a telepített alkalmazások közül választhat. Terminál: Terminal, iTerm, Warp és Ghostty. Szerkesztő: Visual Studio Code, Cursor, Zed, Xcode, Sublime Text, Nova, BBEdit, Antigravity, Claude és ChatGPT |
| Szkriptek futtatása megnyitáskor | Általános | Alapesetben be van kapcsolva; kikapcsolva a szkript a szerkesztőben nyílik meg |
| Letöltések mappa | Általános | A rendrakásra és a widgetre hat, a tárhelytisztításra nem |
| Szinkronizálás az iCloud Drive-on át | Általános | Alapesetben ki van kapcsolva; lásd [Szinkronizálás a Mac gépek között](#szinkronizálás-a-mac-gépek-között) |
| Alaphelyzetbe állítás | Általános | A szinkronizálást is kikapcsolja. A kedvencek, címkék, hálózati szerverek, munkaterületek, gyűjtemények, jegyzetek, szinkronok és a [Megosztás](#megosztás) alatti választása megmaradnak |
| Téma és kiemelőszín | Megjelenés | Sötét, világos vagy a rendszert követő téma; a rendszer színe (alapértelmezés), kész vagy egyéni szín |
| Mappaikonok | Megjelenés | Liquid Glass (alapértelmezés) vagy Hagyományos Finder |
| Alkalmazásikon | Megjelenés | Hét változat: Finder Plus, Üvegmappa, Éjfél, Naplemente, Smaragd, Fájlok, világos és Fájlok, sötét |
| Ablakháttér | Megjelenés | Alapértelmezett, sötét vagy világos, a sötét és a világos témához külön |
| Ikonméret és Ikonok közötti távolság | Megjelenés | 7-7 fokozat |
| Fájlelőnézetek | Megjelenés | Ikonnézetben kitöltött, vagy olyan, mint a Finderben; a Nézet menü **Fájlelőnézetek** pontjában is |
| Elemek háttere | Megjelenés | Ikonnézetben keretes kártya minden elem mögött |
| Infógomb és típuscímkék | Megjelenés | Ikonnézetben a mappák „i” gombja, amely az infópanelt nyitja meg, és a fájlok típuscímkéje (például TXT) |
| Mappaméretek | Megjelenés | A képernyőn lévő mappák mérése. Kikapcsolva csak az elemeiket számolja meg, ami lassú és hálózati meghajtókon gyorsabb; az Infó és a Tárhelylencse ekkor is mér |
| Lapok és mappa visszaállítása indításkor | Ablak és lapok |  |
| Információs panel megjelenítése alapértelmezetten | Ablak és lapok |  |
| Gyors előnézet | Ablak és lapok | A Szóköz a Bepillantást vagy a macOS Gyorsnézetét nyissa meg |
| Infó megjelenítése | Ablak és lapok | A Finder Plus vagy a Finder ablakában |
| AirDrop | Ablak és lapok | Az Egyéni a Finder Plus AirDrop-oldala, a Beépített a Finder AirDrop-ablaka |
| Ejtőpolc az oldalsávon | Ablak és lapok |  |
| Az új ablakok tartalma | Ablak és lapok | A Kezdőlap, a számítógép meghajtóinak oldala, az Íróasztal, a Dokumentumok, a Letöltések vagy egy választott mappa. Indításkor az utolsó mappa az első, ha annak megnyitását választotta; a visszaállított lapok az oldal mellett maradnak |
| Az új lapok tartalma | Ablak és lapok | Az aktív panel másolata vagy a számítógép meghajtóinak oldala |
| Az új panelek tartalma | Ablak és lapok | Mit mutassanak a lap felosztásakor hozzáadott panelek |
| Munkaterületek, Gyűjtemények, Kedvencek, Hálózat | Funkciók | Kikapcsolva eltűnnek az oldalsávról és a menükből; a mentett elemek megmaradnak |
| iPhone | Funkciók | Csatlakoztatott iPhone keresése és megjelenítése az oldalsávon |
| AirDrop | Funkciók | Az AirDrop megjelenítése az oldalsávon. Kikapcsolva a fejlécben és a menükben továbbra is ott van |
| Ejtőpolc megnyitása a notchnál | Funkciók | Notchos Macen az egér vagy a húzott fájlok notchhoz mozgatása megnyitja a polcot. Alapból kikapcsolva |
| A Mac böngészése iPhone-ról | iPhone-hozzáférés | Alapesetben ki van kapcsolva; lásd [iPhone-hozzáférés](#iphone-hozzáférés) |
| Megosztott meghajtók és mappák | iPhone-hozzáférés | A [Megosztás](#megosztás) oldalt nyitja meg |
| Lapsáv helye és stílusa | Ablak és lapok | Felül vagy az oldalsávban; a felső lapok Liquid Glass, Finder vagy Klasszikus (macOS Sequoia) stílusúak |

### Szinkronizálás a Mac gépek között

A **Beállítások → Általános → Szinkronizálás az iCloud Drive-on át** kapcsoló azonos állapotban tartja a Mac gépeit. Mindegyik gépen külön kell bekapcsolni, és bekapcsolt iCloud Drive kell hozzá.

| Közös | Gépenként külön marad |
| --- | --- |
| Kedvencek és sorrendjük, a címkék beállításai (színek, elrejtett címkék, sorrend, a programban létrehozott és törölt címkék), munkaterületek a jegyzeteikkel és weboldalaikkal, mentett elrendezések, kitűzött mappák | Nyitott lapok, előzmények, gyűjtemények, védett elemek és jelszavak, a fájlokon lévő címkék |
| A Megjelenés lap minden beállítása | Hálózati szerverek, mappaszinkronok, választott alkalmazások, nyelv, ablakbeállítások, iPhone-hozzáférés |
| A Kezdőlap: widgetek, gyorsjegyzet, visszaszámláló, órák, időjárás városa, beépített háttér | Saját háttérkép |

- **Bekapcsolás a második gépen:** ha az iCloudban már vannak beállítások, a program előbb rákérdez. A megjelenést és a Kezdőlapot onnan veszi át, a kedvencek, a címkék, a munkaterületek és az elrendezések mindkét gépről megmaradnak. Ha egy címkének mindkét helyen van színe, az iCloudban lévő marad. Két eltérő gyorsjegyzetet összefűz.
- **Ütközés:** ha két gépen ugyanazt a beállítást vagy munkaterületet módosítja, a későbbi módosítás marad meg. Az egyik gépen törölt elem a többiről is eltűnik.
- **Címkék:** az átnevezés és a törlés csak az adott gép fájljait módosítja. A többi gépen a címke eltűnik a listákból, és akkor jelenik meg újra, ha ott megnyit egy mappát, amelyben egy fájlon még rajta van.
- **Mappák:** csak a hivatkozás közös, a fájlok nem. A saját mappán belüli helyek eltérő felhasználónévvel is működnek, a többi ott, ahol a mappa ugyanazon a helyen megvan.
- **A fájl:** az iCloud Drive `Finder Plus` mappájában lévő `Finder Plus Sync.json`. Olvasható szöveg, ezért ne írjon jelszót a munkaterületek jegyzeteibe vagy a gyorsjegyzetbe. A mappán a Beállításokban választott programikon látszik, ahogy az Apple programjainak mappáin is. Ha bekapcsolt szinkronizálás mellett törli a fájlt, a program újra létrehozza; az olvashatatlan fájlt soha nem írja felül.
- **Ami kell hozzá:** csak iCloud Drive, fejlesztői fiók vagy szerver nem. A fájlt csak az Apple-fiókja védi.

### Hol tárolja az adatokat?

Minden a `~/Library/Application Support/Finder Plus` mappában van.

| Fájl | Tartalom |
| --- | --- |
| store.json | Beállítások, munkaterületek, kedvencek, mappajegyzetek, címkeszínek, szinkronok |
| store.before-sync.json | A beállítások az iCloud-szinkronizálás bekapcsolása előttről |
| cloud-sync.json | Mit osztott meg utoljára ez a Mac |
| trash-origins.json | A Kukába tett elemek eredeti helye |
| Protection/master-key.json | A titkosított mesterkulcs, azaz a helyreállítási rekord |
| Protection/collections.fpvault | A Privát széf |
| Collections/ | A többi rekordgyűjtemény |
| iPhone Access/authority.json | A tanúsítvány, amelyről az iPhone-ok felismerik ezt a Macet, és a kulcsa. Ne adja ki senkinek. Ha törli, minden iPhone-t újra be kell állítani |

Ha a store.json megsérül, a program félreteszi `store.corrupt-…` néven, és alapbeállításokkal indul. Biztonsági mentéshez a teljes mappát érdemes elmenteni. Egy korai verzió `Files/store.json` fájlban lévő beállításait a program magától átveszi.

## Billentyűparancsok

A fájlműveletek parancsai a kijelölt elemekre hatnak; szöveg írása közben a ⌘C, ⌘V és ⌘Z a szövegre vonatkozik.

| Művelet | Billentyű |
| --- | --- |
| Keresés | ⌘F |
| A megnyitott mappa szűrése | ⌘K |
| Ugrás mappára | ⌘L |
| Vissza, előre, szülőmappa | ⌘\[ , ⌘\] , ⌘↑ |
| Kezdőlap, a számítógép oldala | ⇧⌘H, ⇧⌘C |
| AirDrop | ⇧⌘R |
| Új ablak, új lap | ⌘N, ⌘T |
| Új mappa, új mappa a kijelöltekkel | ⇧⌘N, ⌃⌘N |
| Új munkaterület, váltás munkaterületre | ⌥⌘N, ⌃1–⌃9 |
| Kijelölés mozgatása, bővítése | nyilak, ⇧ + nyíl |
| Első, utolsó elem | Home, End |
| Elem kijelölése a nevével | a név begépelése |
| Megnyitás, Bepillantás, Gyorsnézet | ⌘O vagy ⌘↓, Szóköz, ⌘Y |
| Infó megjelenítése | ⌘I |
| Átnevezés | Return |
| Duplikálás, alias | ⇧⌘D, ⌃⌘A |
| Kukába vagy vissza a helyére | ⌘⌫ |
| Kuka ürítése | ⇧⌘⌫ |
| Visszavonás, újra | ⌘Z, ⇧⌘Z |
| Előzmények | ⌥⌘Z |
| Hozzáadás a kedvencekhez | ⇧⌘L |
| Panelek, felcserélés, váltás | ⌘D, ⌘U, Tab |
| Másolás, áthelyezés a másik panelbe | F5, F6 |
| Mappák összehasonlítása | ⌃⌘C |
| Nézetek | ⌘1–⌘5 |
| Oldalsáv, infópanel | ⌥⌘S, ⇧⌘P |
| Rejtett fájlok, frissítés | ⇧⌘. , ⌘R |
| Rendrakás, tárhelytisztítás | ⌥⌘T, ⌥⌘K |
| Terminal, szerkesztő | ⌥⇧⌘T, ⌥⇧⌘E |
| Csatlakozás szerverhez | ⇧⌘K |
| Ejtőpolc, bármely alkalmazásból | ⌥Szóköz |
| Széf zárolása | ⌃⇧⌘L |
| Beállítások | ⌘, |

## Hibaelhárítás és gyakori kérdések

A legtöbb meglepő eredmény mögött hiányzó engedély, a Spotlight indexe vagy egy szándékos korlát áll.

| Jelenség | Ok | Megoldás |
| --- | --- | --- |
| Üres a Kuka, vagy nem találja a benne lévő fájlt | Nincs Teljes lemezhozzáférés | Adja meg a Rendszerbeállításokban, majd indítsa újra a programot |
| Egy fájl létezik, de az Összes fájl keresés nem találja | A Spotlight nem indexelte a helyet | Nyissa meg a mappát, és keressen az aktuális mappában |
| A Képernyőképek gyorskereső nem talál meg egy képet | A képet átnevezték, és a macOS jelölése is elveszett róla | Keressen a fájl nevére, vagy használja a Képek gyorskeresőt |
| Két azonosnak tűnő fájl nincs a metszetben | Más a nevük, az almappájuk vagy a tartalmuk | Hasonlítsa össze a SHA-256 értéküket az Infó ablakban |
| Törlés után nem nőtt a szabad hely | Az elemek a Kukában vannak | Ürítse a Kukát |
| A Kuka nem jelenik meg a tárhelytisztításban | A program nem olvashatja a Kukát, vagy a Kuka üres | Adjon Teljes lemezhozzáférést, majd indítsa újra a programot |
| A szinkron után a törölt fájl megmaradt a célban | A szinkron sosem töröl a célból | Törölje kézzel |
| A szkript megnyitáskor lefutott | Ez a megnyitás alapértelmezett működése | Kapcsolja ki a Szkriptek futtatása megnyitáskor beállítást, vagy használja a Szkript szerkesztése parancsot |
| Az iPhone nem éri el a Macet | A Mac alszik, nem fut a Finder Plus, vagy más hálózaton vannak | Ébressze fel a Macet, és ellenőrizze mindkettő Wi-Fi-hálózatát. Ha a név nem működik, használja a számokból álló címet: **Beállítások → iPhone-hozzáférés** |
| A Safari szerint a kapcsolat nem privát | A tanúsítvány nincs telepítve az iPhone-on, vagy nincs bekapcsolva | Végezze el az [iPhone-hozzáférés](#iphone-hozzáférés) 2. és 3. lépését |
| A RAR nem csomagolható ki | A formátum nem támogatott | Használjon külön kicsomagolót |

**Elveszhet fájl a tárhelytisztítás miatt?** A Kuka kategórián kívül minden visszahozható, amíg a Kukát ki nem üríti. Mielőtt ürítené, nézze át a Telepítők kategóriát, mert az előre ki van jelölve.

**Mi történik, ha egy nagy művelet közben megszakítom a másolást?** A már teljesen átmásolt elemek megmaradnak, és ezt a részt is visszavonhatja. A félig átmásolt elemet a program eltávolítja a célból; az eredeti érintetlen marad.

**Látják más programok a jegyzeteimet, munkaterületeimet és kedvenceimet?** A Finder nem mutatja őket, mert a Finder Plus saját fájljában vannak. A címkék viszont közösek.

**Elveszítem a fájljaimat, ha törlöm a programot?** Nem, mert a fájlok a helyükön vannak. A Privát széf és a `.finderlock` fájlok megnyitásához azonban kell a program, a helyreállítási rekord és a jelszó.

## Tesztek

Ez a szakasz fejlesztőknek szól. Az összes tesztet a `./Scripts/test_all.sh` futtatja, külön pedig ezek indíthatók:

| Szkript | Mit ellenőriz? |
| --- | --- |
| `./Scripts/test_protection.sh` | Jelszócsere, mentés és visszaállítás, archívumok titkosítása és feloldása, a módosított archívumok elutasítása |
| `./Scripts/test_core.sh` | A munkaterületek és a téma mentése, az oldalsáv sorrendje, a Finder-címkék csoportjai és színei, lapok váltása és bezárása, előnézetek betöltése, könyvjelzők, a keresés megszakítása |
| `./Scripts/test_file_tools.sh` | Csoportos átnevezés, képek konvertálása és fájlméret |
| `./Scripts/test_file_operations.sh` | Vágólap, egyesítés, visszavonás és újra, Kuka, archívumok, zárolás és jogosultságok |
| `./Scripts/test_browsing.sh` | Rendezés, fájltípusok, mappák listázása és frissítése, mappaméretek, helyek neve, ikonméretek, Markdown-blokkok, emlékek és a fordítások fájljai |
| `./Scripts/test_unit.sh` | Fájlműveletek, mentett beállítások és ablakállapot, vizsgálatok és formázás, ablakműveletek és keresés, iPhone-hozzáférés |

A `test_unit.sh` egyetlen csoportot is futtathat: írja utána az `Operations`, `State`, `Tools`, `Feature` vagy `Phone` nevet. A `KNOWN` szóval kezdődő sor ismert, még nyitott hibát jelez.
