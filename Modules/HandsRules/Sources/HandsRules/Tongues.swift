import Foundation

/// The words of a language that belong to work on a computer. A sentence is for a computer when every word of it is known here,
/// one of them asks for something, and one of them is a thing that rooms do not have.
/// A star stands for an ending: "datei*" is also "dateien".
struct Tongue: Sendable {
    /// Forms that ask for something.
    private let verbs: Bank
    /// Things on a screen.
    private let things: Bank
    /// Pictures of the screen. Asking for one needs no other word.
    private let shots: Bank
    /// Things that rooms, books and televisions have too: only their look is work for a computer.
    private let rooms: Bank
    /// Rooms have windows as well, so "this window" counts and "the window" does not.
    private let windows: Bank, this: Bank
    /// How something looks, and the "it" that may look so.
    private let looks: Bank, it: Bank
    private let small: Bank
    /// Written without spaces, or with small words at the end of others.
    private let isJoined: Bool

    init(verbs: String, things: String, shots: String, rooms: String, windows: String = "", this: String, looks: String, it: String, small: String, isJoined: Bool = false) {
        self.verbs = Bank(verbs); self.things = Bank(things + " " + Self.everywhere); self.shots = Bank(shots + " screenshot screenshots"); self.rooms = Bank(rooms)
        self.windows = Bank(windows); self.this = Bank(this); self.looks = Bank(looks); self.it = Bank(it); self.small = Bank(small); self.isJoined = isJoined
    }

    /// - Parameter apps: words of the names of apps in the sentence.
    func asks(_ text: String, apps: Set<String>, isFinal: Bool) -> Bool {
        let raw = Self.plain(text), first = raw.map { $0.first?.isUppercase == true }
        var words = raw.map { $0.lowercased() }
        if isJoined {
            words = words.flatMap { cut($0, apps) ?? [$0] }
        } else if words.count > 2, first.last == true, !knows(words.last!, apps), things.has(words[words.count - 2]) {
            // "Den Ordner Rechnungen": the name of the thing.
            words.removeLast()
        }
        guard !words.isEmpty, words.allSatisfy({ knows($0, apps) }) else { return false }
        if words.contains(where: shots.has) { return true }
        guard words.contains(where: verbs.has) else { return false }
        if words.contains(where: { things.has($0) || apps.contains($0) }) { return true }
        if words.contains(where: looks.has), words.contains(where: { it.has($0) || rooms.has($0) }) { return true }
        return isFinal && words.contains(where: windows.has) && words.contains(where: this.has)
    }

    private func knows(_ w: String, _ apps: Set<String>) -> Bool {
        small.has(w) || verbs.has(w) || things.has(w) || shots.has(w) || rooms.has(w) || windows.has(w) || this.has(w) || looks.has(w) || it.has(w) || apps.contains(w) || w.allSatisfy(\.isNumber)
    }

    /// The known words that a word is made of, or nil when something is left over.
    private func cut(_ word: String, _ apps: Set<String>) -> [String]? {
        let c = Array(word)
        guard c.count <= 40 else { return nil }
        // From the end: the longest first word whose rest can be cut as well.
        var rest = [[String]?](repeating: nil, count: c.count + 1)
        rest[c.count] = []
        for i in c.indices.reversed() {
            for n in stride(from: min(12, c.count - i), to: 0, by: -1) {
                guard let tail = rest[i + n] else { continue }
                let head = String(c[i..<i + n])
                if knows(head, apps) { rest[i] = [head] + tail; break }
            }
        }
        return rest[0]
    }

    /// Words with one spelling: no accents, no vowel marks, "l'écran" and "打开Safari" as two words.
    static func plain(_ s: String) -> [String] {
        var out = String.UnicodeScalarView(), last: Unicode.Scalar = " "
        for u in s.decomposedStringWithCompatibilityMapping.unicodeScalars {
            if (u.isASCII && last.value >= 0x1100) || (last.isASCII && u.value >= 0x1100) { out.append(" ") }
            last = u
            switch u.value {
            // Accents, Arabic vowels, the dot below Hindi letters.
            case 0x300...0x36F, 0x640, 0x64B...0x65F, 0x670, 0x93C: continue
            case 0x27, 0x2018, 0x2019: out.append(" ")
            // Two Arabic letters that are often written as another.
            case 0x629: out.append("\u{647}")
            case 0x649: out.append("\u{64A}")
            default: if !u.properties.isDefaultIgnorableCodePoint { out.append(u) }
            }
        }
        return Text.words(String(out).precomposedStringWithCanonicalMapping)
    }

