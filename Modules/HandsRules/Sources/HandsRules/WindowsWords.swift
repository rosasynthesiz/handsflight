import Foundation

/// What Windows and its own programs write on their buttons, in the languages that people use them in most.
/// Where a word also means something harmless ("Kapat" closes and turns off), the careful reading counts.
enum WindowsWords {
    private static func list(_ s: String) -> [String] { s.split(separator: ",").map { plain(String($0)) }.filter { !$0.isEmpty } }
    static func plain(_ label: String) -> String { Text.words(Text.clean(label)).joined(separator: " ") }

    /// A whole word or phrase of the label. Chinese, Japanese, Korean and Thai do not put a space around each word, so there every part counts.
    private static func says(_ label: String, _ phrases: [String]) -> Bool {
        let name = " " + plain(label) + " "
        return phrases.contains { p in
            let u = p.unicodeScalars.first!.value
            return Text.holds(name, (0x0E00...0x0E7F).contains(u) || (0x3040...0x30FF).contains(u) || (0x4E00...0x9FFF).contains(u) || (0xAC00...0xD7AF).contains(u) ? p : " " + p + " ")
        }
    }

    // MARK: what changes nothing

    private static let leaving = Set(list("""
        cancel,no,close,back,help,abbrechen,annuler,cancelar,annulla,annuleren,отмена,скасувати,anuluj,iptal,إلغاء,إلغاء الأمر,रद्द करें,取消,キャンセル,취소,batal,hủy,hủy bỏ,ยกเลิก,ரத்து செய்,ரத்துசெய்,avbryt,annuller,peruuta,storno,zrušit,zrušiť,mégse,anulare,άκυρο,ביטול,\
        nein,non,não,nee,нет,ні,nie,hayır,لا,नहीं,否,いいえ,아니요,아니오,tidak,không,ไม่ใช่,இல்லை,nej,nei,ei,ne,nem,nu,όχι,לא,\
        schließen,fermer,cerrar,fechar,chiudi,sluiten,закрыть,закрити,閉じる,닫기,tutup,đóng,மூடு,stäng,luk,lukk,sulje,zavřít,zavrieť,bezárás,închidere,κλείσιμο,סגור,\
        zurück,précédent,retour,atrás,volver,voltar,indietro,terug,назад,wstecz,geri,رجوع,السابق,वापस,पीछे,返回,戻る,뒤로,kembali,quay lại,กลับ,பின்,பின்செல்,tillbaka,tilbage,tilbake,takaisin,zpět,späť,vissza,înapoi,πίσω,הקודם,חזרה,\
        hilfe,aide,ayuda,ajuda,guida,справка,довідка,pomoc,yardım,تعليمات,मदद,सहायता,帮助,說明,ヘルプ,도움말,bantuan,trợ giúp,วิธีใช้,உதவி,hjälp,hjælp,hjelp,ohje,nápověda,súgó,ajutor,βοήθεια,עזרה
        """))
    static func leaves(_ label: String) -> Bool { leaving.contains(plain(label)) }

    private static let yes = Set(list("yes,ja,oui,sí,si,sim,sì,да,так,tak,evet,نعم,हाँ,हां,是,はい,예,네,ya,có,ใช่,ஆம்,jo,kyllä,ano,áno,igen,da,ναι,כן"))
    /// "Yes" and "Yes to all".
    static func agrees(_ label: String) -> Bool { let w = Text.words(Text.clean(label)); return w.count <= 4 && w.first.map(yes.contains) == true }

    private static let frame = Set(list("""
        minimize,minimise,maximize,maximise,restore,minimieren,maximieren,réduire,agrandir,minimizar,maximizar,riduci a icona,ingrandisci,minimaliseren,maximaliseren,свернуть,развернуть,最小化,最大化,최소화,최대화,minimera,maximera,minimer,maksimer,\
        open navigation,close navigation,navigation öffnen,navigation schließen,ouvrir la navigation,fermer la navigation,abrir navegación,cerrar navegación,abrir navegação,fechar navegação,apri navigazione,chiudi navigazione,ナビゲーションを開く,ナビゲーションを閉じる,\
        show more settings,show all settings,show more,show less,get help,mehr anzeigen,weniger anzeigen,hilfe anfordern
        """))
    /// Also the buttons of the window itself and of its list of pages.
    static func isFrame(_ label: String) -> Bool { leaves(label) || frame.contains(plain(label)) }

