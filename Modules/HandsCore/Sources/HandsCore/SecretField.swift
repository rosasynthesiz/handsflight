import Foundation

/// Knows a field for a password, a one-time code, a card number or a key by its name. What stands in such a field is neither read nor typed.
public enum SecretField {
    /// `name` is everything that a field tells about itself: label, placeholder, identifier.
    public static func isNamed(_ name: String) -> Bool {
        let s = plain(name)
        return s.indices.contains { i in
            guard let some = marks[s[i]] else { return false }
            return some.contains { m in
                let end = i + m.letters.count
                guard end <= s.count, s[i..<end].elementsEqual(m.letters) else { return false }
                return switch m.place {
                case .anywhere: true
                case .start: i == 0 || s[i - 1] == space
                case .whole: (i == 0 || s[i - 1] == space) && (end == s.count || s[end] == space)
                }
            }
        }
    }

    private enum Place { case anywhere, start, whole }
    private struct Mark { let letters: [UInt8], place: Place }
    private static let space = UInt8(ascii: " ")

    /// Lowercase, without accents and invisible characters, one space for everything between two words.
    private static func plain(_ name: String) -> [UInt8] {
        var out = String.UnicodeScalarView()
        for u in name.lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars {
            let p = u.properties
            if (0x300...0x36F).contains(u.value) || p.isDefaultIgnorableCodePoint { continue }
            if p.isAlphabetic || p.numericType != nil || p.generalCategory == .nonspacingMark || p.generalCategory == .spacingMark { out.append(u) }
            else if out.last != " " { out.append(" ") }
        }
        // In India a "PIN code" is a postal code, and an Italian "parola chiave" is a search word.
        return Array(String(out).replacing("pin code", with: " ").replacing("parola chiave", with: " ").utf8)
    }

    /// By the first byte, because a page can have hundreds of fields.
    private static let marks: [UInt8: [Mark]] = {
        func read(_ list: String, _ place: Place) -> [Mark] {
            list.split { $0 == "," || $0.isNewline }.map { plain($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }.map { Mark(letters: $0, place: place) }
        }
        return Dictionary(grouping: read(anywhere, .anywhere) + read(starts, .start) + read(whole, .whole)) { $0.letters[0] }
    }()

    /// Long enough to mean nothing else, also inside a longer word: "Benutzerkennwort".
    private static let anywhere = """
        password, passcode, passphrase, securetext, secure text, cardnumber, creditcard, security code, securitycode, verification code, verificationcode, auth code,
        authentication code, authenticator code, recovery code, one time code, one time pass, onetime, two factor, digit code, api key, apikey, secret key, client secret, access token, private key, recovery key
        passwort, kennwort, kartennummer, kreditkarte, kartenprufnummer, prufziffer, sicherheitscode, bestatigungscode, verifizierungscode, einmalcode, stelliger code
        contraseña, número de tarjeta, número de la tarjeta, numero tarjeta, tarjeta de crédito, código de seguridad, código de verificación, código de un solo uso
        mot de passe, motdepasse, numéro de carte, numéro de la carte, carte de crédit, carte bancaire, cryptogramme, code de sécurité, code de vérification, code à usage unique
        palavra passe, número do cartão, cartão de crédito, código de segurança, código de verificação
        numero della carta, numero carta, numero di carta, carta di credito, codice di sicurezza, codice di verifica, codice monouso
        wachtwoord, kaartnummer, creditcardnummer, beveiligingscode, verificatiecode
        hasło, numer karty, kod zabezpieczający, kod weryfikacyjny, şifre, kart numarası, güvenlik kodu, doğrulama kodu
        lösenord, adgangskode, passord, salasana, kortnummer, säkerhetskod, verifieringskod, engångskod, sikkerhedskode, bekræftelseskode, engangskode, sikkerhetskode, bekreftelseskode
        kortin numero, turvakoodi, vahvistuskoodi, číslo karty, bezpečnostní kód, ověřovací kód, jelszó, kártyaszám, biztonsági kód, ellenőrző kód
        numărul cardului, cod de securitate, cod de verificare, kata sandi, nomor kartu, kode keamanan, kode verifikasi, mật khẩu, số thẻ, mã bảo mật, mã xác minh, mã xác nhận
        пароль, номер карты, номер картки, код безопасности, код подтверждения, код проверки, код підтвердження, одноразовый код, κωδικός, αριθμός κάρτας
        كلمة المرور, كلمة السر, رقم البطاقة, رمز الأمان, رمز التحقق, סיסמה, מספר כרטיס, קוד אימות, קוד אבטחה
        पासवर्ड, कार्ड नंबर, कार्ड संख्या, सुरक्षा कोड, सत्यापन कोड, ओटीपी, পাসওয়ার্ড, কার্ড নম্বর, ওটিপি
        கடவுச்சொல், கடவுக்குறியீ, பாஸ்வேர்ட், கார்டு எண், அட்டை எண், ஓடிபி, పాస్‌వర్డ్, కార్డ్ నంబర్, ఓటీపీ, ಪಾಸ್‌ವರ್ಡ್, ಕಾರ್ಡ್ ಸಂಖ್ಯೆ, ಒಟಿಪಿ, പാസ്‌വേഡ്, കാർഡ് നമ്പർ, ഒടിപി
        密码, 密碼, 口令, 验证码, 驗證碼, 卡号, 卡號, 安全码, 安全碼, パスワード, 暗証番号, 認証コード, 確認コード, カード番号, セキュリティコード, ワンタイム
        비밀번호, 암호, 인증번호, 인증 코드, 인증코드, 카드 번호, 카드번호, 보안 코드, 보안코드, รหัสผ่าน, หมายเลขบัตร, รหัสยืนยัน
        """
    /// Part of other words when something stands before them: "desenha".
    private static let starts = "senha, heslo, parola, card number, credit card"
    private static let whole = "otp, pin, mpin, 2fa, cvv, cvc, ssn, social security number, aadhaar, aadhar, one time"
}
