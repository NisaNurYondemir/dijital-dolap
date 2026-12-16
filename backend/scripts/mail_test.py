"""Gmail SMTP ayarını dener: .env'deki hesapla bir deneme kodu yollar.

Kullanım (backend klasöründe):
    python scripts/mail_test.py alici@ornek.com

Alıcı verilmezse kod SMTP_USER adresinin kendisine gönderilir.
"""
import os
import smtplib
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BACKEND))

from dotenv import load_dotenv  # noqa: E402

load_dotenv(BACKEND / ".env")

import mailer  # noqa: E402


def main() -> int:
    if not mailer.smtp_configured():
        print("HATA: .env içinde SMTP_HOST, SMTP_USER ve SMTP_PASSWORD dolu olmalı.")
        return 1
    to = sys.argv[1] if len(sys.argv) > 1 else os.getenv("SMTP_USER", "")
    host = os.getenv("SMTP_HOST", "")
    port = int(os.getenv("SMTP_PORT", "587"))
    user = os.getenv("SMTP_USER", "")
    password = os.getenv("SMTP_PASSWORD", "").replace(" ", "").strip()
    print(f"{user} hesabıyla {host}:{port} sunucusuna bağlanılıyor...")
    try:
        with smtplib.SMTP(host, port, timeout=20) as s:
            s.starttls()
            s.login(user, password)
    except smtplib.SMTPAuthenticationError:
        print(
            "HATA: Gmail giriş kabul etmedi. SMTP_PASSWORD normal Gmail şifren değil,\n"
            "16 harflik UYGULAMA ŞİFRESİ olmalı (https://myaccount.google.com/apppasswords).\n"
            "Bunun için hesabında 2 adımlı doğrulama açık olmalı."
        )
        return 1
    except OSError as e:
        print(f"HATA: Sunucuya bağlanılamadı: {e}")
        return 1
    print("Giriş başarılı. Deneme kodu gönderiliyor...")
    ok = mailer.send_verification_code(to, "deneme", "123456", 30)
    print(f"Gönderildi: {to}" if ok else "HATA: gönderilemedi, yukarıdaki loga bak.")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