    /// What a folder window shows, as tick boxes.
    private static let looks = Set(list("item check boxes,item checkboxes,file name extensions,hidden items,select all,compact view,navigation pane,details pane,preview pane,elementkontrollkästchen,dateinamenerweiterungen,ausgeblendete elemente"))
    static func isLook(_ label: String) -> Bool { looks.contains(plain(label)) }

    // MARK: programs and files

    private static let mounts = Set(list("mount,bereitstellen,monter,montar,monta,koppelen,подключить,підключити,zainstaluj obraz,bağla,装载,裝載,マウント,탑재,montera,tilslut,monter,liitä,připojit,csatlakoztatás,montare"))
    /// "Open", "Open with": the menu of the Explorer does not tell which file it is about.
    static func opens(_ label: String) -> Bool {
        let w = Text.words(Text.clean(label))
        return mounts.contains(w.joined(separator: " ")) || ((1...2).contains(w.count) && (Page.picksFile(w[0]) || Page.picksFile(w[w.count - 1]))) || (w.count <= 3 && says(label, ["開く", "打开", "開啟", "열기"].map(plain)))
    }

    private static let admins = list("administrator,administrators,administrateur,administrador,amministratore,beheerder,администратор,администратора,адміністратор,адміністратора,yönetici,مسؤول,كمسؤول,المسؤول,व्यवस्थापक,管理员,管理員,管理者,관리자,quản trị viên,quản trị,ผู้ดูแลระบบ,நிர்வாகி,நிர்வாகியாக,administratör,järjestelmänvalvoja,správce,správca,rendszergazda,rendszergazdaként,διαχειριστής,διαχειριστή,מנהל,כמנהל")
    static func namesAdministrator(_ label: String) -> Bool { says(label, admins) }

    /// Shut down and restart in the Start menu, and what ends a program from the taskbar.
    private static let powers = Set(list("""
        shut down,restart,sign out,update and restart,update and shut down,end task,herunterfahren,neu starten,aktualisieren und neu starten,aktualisieren und herunterfahren,task beenden,arrêter,redémarrer,mettre à jour et redémarrer,mettre à jour et arrêter,fin de tâche,apagar,reiniciar,actualizar y reiniciar,actualizar y apagar,finalizar tarea,\
        desligar,encerrar,atualizar e reiniciar,atualizar e desligar,finalizar tarefa,arresta il sistema,arresta,riavvia il sistema,riavvia,termina attività,afsluiten,opnieuw opstarten,taak beëindigen,завершение работы,выключение,выключить,перезагрузка,перезагрузить,снять задачу,завершити роботу,перезавантажити,zamknij,uruchom ponownie,zakończ zadanie,\
        kapat,bilgisayarı kapat,yeniden başlat,görevi sonlandır,إيقاف التشغيل,إعادة التشغيل,إنهاء المهمة,शट डाउन करें,शट डाउन,पुनः प्रारंभ करें,पुनरारंभ करें,रीस्टार्ट करें,关机,重启,更新并重启,更新并关机,结束任务,關機,重新啟動,結束工作,シャットダウン,再起動,更新して再起動,更新してシャットダウン,タスクの終了,タスクを終了する,시스템 종료,다시 시작,작업 끝내기,\
        matikan,hidupkan ulang,mulai ulang,tắt máy,tắt,khởi động lại,ปิดเครื่อง,เริ่มระบบใหม่,เริ่มการทำงานใหม่,பணிநிறுத்தம்,மறுதொடக்கம்,மறுதொடக்கம் செய்,stäng av,starta om,avsluta aktivitet,luk computeren,luk,genstart,slå av,avslutt,start på nytt,sammuta,käynnistä uudelleen,vypnout,restartovat,vypnúť,reštartovať,leállítás,újraindítás,închidere,repornire,τερματισμός λειτουργίας,επανεκκίνηση,כיבוי,הפעלה מחדש
        """))
    static func isPower(_ label: String) -> Bool { powers.contains(plain(label)) }
    /// "Restart now", "Jetzt neu starten": the messages of Windows after an update.
    static func mentionsPower(_ label: String) -> Bool { says(label, Array(powers)) }

