import Foundation

/// The words for "send", "delete" or "pay" on buttons and in answers, in the languages people use most on a Mac.
/// Every phrase leads to one English verb. Words that also mean something harmless ("Aceptar" is OK, "Ordina" is sort) are left out.
enum Acts {
    private static let table: [(verb: String, phrases: String)] = [
        ("send", """
            enviar,envía,reenviar,envoyer,renvoyer,senden,absenden,abschicken,verschicken,invia,inviare,inoltra,verstuur,versturen,verzend,verzenden,stuur,отправить,переслать,надіслати,wyślij,prześlij,\
            gönder,ilet,إرسال,ارسال,أرسل,ارسل,भेजें,भेजो,भेजिए,পাঠান,పంపు,పంపండి,അയയ്ക്കുക,അയക്കുക,ಕಳುಹಿಸಿ,ಕಳುಹಿಸು,ಕಳಿಸಿ,ಕಳಿಸು,పంపించు,పంపించండి,അയയ്ക്കൂ,അയക്കൂ,পাঠাও,প্রেরণ করুন,મોકલો,મોકલી દો,ਭੇਜੋ,ପଠାନ୍ତୁ,पठाउनुहोस्,යවන්න,送る,पाठवा,بھیجیں,发送,發送,傳送,寄出,送信,보내기,전송,전송하기,kirim,hantar,gửi,ส่ง,skicka,sende,lähetä,odeslat,poslat,odoslať,\
            küldés,elküld,elküldés,trimite,αποστολή,שלח,שליחה,anuppu,anuppidu,anuppavum
            """),
        ("reply", "responder,répondre,antworten,rispondi,beantwoorden,ответить,відповісти,odpowiedz,yanıtla,رد,जवाब दें,回复,回覆,返信,답장,balas,trả lời,ตอบกลับ,svara,svar,vastaa,odpovědět,válasz,răspunde,απάντηση,השב"),
        ("share", """
            compartir,partager,teilen,compartilhar,partilhar,condividi,delen,поделиться,поділитися,udostępnij,paylaş,مشاركة,شارك,शेयर करें,शेयर,शेअर करा,શેર કરો,ਸਾਂਝਾ ਕਰੋ,ਸ਼ੇਅਰ ਕਰੋ,साझा करें,শেয়ার করুন,షేర్ చేయండి,പങ്കിടുക,ಹಂಚಿಕೊಳ್ಳಿ,\
            分享,共享,共有,공유,공유하기,bagikan,kongsi,chia sẻ,แชร์,dela,jaa,sdílet,zdieľať,megosztás,distribuie,κοινοποίηση,שתף
            """),
        ("post", """
            publicar,publier,veröffentlichen,posten,postar,pubblica,plaatsen,publiceren,опубликовать,опублікувати,opublikuj,yayınla,نشر,انشر,पोस्ट करें,प्रकाशित करें,পোস্ট করুন,ಪೋಸ್ಟ್ ಮಾಡಿ,ಪ್ರಕಟಿಸಿ,പോസ്റ്റ് ചെയ്യുക,പ്രസിദ്ധീകരിക്കുക,పోస్ట్ చేయండి,ప్రచురించు,પોસ્ટ કરો,પ્રકાશિત કરો,ਪੋਸਟ ਕਰੋ,पोस्ट करा,प्रकाशित करा,发布,發布,发表,發表,\
            投稿,公開,게시,게시하기,terbitkan,đăng bài,đăng tin,โพสต์,เผยแพร่,publicera,publiser,julkaise,publikovat,közzététel,publică,δημοσίευση,פרסם
            """),
        ("buy", """
            comprar,acheter,commander,kaufen,bestellen,buchen,abonnieren,encomendar,assinar,acquista,compra,prenota,abbonati,koop,kopen,bestel,boek,купить,заказать,забронировать,подписаться,купити,замовити,\
            kup,zamów,zarezerwuj,subskrybuj,satın al,sipariş ver,abone ol,شراء,اشتر,اشتر الآن,اطلب,اشتراك,खरीदें,ख़रीदें,ऑर्डर करें,কিনুন,కొనండి,വാങ്ങുക,ಖರೀದಿಸಿ,ಖರೀದಿಸು,ಕೊಳ್ಳಿ,కొను,വാങ്ങൂ,ખરીદો,ਖਰੀਦੋ,ऑर्डर करो,ઓર્ડર કરો,買う,申し込む,खरेदी करा,خریدیں,购买,購買,买入,買入,下单,下單,订阅,訂閱,\
            購入,注文,予約,구매,구매하기,구입,주문,주문하기,예약하기,구독,매수,beli,berlangganan,mua,mua ngay,đặt hàng,ซื้อ,สั่งซื้อ,köp,beställ,boka,køb,bestil,kjøp,bestill,osta,tilaa,koupit,objednat,kúpiť,vásárlás,megrendelés,\
            cumpără,comandă,αγορά,קנה,הזמן,suscribirse,suscribirme,realizar pedido,reservar,réserver,sabonner,vaangu
            """),
        ("pay", """
            erstatten,rückerstatten,trinkgeld,bieten,gebot abgeben,reembolsar,propina,pujar,rembourser,pourboire,enchérir,rimborsa,mancia,reembolso,gorjeta,terugbetalen,fooi,bieden,вернуть деньги,чаевые,сделать ставку,退款,打赏,打賞,出价,出價,投注,下注,返金,投げ銭,入札,환불,입찰,베팅,후원,\
            pagar,payer,bezahlen,zahlen,überweisen,paga,betaal,betalen,оплатить,заплатить,сплатити,оплатити,zapłać,öde,ادفع,دفع,تحويل,भुगतान करें,পেমেন্ট করুন,পরিশোধ করুন,చెల్లించు,చెల్లించండి,ಪಾವತಿಸಿ,ಪಾವತಿಸು,പണമടയ്ക്കുക,ચૂકવો,ચુકવણી કરો,ਭੁਗਤਾਨ ਕਰੋ,पैसे भरा,भरणा करा,पैसे भेजें,払う,支付,付款,转账,轉帳,转帐,支払,支払う,お支払い,決済,送金,\
            결제,결제하기,송금,송금하기,bayar,thanh toán,chuyển tiền,chuyển khoản,ชำระเงิน,จ่ายเงิน,โอนเงิน,betala,betal,maksa,zaplatit,zaplatiť,fizetés,plătește,πληρωμή,שלם,transferir,virer,trasferisci,donar,doar,dona,spenden,doneer,seluthu
            """),
        ("sell", """
            vender,vendre,investir,verkaufen,investieren,einzahlen,auszahlen,sacar,retirar dinero,invertir,depositar,vendi,investi,preleva,verkoop,verkopen,investeer,продать,вывести средства,пополнить,продати,sprzedaj,wypłać,\
            بيع,بع,استثمر,سحب,إيداع,बेचें,निवेश करें,卖出,賣出,出售,提现,提現,充值,儲值,売却,売る,売り注文,出金,入金,チャージ,판매,매도,출금,입금,충전,jual,tarik dana,isi ulang,bán,rút tiền,nạp tiền,ขาย,ถอนเงิน,เติมเงิน,sälj,sælg,selg,myy,prodat,eladás,vinde,πώληση,מכור
            """),
        ("delete", """
            eliminar,borrar,suprimir,vaciar papelera,descartar,desinstalar,restablecer,supprimer,effacer,retirer,vider la corbeille,désinstaller,réinitialiser,löschen,entfernen,papierkorb entleeren,verwerfen,deinstallieren,zurücksetzen,\
            excluir,apagar,remover,esvaziar lixo,redefinir,elimina,cancella,rimuovi,svuota cestino,svuota il cestino,disinstalla,ripristina,inizializza,verwijder,verwijderen,wis,wissen,leeg prullenmand,удалить,стереть,очистить корзину,сбросить,\
            видалити,стерти,usuń,skasuj,wymaż,opróżnij kosz,odinstaluj,zresetuj,sil,kaldır,sıfırla,çöp sepetini boşalt,حذف,احذف,إزالة,مسح,إفراغ سلة المهملات,हटाएं,हटाएँ,हटाओ,मिटाएं,मिटाएँ,डिलीट करें,মুছুন,ডিলিট করুন,ಅಳಿಸಿ,ಅಳಿಸು,ತೆಗೆದುಹಾಕಿ,કાઢી નાખો,ડિલીટ કરો,ਮਿਟਾਓ,ਹਟਾਓ,हटवा,काढून टाका,پاک کریں,消す,捨てる,解約する,退会する,తొలగించు,తొలగించండి,ഇല്ലാതാക്കുക,ಅಳಿಸಿ,हटवा,حذف کریں,\
            删除,刪除,移除,抹掉,清空,清倒废纸篓,卸载,解除安裝,重置,還原,削除,消去,ゴミ箱を空に,取り除く,リセット,アンインストール,삭제,삭제하기,제거,지우기,비우기,초기화,휴지통 비우기,hapus,padam,buang,kosongkan sampah,xóa,xoá,\
            ลบ,นำออก,ถอนการติดตั้ง,รีเซ็ต,radera,ta bort,töm papperskorgen,avinstallera,slet,fjern,slett,poista,tyhjennä roskakori,smazat,odstranit,vysypat koš,vymazať,odstrániť,törlés,eltávolítás,șterge,elimină,διαγραφή,κατάργηση,מחק,הסר,neekku,neekkavum,azhi
            """),
        ("replace", """
            reemplazar,sustituir,sobrescribir,remplacer,écraser,ersetzen,überschreiben,substituir,sostituisci,sovrascrivi,vervang,vervangen,overschrijven,заменить,перезаписать,замінити,zastąp,nadpisz,üzerine yaz,değiştir,استبدال,استبدل,\
            替换,替換,取代,覆盖,覆蓋,置き換え,置き換える,上書き,대치,교체,덮어쓰기,timpa,thay thế,ghi đè,แทนที่,เขียนทับ,ersätt,skriv över,erstat,erstatt,korvaa,nahradit,přepsat,nahradiť,csere,felülírás,înlocuiește,αντικατάσταση,החלף
            """),
        ("call", """
            llamar,videollamada,llamada de voz,appeler,appel vidéo,appel audio,anrufen,videoanruf,sprachanruf,anruf starten,ligar,chamada de vídeo,chamada de voz,videochamada,chiama,videochiamata,bellen,bel,videogesprek,позвонить,видеозвонок,аудиозвонок,\
            зателефонувати,подзвонити,zadzwoń,görüntülü ara,sesli ara,اتصال,اتصل,مكالمة فيديو,مكالمة صوتية,कॉल करें,वीडियो कॉल,वॉइस कॉल,কল করুন,కాల్ చేయండి,വിളിക്കുക,ಕರೆ ಮಾಡಿ,呼叫,拨打,撥打,通话,通話,语音通话,视频通话,視訊通話,発信,電話をかける,ビデオ通話,\
            통화,전화 걸기,전화하기,영상 통화,음성 통화,telepon,panggil,panggilan video,panggilan suara,gọi,gọi điện,gọi video,โทร,วิดีโอคอล,ring upp,videosamtal,ring op,videoopkald,soita,zavolat,videohovor,hívás,videohívás,apelează,κλήση,התקשר
            """),
        ("run", "ejecutar,exécuter,ausführen,executar,esegui,voer uit,uitvoeren,выполнить,запустить,виконати,запустити,uruchom,çalıştır,تنفيذ,运行,執行,执行,実行,실행,실행하기,jalankan,chạy,เรียกใช้,kör,kør,kjør,suorita,spustit,spustiť,futtatás,rulează,εκτέλεση"),
        ("allow", """
            permitir,autorizar,autoriser,accepter,erlauben,zulassen,akzeptieren,zustimmen,genehmigen,aceitar,consenti,autorizza,accetta,sta toe,toestaan,accepteer,accepteren,разрешить,принять,дозволити,прийняти,zezwól,pozwól,akceptuj,izin ver,kabul et,\
            السماح,سماح,اسمح,قبول,अनुमति दें,स्वीकार करें,મંજૂરી આપો,ਇਜਾਜ਼ਤ ਦਿਓ,ಒಪ್ಪಿಕೊಳ್ಳಿ,అంగీకరించు,అంగీకరించండి,സമ്മതിക്കുന്നു,অনুমতি দিন,అనుమతించు,అనుమతించండి,അനുവദിക്കുക,ಅನುಮತಿಸಿ,परवानगी द्या,允许,允許,同意,接受,授权,授權,許可,許可する,承認,허용,동의,승인,izinkan,benarkan,setujui,cho phép,đồng ý,อนุญาต,ยอมรับ,tillåt,godkänn,\
            tillad,tillat,godta,salli,hyväksy,povolit,přijmout,povoliť,engedélyezés,elfogadás,permite,acceptă,να επιτρέπεται,αποδοχή,אפשר,אשר
            """),
        ("install", "instalar,installieren,installa,installeer,установить,встановити,zainstaluj,تثبيت,इंस्टॉल करें,安装,安裝,インストール,설치,설치하기,instal,pasang,ติดตั้ง,installera,asenna,nainstalovat,telepítés,instalează,εγκατάσταση,התקן"),
        ("confirm", "confirmar,confirmer,bestätigen,conferma,bevestig,bevestigen,подтвердить,підтвердити,potwierdź,onayla,تأكيد,पुष्टि करें,નિશ્ચિત કરો,પુષ્ટિ કરો,ਪੁਸ਼ਟੀ ਕਰੋ,ದೃಢೀಕರಿಸಿ,ಖಚಿತಪಡಿಸಿ,నిర్ధారించండి,സ്ഥിരീകരിക്കുക,निश्चित करा,নিশ্চিত করুন,确认,確認する,確定,konfirmasi,xác nhận,ยืนยัน,bekräfta,bekræft,bekreft,vahvista,potvrdit,megerősítés,confirmă"),
        ("log out", """
            cerrar sesión,se déconnecter,déconnexion,abmelden,sair,terminar sessão,encerrar sessão,esci,uitloggen,log uit,выйти,вийти,wyloguj,oturumu kapat,çıkış yap,تسجيل الخروج,साइन आउट,लॉग आउट,लॉग आउट करें,退出登录,登出,ログアウト,サインアウト,\
            로그아웃,keluar,đăng xuất,ออกจากระบบ,logga ut,log ud,logg ut,kirjaudu ulos,odhlásit,kijelentkezés,deconectare,αποσύνδεση
            """),
        ("don't save", """
            no guardar,ne pas enregistrer,nicht sichern,nicht speichern,não salvar,não guardar,non salvare,non registrare,niet bewaren,niet opslaan,не сохранять,не зберігати,nie zachowuj,nie zapisuj,kaydetme,saklama,عدم الحفظ,सहेजें नहीं,सेव न करें,\
            不存储,不儲存,不保存,保存しない,저장 안 함,저장하지 않음,jangan simpan,không lưu,ไม่บันทึก,spara inte,arkiver ikke,gem ikke,ikke lagre,älä tallenna,neukládat,ne mentse,nu salva
            """),
    ]

