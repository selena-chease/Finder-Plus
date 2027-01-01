import Foundation

/// Translations for batch rename, image conversion and size reduction, looked
/// up by their English text.
enum FileToolStrings {
    private static let languages = ["hu", "de", "es", "fr", "it", "pt", "pl", "ja", "zh"]

    static func translation(_ english: String, code: String) -> String? {
        guard let row = table[english], let index = languages.firstIndex(of: code), row.indices.contains(index) else { return nil }
        return row[index]
    }

    static var isComplete: Bool { table.values.allSatisfy { $0.count == languages.count } }

    // hu, de, es, fr, it, pt, pl, ja, zh
    private static let table: [String: [String]] = [
        "Quick Actions": ["Gyorsműveletek", "Schnellaktionen", "Acciones rápidas", "Actions rapides", "Azioni rapide", "Ações rápidas", "Szybkie czynności", "クイックアクション", "快速操作"],
        "No Quick Actions": ["Nincs gyorsművelet", "Keine Schnellaktionen", "Sin acciones rápidas", "Aucune action rapide", "Nessuna azione rapida", "Sem ações rápidas", "Brak szybkich czynności", "クイックアクションなし", "无快速操作"],
        "Open in": ["Megnyitás itt", "Öffnen in", "Abrir en", "Ouvrir dans", "Apri in", "Abrir em", "Otwórz w", "開く場所", "打开于"],
        "New Folder": ["Új mappa", "Neuer Ordner", "Nueva carpeta", "Nouveau dossier", "Nuova cartella", "Nova pasta", "Nowy folder", "新規フォルダ", "新建文件夹"],
        "Show Info": ["Infó megjelenítése", "Informationen", "Mostrar información", "Lire les informations", "Mostra informazioni", "Mostrar informações", "Pokaż informacje", "情報を見る", "显示简介"],
        "Sorting": ["Rendezés", "Sortierung", "Ordenación", "Tri", "Ordinamento", "Ordenação", "Sortowanie", "並べ替え", "排序"],
        "Grouping": ["Csoportosítás", "Gruppierung", "Agrupación", "Regroupement", "Raggruppamento", "Agrupamento", "Grupowanie", "グループ分け", "分组"],
        "Panels": ["Panelek", "Bereiche", "Paneles", "Volets", "Riquadri", "Painéis", "Panele", "ペイン", "窗格"],
        "Open in Finder": ["Megnyitás a Finderben", "Im Finder öffnen", "Abrir en el Finder", "Ouvrir dans le Finder", "Apri nel Finder", "Abrir no Finder", "Otwórz w Finderze", "Finderで開く", "在访达中打开"],
        "Customize Folder…": ["Mappa testreszabása…", "Ordner anpassen …", "Personalizar carpeta…", "Personnaliser le dossier…", "Personalizza cartella…", "Personalizar pasta…", "Dostosuj folder…", "フォルダをカスタマイズ…", "自定义文件夹…"],
        "Customize Folder": ["Mappa testreszabása", "Ordner anpassen", "Personalizar carpeta", "Personnaliser le dossier", "Personalizza cartella", "Personalizar pasta", "Dostosuj folder", "フォルダをカスタマイズ", "自定义文件夹"],
        "Folder customized": ["Mappa testreszabva", "Ordner angepasst", "Carpeta personalizada", "Dossier personnalisé", "Cartella personalizzata", "Pasta personalizada", "Dostosowano folder", "フォルダをカスタマイズしました", "已自定义文件夹"],
        "Selected Folders": ["Kijelölt mappák", "Ausgewählte Ordner", "Carpetas seleccionadas", "Dossiers sélectionnés", "Cartelle selezionate", "Pastas selecionadas", "Zaznaczone foldery", "選択したフォルダ", "所选文件夹"],
        "Add to": ["Hozzáadás ehhez", "Hinzufügen zu", "Añadir a", "Ajouter à", "Aggiungi a", "Adicionar a", "Dodaj do", "追加先", "添加到"],
        "Workspace": ["Munkaterület", "Arbeitsbereich", "Espacio de trabajo", "Espace de travail", "Area di lavoro", "Espaço de trabalho", "Obszar roboczy", "ワークスペース", "工作区"],
        "Pinned": ["Rögzítettek", "Angeheftet", "Fijados", "Épinglés", "Fissati", "Afixados", "Przypięte", "ピン留め", "已固定"],
        "No workspaces": ["Nincs munkaterület", "Keine Arbeitsbereiche", "Sin espacios de trabajo", "Aucun espace de travail", "Nessuna area di lavoro", "Sem espaços de trabalho", "Brak obszarów roboczych", "ワークスペースなし", "没有工作区"],
        "New Panel": ["Új panel", "Neuer Bereich", "Panel nuevo", "Nouveau volet", "Nuovo riquadro", "Novo painel", "Nowy panel", "新規ペイン", "新建窗格"],
        "Advanced Operations": ["Speciális műveletek", "Erweiterte Aktionen", "Operaciones avanzadas", "Opérations avancées", "Operazioni avanzate", "Operações avançadas", "Operacje zaawansowane", "高度な操作", "高级操作"],
        "Rotate Left": ["Forgatás balra", "Nach links drehen", "Girar a la izquierda", "Faire pivoter à gauche", "Ruota a sinistra", "Rodar para a esquerda", "Obróć w lewo", "左に回転", "向左旋转"],
        "Rotate Right": ["Forgatás jobbra", "Nach rechts drehen", "Girar a la derecha", "Faire pivoter à droite", "Ruota a destra", "Rodar para a direita", "Obróć w prawo", "右に回転", "向右旋转"],
        "Create PDF": ["PDF létrehozása", "PDF erstellen", "Crear PDF", "Créer un PDF", "Crea PDF", "Criar PDF", "Utwórz PDF", "PDFを作成", "创建 PDF"],
        "Remove Background": ["Háttér eltávolítása", "Hintergrund entfernen", "Eliminar fondo", "Supprimer l’arrière-plan", "Rimuovi sfondo", "Remover fundo", "Usuń tło", "背景を削除", "移除背景"],
        "background removed": ["háttér nélkül", "ohne Hintergrund", "sin fondo", "sans arrière-plan", "senza sfondo", "sem fundo", "bez tła", "背景なし", "无背景"],
        "Rotated pictures: %d": ["Elforgatott képek: %d", "Gedrehte Bilder: %d", "Imágenes giradas: %d", "Images pivotées : %d", "Immagini ruotate: %d", "Imagens rodadas: %d", "Obrócone obrazy: %d", "回転した画像: %d", "已旋转图片：%d"],
        "Created PDFs: %d": ["Létrehozott PDF-ek: %d", "Erstellte PDFs: %d", "PDF creados: %d", "PDF créés : %d", "PDF creati: %d", "PDF criados: %d", "Utworzone pliki PDF: %d", "作成したPDF: %d", "已创建 PDF：%d"],
        "Backgrounds removed: %d": ["Eltávolított hátterek: %d", "Entfernte Hintergründe: %d", "Fondos eliminados: %d", "Arrière-plans supprimés : %d", "Sfondi rimossi: %d", "Fundos removidos: %d", "Usunięte tła: %d", "削除した背景: %d", "已移除背景：%d"],
        "Nothing stands out from the background.": ["Semmi sem emelkedik ki a háttérből.", "Nichts hebt sich vom Hintergrund ab.", "Nada destaca sobre el fondo.", "Rien ne se détache de l’arrière-plan.", "Nulla risalta sullo sfondo.", "Nada se destaca do fundo.", "Nic nie wyróżnia się z tła.", "背景から際立つものがありません。", "没有从背景中突出的内容。"],
        "Started “%@”": ["Elindítva: „%@”", "„%@“ gestartet", "“%@” iniciado", "« %@ » lancé", "“%@” avviato", "“%@” iniciado", "Uruchomiono „%@”", "“%@”を開始しました", "已启动“%@”"],
        "“%@” could not be started.": ["A(z) „%@” nem indítható el.", "„%@“ konnte nicht gestartet werden.", "No se ha podido iniciar “%@”.", "Impossible de lancer « %@ ».", "Impossibile avviare “%@”.", "Não foi possível iniciar “%@”.", "Nie udało się uruchomić „%@”.", "“%@”を開始できませんでした。", "无法启动“%@”。"],
        "Rename %d Items…": ["%d elem átnevezése…", "%d Objekte umbenennen…", "Renombrar %d ítems…", "Renommer %d éléments…", "Rinomina %d elementi…", "Renomear %d itens…", "Zmień nazwy (%d)…", "%d項目の名前を変更…", "重命名 %d 个项目…"],
        "Convert Images…": ["Képek konvertálása…", "Bilder konvertieren…", "Convertir imágenes…", "Convertir des images…", "Converti immagini…", "Converter imagens…", "Konwertuj obrazy…", "画像を変換…", "转换图片…"],
        "Reduce File Size…": ["Fájlméret csökkentése…", "Dateigröße reduzieren…", "Reducir tamaño de archivo…", "Réduire la taille du fichier…", "Riduci dimensioni file…", "Reduzir tamanho do ficheiro…", "Zmniejsz rozmiar pliku…", "ファイルサイズを縮小…", "减小文件大小…"],
        "Name and number": ["Név és sorszám", "Name und Nummer", "Nombre y número", "Nom et numéro", "Nome e numero", "Nome e número", "Nazwa i numer", "名前と番号", "名称和编号"],
        "Find and replace": ["Keresés és csere", "Suchen und ersetzen", "Buscar y reemplazar", "Rechercher et remplacer", "Trova e sostituisci", "Localizar e substituir", "Znajdź i zamień", "検索と置換", "查找和替换"],
        "Start at": ["Kezdőszám", "Beginnen bei", "Empezar en", "Commencer à", "Inizia da", "Começar em", "Zacznij od", "開始番号", "起始编号"],
        "Digits": ["Számjegyek", "Ziffern", "Dígitos", "Chiffres", "Cifre", "Dígitos", "Cyfry", "桁数", "位数"],
        "Order": ["Sorrend", "Reihenfolge", "Orden", "Ordre", "Ordine", "Ordem", "Kolejność", "順序", "顺序"],
        "As shown": ["Ahogy látható", "Wie angezeigt", "Como se muestra", "Tel qu’affiché", "Come mostrato", "Como apresentado", "Jak wyświetlono", "表示順", "按显示顺序"],
        "Date taken": ["Készítés dátuma", "Aufnahmedatum", "Fecha de captura", "Date de prise de vue", "Data di scatto", "Data de captura", "Data wykonania", "撮影日", "拍摄日期"],
        "Find": ["Keresett szöveg", "Suchen", "Buscar", "Rechercher", "Trova", "Localizar", "Znajdź", "検索", "查找"],
        "Replace with": ["Csere erre", "Ersetzen durch", "Reemplazar por", "Remplacer par", "Sostituisci con", "Substituir por", "Zamień na", "置換後", "替换为"],
        "Files with the same name, such as the photo and video of a Live Photo, share a number.": [
            "Az azonos nevű fájlok (például egy Live Photo képe és videója) közös sorszámot kapnak.",
            "Dateien mit gleichem Namen, etwa Foto und Video eines Live Photos, erhalten dieselbe Nummer.",
            "Los archivos con el mismo nombre, como la foto y el vídeo de una Live Photo, comparten número.",
            "Les fichiers de même nom, comme la photo et la vidéo d’une Live Photo, partagent un numéro.",
            "I file con lo stesso nome, come foto e video di una Live Photo, condividono il numero.",
            "Os ficheiros com o mesmo nome, como a fotografia e o vídeo de uma Live Photo, partilham o número.",
            "Pliki o tej samej nazwie, np. zdjęcie i wideo Live Photo, otrzymują ten sam numer.",
            "Live Photosの写真とビデオなど、同じ名前のファイルは同じ番号になります。",
            "同名文件（例如实况照片的照片和视频）使用相同编号。"],
        "Invalid name": ["Érvénytelen név", "Ungültiger Name", "Nombre no válido", "Nom non valide", "Nome non valido", "Nome inválido", "Nieprawidłowa nazwa", "無効な名前", "名称无效"],
        "Duplicate name": ["Ismétlődő név", "Doppelter Name", "Nombre duplicado", "Nom en double", "Nome duplicato", "Nome duplicado", "Powtórzona nazwa", "名前が重複", "名称重复"],
        "Already exists": ["Már létezik", "Bereits vorhanden", "Ya existe", "Existe déjà", "Esiste già", "Já existe", "Już istnieje", "すでに存在します", "已存在"],
        "Renamed items: %d": ["Átnevezett elemek: %d", "Umbenannte Objekte: %d", "Ítems renombrados: %d", "Éléments renommés : %d", "Elementi rinominati: %d", "Itens renomeados: %d", "Zmienione nazwy: %d", "名前を変更した項目：%d", "已重命名项目：%d"],
        "Selected files: %d": ["Kijelölt fájlok: %d", "Ausgewählte Dateien: %d", "Archivos seleccionados: %d", "Fichiers sélectionnés : %d", "File selezionati: %d", "Ficheiros selecionados: %d", "Wybrane pliki: %d", "選択したファイル：%d", "已选文件：%d"],
        "Format": ["Formátum", "Format", "Formato", "Format", "Formato", "Formato", "Format", "フォーマット", "格式"],
        "JPG opens on practically every phone and computer.": ["A JPG gyakorlatilag minden telefonon és számítógépen megnyílik.", "JPG lässt sich auf praktisch jedem Telefon und Computer öffnen.", "JPG se abre en prácticamente cualquier teléfono y ordenador.", "Le JPG s’ouvre sur pratiquement tous les téléphones et ordinateurs.", "JPG si apre praticamente su ogni telefono e computer.", "O JPG abre em praticamente todos os telemóveis e computadores.", "JPG otwiera się na praktycznie każdym telefonie i komputerze.", "JPGはほぼすべてのスマートフォンとコンピュータで開けます。", "JPG 几乎可以在所有手机和电脑上打开。"],
        "PNG keeps every detail and transparency, but photos become much larger.": ["A PNG minden részletet és az átlátszóságot is megőrzi, de a fotók jóval nagyobbak lesznek.", "PNG erhält alle Details und Transparenz, Fotos werden aber deutlich größer.", "PNG conserva todos los detalles y la transparencia, pero las fotos ocupan mucho más.", "Le PNG conserve tous les détails et la transparence, mais les photos sont bien plus lourdes.", "PNG conserva ogni dettaglio e la trasparenza, ma le foto diventano molto più grandi.", "O PNG mantém todos os detalhes e a transparência, mas as fotografias ficam muito maiores.", "PNG zachowuje wszystkie szczegóły i przezroczystość, ale zdjęcia są znacznie większe.", "PNGは細部と透明度を保持しますが、写真のサイズは大幅に大きくなります。", "PNG 保留所有细节和透明度，但照片会大很多。"],
        "HEIC files are small, but many non-Apple devices can’t open them.": ["A HEIC kis méretű, de sok nem Apple eszköz nem tudja megnyitni.", "HEIC-Dateien sind klein, lassen sich aber auf vielen Nicht-Apple-Geräten nicht öffnen.", "HEIC ocupa poco, pero muchos dispositivos que no son Apple no lo abren.", "Le HEIC est léger, mais de nombreux appareils non Apple ne peuvent pas l’ouvrir.", "HEIC occupa poco spazio, ma molti dispositivi non Apple non lo aprono.", "O HEIC é pequeno, mas muitos dispositivos que não são Apple não o abrem.", "Pliki HEIC są małe, ale wiele urządzeń innych niż Apple ich nie otwiera.", "HEICは小さいですが、Apple製以外の多くのデバイスでは開けません。", "HEIC 文件较小，但许多非 Apple 设备无法打开。"],
        "Convert": ["Konvertálás", "Konvertieren", "Convertir", "Convertir", "Converti", "Converter", "Konwertuj", "変換", "转换"],
        "Move originals to Trash": ["Eredetik áthelyezése a Kukába", "Originale in den Papierkorb legen", "Mover los originales a la Papelera", "Placer les originaux dans la corbeille", "Sposta gli originali nel Cestino", "Mover os originais para o Lixo", "Przenieś oryginały do Kosza", "元のファイルをゴミ箱に入れる", "将原文件移到废纸篓"],
        "New files are saved next to the originals.": ["Az új fájlok az eredetik mellé kerülnek.", "Neue Dateien werden neben den Originalen gesichert.", "Los archivos nuevos se guardan junto a los originales.", "Les nouveaux fichiers sont enregistrés à côté des originaux.", "I nuovi file vengono salvati accanto agli originali.", "Os novos ficheiros são guardados junto aos originais.", "Nowe pliki są zapisywane obok oryginałów.", "新しいファイルは元のファイルと同じ場所に保存されます。", "新文件保存在原文件旁边。"],
        "Largest size per picture": ["Képenkénti legnagyobb méret", "Maximale Größe pro Bild", "Tamaño máximo por imagen", "Taille maximale par image", "Dimensione massima per immagine", "Tamanho máximo por imagem", "Maksymalny rozmiar obrazu", "画像ごとの最大サイズ", "每张图片的最大大小"],
        "PDFs have no size limit here: only the pictures inside them are reduced.": ["PDF-nél ez a korlát nem érvényes: csak a benne lévő képek lesznek kisebbek.", "Für PDFs gilt dieses Limit nicht: Nur die enthaltenen Bilder werden verkleinert.", "Este límite no se aplica a los PDF: solo se reducen sus imágenes.", "Cette limite ne s’applique pas aux PDF : seules leurs images sont réduites.", "Questo limite non vale per i PDF: vengono ridotte solo le immagini contenute.", "Este limite não se aplica aos PDF: só as imagens são reduzidas.", "Ten limit nie dotyczy plików PDF: zmniejszane są tylko zawarte w nich obrazy.", "PDFにはこの上限は適用されず、中の画像だけが縮小されます。", "此限制不适用于 PDF：仅缩小其中的图片。"],
        "Reduce": ["Csökkentés", "Reduzieren", "Reducir", "Réduire", "Riduci", "Reduzir", "Zmniejsz", "縮小", "减小"],
        "compressed": ["tömörített", "komprimiert", "comprimido", "compressé", "compresso", "comprimido", "skompresowany", "圧縮", "已压缩"],
        "Converting": ["Konvertálás", "Konvertieren", "Convirtiendo", "Conversion", "Conversione", "A converter", "Konwertowanie", "変換中", "正在转换"],
        "Convert HEIC to JPG": ["HEIC konvertálása JPG-be", "HEIC in JPG konvertieren", "Convertir HEIC a JPG", "Convertir HEIC en JPG", "Converti HEIC in JPG", "Converter HEIC em JPG", "Konwertuj HEIC na JPG", "HEICをJPGに変換", "将 HEIC 转换为 JPG"],
        "Kept as HEIC: %d": ["HEIC maradt: %d", "Als HEIC behalten: %d", "Conservados como HEIC: %d", "Conservés en HEIC : %d", "Mantenuti in HEIC: %d", "Mantidos em HEIC: %d", "Pozostawione jako HEIC: %d", "HEICのまま: %d", "保留为 HEIC：%d"],
        "Reducing file size": ["Fájlméret csökkentése", "Dateigröße wird reduziert", "Reduciendo tamaño", "Réduction de la taille", "Riduzione dimensioni", "A reduzir o tamanho", "Zmniejszanie rozmiaru", "サイズを縮小中", "正在减小文件大小"],
        "Converted files: %d": ["Konvertált fájlok: %d", "Konvertierte Dateien: %d", "Archivos convertidos: %d", "Fichiers convertis : %d", "File convertiti: %d", "Ficheiros convertidos: %d", "Skonwertowane pliki: %d", "変換したファイル：%d", "已转换文件：%d"],
        "Reduced files: %d": ["Csökkentett fájlok: %d", "Reduzierte Dateien: %d", "Archivos reducidos: %d", "Fichiers réduits : %d", "File ridotti: %d", "Ficheiros reduzidos: %d", "Zmniejszone pliki: %d", "縮小したファイル：%d", "已减小文件：%d"],
        "no change needed: %d": ["nem kellett módosítani: %d", "keine Änderung nötig: %d", "sin cambios necesarios: %d", "aucun changement nécessaire : %d", "nessuna modifica necessaria: %d", "sem alterações necessárias: %d", "bez potrzeby zmian: %d", "変更不要：%d", "无需更改：%d"],
        "Cancelled": ["Megszakítva", "Abgebrochen", "Cancelado", "Annulé", "Annullato", "Cancelado", "Anulowano", "キャンセルしました", "已取消"],
        "Some files could not be processed:": ["Néhány fájlt nem sikerült feldolgozni:", "Einige Dateien konnten nicht verarbeitet werden:", "No se pudieron procesar algunos archivos:", "Certains fichiers n’ont pas pu être traités :", "Impossibile elaborare alcuni file:", "Não foi possível processar alguns ficheiros:", "Nie udało się przetworzyć niektórych plików:", "一部のファイルを処理できませんでした：", "部分文件无法处理："],
        "The file can’t be read.": ["A fájl nem olvasható.", "Die Datei kann nicht gelesen werden.", "No se puede leer el archivo.", "Le fichier est illisible.", "Impossibile leggere il file.", "Não é possível ler o ficheiro.", "Nie można odczytać pliku.", "ファイルを読み込めません。", "无法读取文件。"],
        "The file can’t be saved in this format.": ["A fájl nem menthető ebben a formátumban.", "Die Datei kann nicht in diesem Format gesichert werden.", "No se puede guardar el archivo en este formato.", "Impossible d’enregistrer le fichier dans ce format.", "Impossibile salvare il file in questo formato.", "Não é possível guardar o ficheiro neste formato.", "Nie można zapisać pliku w tym formacie.", "このフォーマットでは保存できません。", "无法以此格式保存文件。"],
        "The picture can’t be made that small.": ["A kép nem csökkenthető ekkorára.", "Das Bild lässt sich nicht so stark verkleinern.", "La imagen no se puede reducir tanto.", "L’image ne peut pas être réduite à ce point.", "L’immagine non può essere ridotta così tanto.", "Não é possível reduzir tanto a imagem.", "Obrazu nie można aż tak zmniejszyć.", "画像をそこまで小さくできません。", "图片无法减小到该大小。"],
        "This isn’t possible with password-protected PDFs.": ["Jelszóval védett PDF-fel ez nem lehetséges.", "Mit passwortgeschützten PDFs ist das nicht möglich.", "Esto no es posible con PDF protegidos con contraseña.", "Cette action est impossible avec des PDF protégés par mot de passe.", "Non è possibile con i PDF protetti da password.", "Isto não é possível com PDF protegidos por palavra-passe.", "Nie można tego zrobić z plikami PDF chronionymi hasłem.", "パスワード保護されたPDFでは実行できません。", "无法对受密码保护的 PDF 执行此操作。"],
    ]
}