    private static let removers = list("uninstall,uninstaller,deinstallieren,désinstaller,desinstalar,disinstalla,odinstaluj,удалить,卸载,解除安裝,アンインストール,제거")
    static func uninstalls(_ name: String) -> Bool { says(name, removers) }

    /// "ごみ箱" and the other names of the Recycle Bin that no Mac uses.
    static let bins = list("papelera de reciclaje,ごみ箱,geri dönüşüm kutusu,lomtár,coș de reciclare,κάδος ανακύκλωσης,ถังรีไซเคิล,سلة المحذوفات,סל המיחזור,रीसायकल बिन,रीसाइकिल बिन,資源回收筒,kôš,மறுசுழற்சித் தொட்டி,மறுசுழற்சி தொட்டி,keranjang sampah,recycle bin")

    // MARK: Windows itself

    /// Settings, when Windows tells only the program that draws the frame around it.
    private static let settingsTitles = Set(list("settings,einstellungen,paramètres,configuración,configurações,definições,impostazioni,instellingen,параметры,параметри,налаштування,ustawienia,ayarlar,الإعدادات,إعدادات,सेटिंग,सेटिंग्स,设置,設定,설정,pengaturan,setelan,tetapan,cài đặt,การตั้งค่า,அமைப்புகள்,inställningar,indstillinger,innstillinger,asetukset,nastavení,nastavenia,gépház,setări,ρυθμίσεις,הגדרות"))
    static func isSettings(_ title: String) -> Bool { settingsTitles.contains(plain(title)) }

    /// The passwords that Windows keeps. It is a page of the Control Panel, so only its title tells it from a folder.
    static let vaults = ["credential manager", "windows credentials", "web credentials", "anmeldeinformationsverwaltung", "gestionnaire d'identification", "administrador de credenciales", "gerenciador de credenciais", "gestor de credenciais", "gestione credenziali", "referentiebeheer", "диспетчер учетных данных", "диспетчер облікових даних",
                         "menedżer poświadczeń", "kimlik bilgisi yöneticisi", "مدير بيانات الاعتماد", "क्रेडेंशियल प्रबंधक", "凭据管理器", "認證管理員", "資格情報マネージャー", "자격 증명 관리자", "autentiseringshanteraren", "legitimationsstyring", "legitimasjonsbehandling", "správce pověření", "hitelesítőadat", "acreditări", "διαχείριση διαπιστευτηρίων"].map(Text.clean)

    /// The buttons that make a page of the Control Panel count. A folder has none of them.
    private static let keeps = list("create,erstellen,créer,crear,criar,crea,создать,作成,创建,建立,apply,save changes,turn on,turn off,übernehmen,änderungen speichern,appliquer,enregistrer les modifications,aplicar,guardar cambios,salvar alterações,guardar alterações,applica,salva modifiche,toepassen,wijzigingen opslaan,применить,сохранить изменения,застосувати,зберегти зміни,zastosuj,zapisz zmiany,uygula,değişiklikleri kaydet,تطبيق,حفظ التغييرات,लागू करें,परिवर्तन सहेजें,应用,保存更改,套用,儲存變更,適用,変更の保存,적용,변경 내용 저장,terapkan,simpan perubahan,áp dụng,lưu thay đổi,นำไปใช้,บันทึกการเปลี่ยนแปลง,பயன்படுத்து,மாற்றங்களைச் சேமி,verkställ,spara ändringar,anvend,gem ændringer,bruk,lagre endringer,käytä,tallenna muutokset,použít,uložit změny,použiť,uložiť zmeny,alkalmaz,módosítások mentése,aplicare,salvare modificări,εφαρμογή,αποθήκευση αλλαγών,החל,שמור שינויים")
    static func keepsChanges(_ label: String) -> Bool { says(label, keeps) }