    /// Cleaned phrase to its English verb.
    static let verbs: [String: String] = {
        var out: [String: String] = [:]
        for (verb, phrases) in table { for p in phrases.split(separator: ",") { out[Text.words(Text.clean(String(p))).joined(separator: " ")] = verb } }
        return out
    }()

    /// The words of these phrases as they are written, with their accents.
    static let written = Set(table.flatMap { Text.words(Text.spoken($0.phrases)) })

    /// "已发送" and "送信済み" tell what was done, "購入履歴" is a place, "非公開" is the opposite.
    private static let past = ["已", "済", "履歴", "记录", "記錄", "历史", "歷史", "トレイ", "設定", "设置", "非", "แล้ว", "ประวัติ", "การตั้งค่า", "โทรศัพท์"].map(Text.clean)

    /// The first act that these words name.
    static func verb(in words: [String]) -> String? {
        for i in words.indices.prefix(12) {
            for n in (1...4).reversed() where i + n <= words.count {
                if let v = verbs[words[i..<(i + n)].joined(separator: " ")] { return v }
            }
            if let v = unspaced(words[i]) { return v }
        }
        return nil
    }

    /// Chinese, Japanese and Thai write no spaces: "メッセージを送信", "立即购买".
    private static func unspaced(_ word: String) -> String? {
        guard let first = word.unicodeScalars.first?.value, (0x0E00...0x0E7F).contains(first) || (0x3040...0x30FF).contains(first) || (0x4E00...0x9FFF).contains(first),
              word.count <= 12, !past.contains(where: { Text.holds(word, $0) }) else { return nil }
        for n in (1..<max(word.count, 2)).reversed() {
            if let v = verbs[String(word.prefix(n))] ?? verbs[String(word.suffix(n))] { return v }
        }
        return nil
    }
}
