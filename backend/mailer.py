"""E-posta gönderimi (SMTP).

Ayarlar .env dosyasından okunur:

    SMTP_HOST=smtp.gmail.com
    SMTP_PORT=587
    SMTP_USER=ornek@gmail.com
    SMTP_PASSWORD=<Gmail uygulama şifresi, 16 harf>
    MAIL_FROM=Dijital Dolap <ornek@gmail.com>   # isteğe bağlı

SMTP_HOST ya da SMTP_USER/SMTP_PASSWORD verilmemişse e-posta GÖNDERİLMEZ;
mesaj (içindeki kod dahil) sunucu konsoluna yazılır. Böylece geliştirme
ortamında hesap doğrulama ve şifre sıfırlama SMTP olmadan da denenebilir.
"""
import logging
import os
import smtplib
import ssl
from email.message import EmailMessage
from email.utils import formataddr, parseaddr

logger = logging.getLogger("mailer")


def smtp_configured() -> bool:
    return bool(
        os.getenv("SMTP_HOST")
        and os.getenv("SMTP_USER")
        and os.getenv("SMTP_PASSWORD")
    )


def _sender() -> str:
    raw = os.getenv("MAIL_FROM") or os.getenv("SMTP_USER") or "dijital-dolap@localhost"
    name, addr = parseaddr(raw)
    return formataddr((name or "Dijital Dolap", addr or raw))


def build_message(to: str, subject: str, text: str, html: str | None = None) -> EmailMessage:
    msg = EmailMessage()
    msg["From"] = _sender()
    msg["To"] = to
    msg["Subject"] = subject
    msg.set_content(text)
    if html:
        msg.add_alternative(html, subtype="html")
    return msg


def send_email(to: str, subject: str, text: str, html: str | None = None) -> bool:
    """E-postayı gönderir; başarılıysa True.

    Arka plan görevinde çağrıldığı için hata fırlatmaz, yalnızca loglar.
    SMTP ayarı yoksa içeriği konsola yazar ve False döner.
    """
    if not smtp_configured():
        # Geliştirme modu: kod konsolda görünsün diye print + log.
        banner = (
            "\n================ E-POSTA (SMTP ayarlı değil, gönderilmedi) ================\n"
            f"Kime : {to}\nKonu : {subject}\n\n{text}\n"
            "===========================================================================\n"
        )
        print(banner, flush=True)
        logger.warning("SMTP ayarlı değil; e-posta konsola yazıldı (%s)", to)
        return False

    host = os.getenv("SMTP_HOST", "")
    port = int(os.getenv("SMTP_PORT", "587"))
    user = os.getenv("SMTP_USER", "")
    # Google uygulama şifresini "abcd efgh ijkl mnop" diye boşluklu gösterir; boşlukları at.
    password = os.getenv("SMTP_PASSWORD", "").replace(" ", "").strip()
    msg = build_message(to, subject, text, html)
    try:
        context = ssl.create_default_context()
        if port == 465:
            with smtplib.SMTP_SSL(host, port, context=context, timeout=20) as s:
                s.login(user, password)
                s.send_message(msg)
        else:
            with smtplib.SMTP(host, port, timeout=20) as s:
                s.starttls(context=context)
                s.login(user, password)
                s.send_message(msg)
        logger.info("E-posta gönderildi: %s (%s)", to, subject)
        return True
    except Exception:  # noqa: BLE001 - arka plan görevi çökmemeli
        logger.exception("E-posta gönderilemedi: %s", to)
        return False


# ---------- Hazır şablonlar ----------

def _code_html(title: str, intro: str, code: str, minutes: int) -> str:
    return f"""\
<div style="font-family:Arial,sans-serif;max-width:480px;margin:auto;color:#3b2f25">
  <h2 style="color:#6b4f3a">{title}</h2>
  <p>{intro}</p>
  <p style="font-size:32px;font-weight:bold;letter-spacing:8px;background:#f5ede1;
            padding:16px;text-align:center;border-radius:12px">{code}</p>
  <p>Kod {minutes} dakika geçerlidir. Bu isteği sen yapmadıysan bu e-postayı
     görmezden gelebilirsin.</p>
  <p style="color:#8a7a6a;font-size:12px">Dijital Dolap</p>
</div>"""


def send_verification_code(to: str, username: str, code: str, minutes: int) -> bool:
    subject = "Dijital Dolap: e-posta doğrulama kodun"
    text = (
        f"Merhaba {username},\n\n"
        f"Dijital Dolap hesabını doğrulamak için kodun: {code}\n\n"
        f"Kod {minutes} dakika geçerlidir. Bu kaydı sen yapmadıysan bu "
        "e-postayı görmezden gelebilirsin.\n"
    )
    html = _code_html(
        "E-postanı doğrula",
        f"Merhaba {username}, hesabını etkinleştirmek için bu kodu uygulamaya gir:",
        code, minutes,
    )
    return send_email(to, subject, text, html)


def send_reset_code(to: str, username: str, code: str, minutes: int) -> bool:
    subject = "Dijital Dolap: şifre sıfırlama kodun"
    text = (
        f"Merhaba {username},\n\n"
        f"Şifreni sıfırlamak için kodun: {code}\n\n"
        f"Kod {minutes} dakika geçerlidir. Şifre sıfırlamayı sen istemediysen "
        "bu e-postayı görmezden gelebilirsin; şifren değişmez.\n"
    )
    html = _code_html(
        "Şifre sıfırlama",
        f"Merhaba {username}, yeni şifre belirlemek için bu kodu uygulamaya gir:",
        code, minutes,
    )
    return send_email(to, subject, text, html)