    private struct Bank: Sendable {
        private var whole: Set<String> = [], stems: [String] = []
        init(_ s: String) {
            for w in s.split(whereSeparator: \.isWhitespace) {
                let one = Tongue.plain(String(w)).joined().lowercased()
                if w.hasSuffix("*") { stems.append(one) } else { whole.insert(one) }
            }
        }
        func has(_ w: String) -> Bool { whole.contains(w) || stems.contains { w.utf8.starts(with: $0.utf8) && w.count <= $0.count + 4 } }
    }

    /// Words that many languages have taken over.
    private static let everywhere = "tab tabs file files folder email emails mail mails pdf app apps browser link links desktop download downloads wifi bluetooth slide slides"

    static let all = [
        // German
        Tongue(verbs: """
            öffne öffnen mach mache machen schließ schließe schließen lösch lösche löschen entferne entfernen kopier kopiere kopieren speicher speichere speichern sichere sichern sende senden schick schicke \
            verschieb verschiebe verschieben benenn benenne umbenennen erstell erstelle erstellen füg füge einfügen hinzufügen such suche suchen zeig zeige änder ändere ändern dreh drehe stell stelle setz setze \
            schalt schalte wechsle wechsel geh gehe schreib schreibe schreiben übersetz übersetze klick klicke wähl wähle auswählen markier markiere drucke drucken starte beende antworte vergrößer vergrößere \
            verkleiner verkleinere erhöh erhöhe verringer verringere sortier sortiere lade herunterladen scroll scrolle zoom zoome
            """, things: """
            datei* ordner* reiter registerkarte* seite seiten webseite* nachricht* notiz notizen lautstärke text texte schrift schriftart* schriftgröße zeile zeilen absatz absätze überschrift* titel spalte* tabelle* \
            folie* präsentation* dokument* programm* lesezeichen verlauf bildschirm einstellung* wlan helligkeit hintergrund* zelle* dunkelmodus kommentar* anhang ebene* timer
            """, shots: "bildschirmfoto* bildschirmaufnahme", rooms: "bild bilder foto fotos buchstaben liste video videos", windows: "fenster", this: "dieses diesen diese dieser dies",
            looks: "größer kleiner breiter schmaler dicker dünner heller dunkler lauter leiser fett kursiv unterstrichen rot rote roten blau blaue grün grüne gelb gelbe orange lila schwarz weiß grau rosa braun",
            it: "es das alles", small: """
            der die das den dem des ein eine einen einem einer und dann oder zu in im ins am an auf aus von vom mit nach bei für als unter über neben zwischen nächste* vorherige* letzte* erste* zweite* dritte* oben unten \
            links rechts mitte anfang ende vor zurück wieder nochmal noch mal mehr weniger etwas bisschen bitte neu neue neuen neues alle ganz ganze ganzen hier jetzt um zwei drei vier fünf sechs sieben acht neun zehn \
            prozent hoch runter e sie
            """),
        // French
        Tongue(verbs: """
            ouvre ouvrez ouvrir ferme fermez fermer supprime supprimez supprimer efface effacez effacer copie copiez copier colle collez coller enregistre enregistrez enregistrer sauvegarde sauvegardez envoie envoyez \
            envoyer déplace déplacez déplacer renomme renommez renommer crée créez créer ajoute ajoutez ajouter insère insérez insérer cherche cherchez chercher recherche lance lancez mets mettez mettre affiche affichez \
            afficher change changez changer monte montez baisse baissez augmente augmentez diminue diminuez agrandis agrandissez agrandir réduis réduisez réduire fais faites va allez retourne écris écrivez traduis \
            traduisez clique cliquez sélectionne sélectionnez imprime imprimez télécharge téléchargez active activez désactive désactivez réponds répondez passe passez souligne surligne partage trie rends
            """, things: """
            fichier* dossier* onglet* page pages courriel* message messages texte textes titre titres ligne lignes paragraphe* police polices caractère* diapo diapos diapositive* présentation* document documents appli \
            applis application* navigateur* lien liens favoris historique écran téléchargement* réglage* paramètre* luminosité volume fond cellule* colonne* commentaire* jointe notification* corps
            """, shots: "capture captures", rooms: "image images photo photos lettres liste vidéo vidéos", windows: "fenêtre fenêtres", this: "ce cette cet ces",
            looks: "grand grande grands petit petite petits gros grosse large gras italique souligné rouge bleu bleue vert verte jaune orange violet noir noire blanc blanche gris rose", it: "le la ça cela tout",
            small: """
            le la les l un une des du de d au aux à en et puis ou dans sur sous avec pour par tous toute toutes plus moins peu encore nouveau nouvelle nouvel nouveaux dernier dernière derniers dernières précédent \
            précédente suivant suivante prochain prochaine premier première deuxième troisième haut bas gauche droite milieu début fin ici maintenant s il te vous plaît deux trois quatre cinq six sept huit neuf dix \
            cent mode sombre plein arrière plan pièce prends prenez e
            """),
        // Spanish
        Tongue(verbs: """
            abre abra abrir cierra cierre cerrar borra borre borrar elimina elimine eliminar copia copie copiar pega pegue pegar guarda guarde guardar envía envíe enviar manda mande mandar mueve mueva mover renombra \
            renombrar crea crear añade añada añadir agrega agregue agregar inserta insertar busca busque buscar pon ponga poner haz haga hacer cambia cambie cambiar sube suba subir baja baje bajar aumenta aumente \
            aumentar reduce reduzca reducir agranda agrande agrandar muestra muestre mostrar escribe escriba escribir traduce traduzca traducir imprime imprima imprimir selecciona seleccione seleccionar activa activar \
            desactiva desactivar responde ve vuelve descarga descargue descargar comparte ordena subraya hazlo hazla ponlo ponla
            """, things: """
            archivo* fichero* carpeta* pestaña* página páginas correo correos mensaje mensajes nota notas texto textos título títulos línea líneas párrafo* fuente fuentes tamaño columna* fila filas celda* diapositiva* \
            presentación* documento documentos aplicación aplicaciones navegador* enlace* marcador* historial pantalla descargas ajustes configuración brillo volumen fondo comentario* adjunto* notificacion*
            """, shots: "captura capturas pantallazo", rooms: "imagen imágenes foto fotos letra letras lista video videos", windows: "ventana ventanas", this: "esta este estas estos",
            looks: "grande grandes pequeño pequeña pequeñas pequeños ancho ancha negrita cursiva subrayado rojo roja azul verde amarillo amarilla naranja morado negro negra blanco blanca gris rosa",
            it: "lo esto eso todo hazlo hazla ponlo ponla", small: """
            el la los las un una unos unas de del al a en y luego o con para por sobre bajo entre toda todos todas más menos poco otra otro vez nuevo nueva nuevos nuevas último última últimos últimas primero primera \
            primeras primeros segundo segunda tercera tercer siguiente anterior próximo próxima arriba abajo izquierda derecha centro medio principio final fin aquí ahora favor dos tres cuatro cinco seis siete ocho \
            nueve diez ciento modo oscuro completa toma saca e
            """),
        // Portuguese
        Tongue(verbs: """
            abre abra abrir fecha feche fechar apaga apague apagar exclui exclua excluir deleta delete deletar remove remova remover copia copie copiar cola cole colar salva salve salvar guarda guarde guardar envia envie \
            enviar manda mande mandar move mova renomeia renomeie renomear cria crie criar adiciona adicione adicionar insere insira procura procure pesquisa pesquise busca busque põe ponha coloca coloque faz faça \
            fazer muda mude mudar troca troque altera altere aumenta aumente aumentar diminui diminua diminuir abaixa abaixe baixa baixe baixar mostra mostre escreve escreva traduz traduza traduzir imprime imprima \
            imprimir seleciona selecione selecionar ativa ative ativar desativa desative responde vai volta volte centraliza compartilha deixa deixe
            """, things: """
            arquivo* ficheiro* pasta pastas aba abas guia guias separador* página páginas mensagem mensagens nota notas texto textos título títulos linha linhas parágrafo* fonte fontes tamanho coluna* célula* apresentação \
            documento documentos aplicativo* aplicação navegador* favorito* histórico tela ecrã configuração configurações definições brilho volume fundo comentário* anexo* notificaç*
            """, shots: "captura capturas print", rooms: "imagem imagens foto fotos letra letras lista vídeo vídeos", windows: "janela janelas", this: "esta este essa esse estas estes",
            looks: "maior maiores menor menores grande pequeno pequena negrito itálico sublinhado vermelho vermelha azul verde amarelo amarela laranja roxo preto preta branco branca cinza rosa",
            it: "isso isto tudo", small: """
            o a os as um uma uns umas de do da dos das no na nos nas ao à em e depois ou com para pra por sobre entre todo toda todos todas mais menos pouco outra outro vez novo nova novos novas último última últimas \
            últimos primeira primeiro segunda segundo terceira próximo próxima anterior cima baixo esquerda direita meio centro início fim aqui agora favor dois duas três quatro cinco seis sete oito nove dez cento \
            modo escuro tira
            """),
        // Italian
        Tongue(verbs: """
            apri apra aprire aprite chiudi chiuda chiudere cancella cancellare elimina eliminare copia copiare incolla incollare salva salvare invia inviare manda mandare sposta spostare rinomina rinominare crea creare \
            aggiungi aggiungere inserisci inserire cerca cercare metti mettere fai fare cambia cambiare alza alzare abbassa abbassare aumenta aumentare diminuisci riduci ingrandisci ingrandire rimpicciolisci mostra \
            mostrare scrivi scrivere traduci tradurre stampa stampare seleziona selezionare attiva attivare disattiva disattivare rispondi vai torna scarica scaricare condividi ordina sottolinea rendi rendilo rendila \
            fallo falla mettilo
            """, things: """
            cartella cartelle scheda schede pagina pagine messaggio messaggi nota note testo testi titolo titoli riga righe paragrafo* font carattere caratteri dimensione colonna colonne cella celle diapositiva* \
            presentazione documento documenti applicazione applicazioni segnalibro* cronologia schermo impostazioni luminosità volume sfondo commento commenti allegato allegati notifiche
            """, shots: "schermata cattura", rooms: "immagine immagini foto lettere lista elenco video", windows: "finestra finestre", this: "questa questo queste questi",
            looks: "grande grandi piccolo piccola piccole grosso grassetto corsivo sottolineato rosso rossa blu verde giallo gialla arancione viola nero nera bianco bianca grigio rosa",
            it: "questo tutto rendilo rendila fallo falla mettilo", small: """
            il lo la i gli le l un uno una di del della dello dell dei delle degli d al alla in nel nella nell con per su sul sulla sotto tra e poi o tutta tutti tutte più meno po ancora nuovo nuova nuovi nuove ultimo \
            ultima ultime ultimi primo prima prime secondo seconda terza prossimo prossima precedente successivo successiva alto basso sinistra destra centro inizio fine qui qua ora adesso favore due tre quattro cinque \
            sei sette otto nove dieci cento modalità scura intero a
            """),
        // Dutch
        Tongue(verbs: """
            open sluit maak verwijder wis kopieer plak bewaar sla stuur verstuur verzend verplaats hernoem voeg zoek zet toon verander wijzig verhoog verlaag vergroot verkleind verklein typ schrijf vertaal print \
            selecteer kies ga schakel beantwoord deel sorteer onderstreep start scroll
            """, things: """
            bestand* map mappen tabblad* pagina bericht* notitie* tekst teksten titel* regel regels alinea* lettertype* lettergrootte kolom kolommen rij rijen cel cellen dia presentatie document* bladwijzer* geschiedenis \
            scherm bureaublad instelling* helderheid volume achtergrond opmerking* bijlage* venster* melding*
            """, shots: "schermafbeelding* schermopname", rooms: "afbeelding* foto letters lijst plaatje video", this: "dit deze",
            looks: "groter kleiner breder smaller dikker dunner donkerder lichter harder zachter vet cursief rood rode blauw blauwe groen groene geel gele oranje paars zwart zwarte wit witte grijs roze", it: "het dit dat alles",
            small: """
            de het een en dan of in op uit aan van voor naar met bij onder boven tussen tot als alle hele meer minder beetje wat nog eens keer opnieuw nieuw nieuwe laatste eerste tweede derde volgende vorige onderaan \
            bovenaan links rechts midden begin einde hier nu alsjeblieft graag twee drie vier vijf zes zeven acht negen tien procent donkere modus volledig toe om omhoog omlaag terug dit deze e s
            """),
        // Russian
        Tongue(verbs: """
            открой откройте открыть закрой закройте закрыть удали удалите удалить сотри скопируй скопируйте копируй скопировать вставь вставьте вставить сохрани сохраните сохранить отправь отправьте отправить перемести \
            переместить перенеси переименуй переименовать создай создайте создать добавь добавьте добавить найди найдите найти поищи поставь сделай сделайте сделать измени изменить поменяй смени увеличь увеличьте \
            увеличить уменьши уменьшить прибавь убавь покажи показать включи включите включить выключи выключите выключить напиши напишите переведи перевести распечатай выдели выделить выбери перейди вернись скачай \
            скачать загрузи ответь запусти запустить нажми прокрути убери
            """, things: """
            файл* папк* вкладк* страниц* письм* сообщени* заметк* текст* заголов* строк* абзац* шрифт* размер* столб* ячейк* слайд* презентаци* документ* приложени* браузер* ссылк* закладк* экран* загрузк* настройк* вайфай \
            блютуз яркост* громкост* фон коммент* вложени* почту курсор* уведомлени*
            """, shots: "скриншот* снимок", rooms: "картинк* фото* изображени* букв* список видео", windows: "окно окна", this: "это эту этот эти",
            looks: "больше меньше крупнее мельче шире жирным жирный курсивом красным красный красную синим синий синюю зеленым зеленый желтым желтый черным черный белым белый серым ярче темнее громче тише",
            it: "его ее это все их", small: """
            в во на с со из к ко по под над между и потом или для от до всю весь всех новый новую новое новые последний последнюю последнее последние первый первую первое второй вторую третий следующий следующую следующее \
            предыдущий предыдущую вверх вниз влево вправо слева справа середину начало конец начале конце назад вперед еще раз опять немного чуть один одну два две три четыре пять шесть семь восемь девять десять \
            процентов пожалуйста сейчас здесь сюда темный темную режим тему полный
            """),
        // Turkish
        Tongue(verbs: """
            aç açın kapat kapatın sil silin kopyala kopyalayın yapıştır kaydet kaydedin gönder gönderin taşı taşıyın oluştur oluşturun ekle ekleyin ara bul yap yapın değiştir değiştirin büyüt büyütün küçült küçültün artır \
            arttır azalt yükselt düşür kıs göster gösterin yaz yazın çevir yazdır seç seçin git dön indir yükle yanıtla başlat kaydır
            """, things: """
            dosya* klasör* sekme* sayfa* posta* mesaj* notu notlar* metin* metn* yazı* başlı* satır* paragraf* boyut* sütun* hücre* slayt* sunu* belge* uygulama* tarayıcı* bağlantı* geçmiş* ekran* masaüstü* ayar* parlaklı* \
            sesi arka plan* yorum* bildirim* font* link* video*
            """, shots: "görüntü*", rooms: "resim* resmi fotoğraf* harf* liste*", windows: "pencere*", this: "bu şu", looks: "büyük küçük kalın ince italik kırmızı mavi yeşil sarı turuncu mor siyah beyaz gri pembe",
            it: "bunu onu hepsini şunu", small: """
            bir ve sonra veya için ile daha biraz çok tüm bütün yeni son ilk ikinci üçüncü sonraki önceki yukarı aşağı sola sağa ortaya üst alt sonuna başına geri ileri tekrar lütfen şimdi buraya iki üç dört beş altı yedi \
            sekiz dokuz on yüzde karanlık mod modu modunu tam al alın et edin e
            """),
        // Hindi
        Tongue(verbs: """
            खोलो खोलिए खोल खोलें करो करिए करें कीजिए कर हटाओ हटा हटाएं मिटाओ मिटा सहेजो भेजो भेजें भेज बनाओ बनाएं बना जोड़ो जोड़ें ढूंढो खोजो बढ़ाओ बढ़ा बढ़ाएं घटाओ घटा घटाएं बदलो बदल बदलें दिखाओ दिखाएं चलाओ लिखो लिखें चुनो डालो लगाओ
            """, things: """
            फाइल* फोल्डर* टैब* पेज* ईमेल* मेल* मैसेज* संदेश* नोट* टेक्स्ट* फॉन्ट* फोंट* लाइन* पंक्ति* पैराग्राफ* टाइटल* शीर्षक* कॉलम* स्लाइड* प्रेजेंटेशन* डॉक्यूमेंट* दस्तावेज* पीडीएफ ऐप* एप* ब्राउजर* लिंक* बुकमार्क* \
            हिस्ट्री स्क्रीन* डेस्कटॉप* डाउनलोड्स सेटिंग* वाईफाई ब्लूटूथ ब्राइटनेस वॉल्यूम* वॉल्युम* बैकग्राउंड* कमेंट* अटैचमेंट* विंडो*
            """, shots: "स्क्रीनशॉट*", rooms: "फोटो* तस्वीर* चित्र* अक्षर* लिस्ट* वीडियो*", this: "यह ये इस", looks: "बड़ा बड़ी बड़े छोटा छोटी छोटे मोटा पतला बोल्ड लाल नीला नीली हरा हरी पीला पीली काला काली सफेद नारंगी गुलाबी",
            it: "इसको इसे उसको उसे ये यह सब सबको", small: """
            को का की के में पर से और फिर या एक दो तीन चार पांच छह सात आठ नौ दस नया नई नए आखिरी अगला अगली पिछला पिछली पहला पहली दूसरा दूसरी तीसरा ऊपर नीचे बाएं दाएं बीच वापस थोड़ा थोड़ी बहुत ज्यादा कम अभी यहां प्लीज कृपया सारे सारी सभी \
            पूरा पूरी बंद दें दीजिए लो लें ले लीजिए जरा उस डार्क मोड डिलीट कॉपी पेस्ट सेव ओपन क्लोज सेलेक्ट सिलेक्ट प्रिंट डाउनलोड अपलोड सर्च टाइप शेयर चालू ऑन ऑफ
            """),
        // Hindi in Latin letters
        Tongue(verbs: """
            kholo kholiye khol karo kariye karein kijiye kar hatao hata mitao mita bhejo bhej banao bana jodo dhundo dhoondo khojo badhao badha ghatao ghata badlo badal dikhao chalao likho daalo dalo lagao chuno
            """, things: """
            page message messages note notes text font line title column row cell presentation document documents bookmark history screen settings brightness volume background comment attachment window windows dark
            """, shots: "", rooms: "photo photos picture list video videos", this: "ye yeh is iss", looks: "bada badi bade chota choti chote chhota chhoti chhote mota patla laal lal neela nila neeli hara peela pila kaala kala safed bold",
            it: "isko ise usko ye yeh sab sabko", small: """
            ko ka ki ke mein mai par pe se aur phir fir ya ek do teen char paanch panch chhe saat aath nau das naya nayi naye aakhri akhri agla agli pichla pichli pehla pehli dusra dusri doosra upar neeche niche beech \
            wapas vapas thoda thodi bahut zyada jyada kam abhi yahan please zara jara saare sare saari sari sabhi poora poori band de dijiye lo le lijiye iss us delete copy paste save open close select print upload \
            search type share rename move on off mode new
            """),
        // Indonesian
        Tongue(verbs: """
            buka tutup hapus salin tempel tempelkan simpan kirim kirimkan pindahkan ganti ubah buat buatkan tambah tambahkan cari carikan taruh perbesar besarkan perkecil kecilkan naikkan turunkan tampilkan tunjukkan ketik \
            tulis terjemahkan cetak pilih unduh unggah jalankan nyalakan matikan aktifkan nonaktifkan balas bagikan geser gulir
            """, things: """
            file* berkas* folder* tab* halaman* email* pesan* catatan* teks* tulisan* judul* baris* paragraf* font* ukuran* kolom* slide* presentasi* dokumen* aplikasi* browser* peramban* tautan* link* riwayat* layar* unduhan* \
            pengaturan* setelan* kecerahan* volume* latar* komentar* lampiran* notifikasi*
            """, shots: "tangkapan", rooms: "gambar* foto* huruf* daftar* video*", windows: "jendela", this: "ini", looks: "besar kecil lebar tebal miring merah biru hijau kuning oranye ungu hitam putih",
            it: "ini itu semuanya", small: """
            yang ke di dari dan lalu atau untuk dengan pada lebih sedikit lagi satu baru terakhir pertama kedua ketiga berikutnya selanjutnya sebelumnya atas bawah kiri kanan tengah awal akhir kembali sekarang sini tolong \
            semua seluruh dua tiga empat lima enam tujuh delapan sembilan sepuluh persen mode gelap penuh ambil jadi menjadi dong belakang
            """),
        // Japanese
        Tongue(verbs: """
            開いて 開く 開け 閉じて 閉じる 削除して 消して 消す コピーして 貼り付けて ペーストして 保存して 送って 送信して 移動して 移動させて 作って 作成して 追加して 挿入して 探して 検索して して する 変えて 変更して 上げて 下げて 表示して 再生して 書いて 入力して \
            翻訳して 印刷して 選択して 選んで ダウンロードして 戻って 進んで 拡大して 縮小して スクロールして クリックして
            """, things: """
            ファイル フォルダ フォルダー タブ ページ メール メッセージ メモ テキスト タイトル 見出し 行 段落 フォント サイズ 列 セル スライド プレゼン ドキュメント 文書 アプリ ブラウザ ブラウザー リンク ブックマーク 履歴 画面 デスクトップ ダウンロード 設定 \
            ブルートゥース 明るさ 音量 ボリューム 背景 コメント 添付ファイル ウィンドウ ウインドウ 通知
            """, shots: "スクリーンショット スクショ", rooms: "写真 画像 絵 リスト 動画 文字 字", this: "この", looks: "大きく 小さく 太く 細く 太字に 赤く 赤 青く 青 緑 黄色 黒く 黒 白く 白 灰色 オレンジ 明るく 暗く",
            it: "これ それ 全部", small: """
            を に で の と は が も へ から まで その 新しい 新規 最後 最初 次 前 上 下 左 右 真ん中 一番 もう 一 二 三 四 五 つ 番目 もっと 少し ちょっと すべて 全て 今 ここ ください 下さい くれ ね よ お願い お願いします ダーク モード 撮って 撮る 取って 一度 色
            """, isJoined: true),
        // Chinese
        Tongue(verbs: """
            打开 打開 关闭 關閉 关掉 删除 刪除 删掉 复制 複製 粘贴 貼上 保存 儲存 发送 發送 移动 移動 移到 重命名 新建 新增 创建 建立 添加 插入 搜索 搜尋 查找 放大 缩小 縮小 变 變 改成 改 换成 換成 调高 調高 调低 調低 调大 調大 调小 調小 调到 设为 设成 显示 顯示 \
            播放 暂停 输入 翻译 翻譯 打印 列印 选择 選擇 选中 全选 下载 下載 上传 回复 回覆 返回 滚动 加粗 切换 切换到 最大化 最小化
            """, things: """
            文件 文件夹 檔案 資料夾 标签页 標籤頁 标签 分頁 网页 網頁 页面 頁面 邮件 郵件 消息 訊息 笔记 筆記 备忘录 備忘錄 文本 字体 字體 字号 字號 标题 標題 行 段落 单元格 幻灯片 投影片 演示文稿 文档 文檔 应用 應用 应用程序 程序 软件 軟體 浏览器 瀏覽器 链接 連結 书签 \
            書籤 历史记录 屏幕 螢幕 桌面 设置 設定 蓝牙 藍牙 亮度 音量 背景 评论 附件 窗口 視窗 光标 通知
            """, shots: "截图 截圖 截屏 截个屏 截个图 截張圖 截张图 屏幕截图", rooms: "图片 圖片 照片 图 圖 字 文字 列表 视频 影片 图像", this: "这个 這個 这 這",
            looks: "大 小 大一点 大一點 小一点 小一點 放大 缩小 縮小 粗 粗体 加粗 斜体 红 红色 紅色 蓝色 藍色 绿色 綠色 黄色 黃色 橙色 紫色 黑色 白色 灰色 亮 暗", it: "它 这个 這個 那个 那個 全部", small: """
            把 将 將 的 了 一个 一個 个 個 一下 一点 一點 点 點 一 两 兩 二 三 四 五 新 最后 最後 第 下一 上一 下 上 左 右 左边 右边 中间 开头 结尾 到 在 里 裡 里面 上面 下面 那 所有 全 再 一次 请 請 帮我 幫我 给我 給我 吧 现在 現在 这里 這裡 并 和 然后 深色 模式 为 成
            """, isJoined: true),
        // Korean
        Tongue(verbs: """
            열어 열기 닫아 닫기 삭제해 삭제 지워 지우기 복사해 복사 붙여넣어 붙여넣기 저장해 저장 보내 전송해 옮겨 이동해 이동 만들어 생성해 추가해 추가 넣어 찾아 검색해 검색 해 바꿔 변경해 변경 올려 내려 높여 낮춰 키워 줄여 보여 재생해 써 입력해 번역해 번역 인쇄해 \
            인쇄 선택해 선택 다운로드해 확대해 확대 축소해 축소 스크롤해 스크롤 클릭해 켜 꺼
            """, things: """
            파일 폴더 탭 페이지 메일 이메일 메시지 메모 텍스트 제목 줄 문단 글꼴 폰트 크기 셀 슬라이드 문서 앱 브라우저 링크 북마크 기록 화면 바탕화면 다운로드 설정 와이파이 블루투스 밝기 볼륨 음량 배경 댓글 첨부파일 알림
            """, shots: "스크린샷 캡처 캡쳐", rooms: "사진 그림 이미지 글자 글씨 목록 영상 동영상", windows: "창", this: "이", looks: "크게 작게 굵게 빨갛게 파랗게 빨간색 파란색 초록색 노란색 검은색 하얀색 흰색 회색 밝게 어둡게",
            it: "이거 그거 이것 그것 다 전부 모두", small: """
            을 를 이 가 은 는 에 에서 로 으로 의 도 만 좀 줘 줘요 주세요 줄래 요 새 새로운 마지막 첫 번째 두 세 다음 이전 위 위로 아래 아래로 왼쪽 오른쪽 가운데 처음 끝 다시 한번 한 번 더 조금 지금 여기 모든 전체 다크 모드 하나 둘 셋 그리고 찍어 e
            """, isJoined: true),
        // Arabic
        Tongue(verbs: """
            افتح افتحي أغلق اغلق أغلقي احذف احذفي امسح انسخ انسخي الصق احفظ احفظي أرسل ارسل أرسلي ابعت انقل أنشئ انشئ اعمل أضف اضف أضيفي ابحث اجعل خلي غير كبر صغر ارفع اخفض زد قلل اعرض شغل اكتب اكتبي ترجم اطبع حدد \
            اختر حمل نزل ارجع مرر اجعله اجعلها كبره كبرها
            """, things: """
            ملف ملفات الملف الملفات مجلد المجلد المجلدات تبويب التبويب صفحة الصفحة البريد بريد ايميل الايميل رسالة الرسالة الرسائل ملاحظة الملاحظة الملاحظات نص النص الخط خط العنوان عنوان سطر السطر الفقرة فقرة عمود العمود \
            شريحة الشريحة مستند المستند المستندات تطبيق التطبيق المتصفح الرابط رابط السجل الشاشة شاشة التنزيلات الاعدادات الإعدادات البلوتوث الواي السطوع الخلفية خلفية تعليق التعليق المرفق المرفقات حجم الاشعارات
            """, shots: "لقطة", rooms: "صورة الصورة الصور الحروف القائمة الفيديو فيديو", windows: "نافذة النافذة النوافذ", this: "هذا هذه",
            looks: "أكبر أصغر كبير صغير عريض غامق مائل أحمر احمر أزرق ازرق أخضر أصفر برتقالي بنفسجي أسود أبيض رمادي وردي باللون الأحمر الأزرق", it: "هذا هذه الكل اجعله اجعلها كبره كبرها", small: """
            في من إلى الى على عن مع و ثم أو كل جديد جديدة الجديد الجديدة الأخير الأخيرة اخر آخر أول الأول الأولى الثاني الثانية الثالث التالي التالية السابق السابقة فوق تحت أسفل أعلى يمين يسار وسط بداية نهاية هنا الآن \
            مرة أخرى قليلا أكثر أقل واحد اثنين ثلاثة أربعة خمسة فضلك لو سمحت الوضع الداكن كاملة علامة فاي للشاشة خذ لون
            """),
    ]
}
