import HandsCore
import Testing

@Test func namesOfSecretFieldsAreKnownInManyLanguages() {
    for name in ["Password", "New password *", "cardNumber", "Card number", "OTP", "CVV", "Enter the 6-digit code", "One-time code", "Benutzerkennwort", "Kartennummer", "Bestätigungscode",
                 "Número de tarjeta", "NÚMERO DE TARJETA", "Código de verificación", "Contraseña", "Numéro de carte", "Mot de passe", "Senha", "Codice di sicurezza", "Kart numarası", "Номер карты",
                 "رقم البطاقة", "कार्ड नंबर", "கார்டு எண்", "验证码", "カード番号", "카드 번호", "รหัสผ่าน", "Pass\u{200B}word"] {
        #expect(SecretField.isNamed(name), "\(name)")
    }
    for name in ["", " ", "PIN code", "Search", "Shipping address", "Desenha aqui", "Opinion", "Parola chiave", "Promo code", "Postcode", "Country code", "Cardigan", "Kommentar", "Código postal", "Message"] {
        #expect(!SecretField.isNamed(name), "\(name)")
    }
}