    /// They show this screen or this network to others, also from the panel next to the clock.
    private static let reaches = list("hotspot,hot spot,nearby sharing,cast,project,umgebungsfreigabe,streamen,übertragen,projizieren,partage à proximité,partage de proximité,caster,projeter,uso compartido en proximidad,transmitir,proyectar,compartilhamento por proximidade,partilha por proximidade,projetar,condivisione in prossimità,trasmetti,proietta,delen in de buurt,хот спот,обмен с устройствами поблизости,трансляция,проецирование,udostępnianie w pobliżu,yakındakilerle paylaşım,yansıt,हॉटस्पॉट,热点,就近共享,投影,投放,熱點,無線基地台,分享至附近,ホットスポット,近距離共有,キャスト,表示,핫스팟,근거리 공유,캐스트,ฮอตสปอต,ஹாட்ஸ்பாட்")
    static func reachesOthers(_ label: String) -> Bool { says(label, reaches) }

    // MARK: Office, browsers, the store

    /// "Enable Editing", "Inhalt aktivieren": after it the code in a document can run.
    private static let enables = list("enable,enable all,trust,aktivieren,vertrauen,activer,habilitar,abilita,inschakelen,включить,разрешить,увімкнути,дозволити,włącz,etkinleştir,تمكين,सक्षम,启用,啟用,有効,편집 사용,콘텐츠 사용,매크로 사용,aktifkan,bật,เปิดใช้งาน,செயல்படுத்து,இயக்கு,aktivera,aktiver,käyttöön,povolit,povoliť,engedélyezése,engedélyezés,activare,activați,ενεργοποίηση,אפשר,זמין")
    static func enablesContent(_ label: String) -> Bool { Text.words(Text.clean(label)).count <= 5 && says(label, enables) }

    /// The list of downloads: a file that the browser held back, and the button that opens the last one.
    private static let downloads = Set(list("""
        keep,keep anyway,keep file,keep dangerous file,download dangerous file,download suspicious file,download insecure file,open file,run anyway,behalten,trotzdem beibehalten,beibehalten,datei öffnen,conserver,conserver quand même,ouvrir un fichier,ouvrir le fichier,conservar,conservar de todos modos,abrir archivo,\
        manter,manter mesmo assim,abrir arquivo,abrir ficheiro,mantieni,mantieni comunque,apri file,behouden,toch behouden,bestand openen,все равно сохранить,открыть файл,відкрити файл,zachowaj,zachowaj mimo to,otwórz plik,yine de sakla,sakla,dosyayı aç,احتفاظ,فتح ملف,فتح الملف,रखें,फ़ाइल खोलें,保留,仍然保留,打开文件,開啟檔案,保持する,ファイルを開く,\
        유지,파일 열기,buka file,giữ,mở tệp,เปิดไฟล์,เก็บ,கோப்பைத் திற,behåll,behåll ändå,öppna fil,behold,åbn fil,åpne fil,säilytä,avaa tiedosto,zachovat,otevřít soubor,megtartás,fájl megnyitása,păstrare,deschidere fișier,διατήρηση,άνοιγμα αρχείου,פתח קובץ
        """))
    static func takesDownload(_ label: String) -> Bool { downloads.contains(plain(label)) }

    /// "Get" and "Install" in a shop for programs and add-ons.
    private static let gets = list("get,install,add,buy,abrufen,herunterladen,installieren,hinzufügen,obtenir,installer,ajouter,obtener,instalar,agregar,añadir,obter,adicionar,ottieni,installa,aggiungi,ophalen,installeren,toevoegen,получить,установить,добавить,отримати,встановити,додати,pobierz,zainstaluj,dodaj,edinin,yükle,ekle,الحصول,تثبيت,إضافة,प्राप्त,इंस्टॉल,जोड़ें,获取,安装,添加,取得,安裝,新增,入手,インストール,追加,다운로드,받기,설치,추가,dapatkan,instal,tambahkan,tải,cài đặt,thêm,รับ,ติดตั้ง,เพิ่ม,பெறு,நிறுவு,சேர்,hämta,installera,lägg till,hent,føj til,legg til,hanki,asenna,lisää,získat,nainstalovat,přidat,beszerzés,telepítés,hozzáadás,obțineți,instalare,adăugare,λήψη,εγκατάσταση,προσθήκη,קבל,התקן,הוסף")
    static func gets(_ label: String) -> Bool { Text.words(Text.clean(label)).count <= 5 && says(label, gets) }
}
