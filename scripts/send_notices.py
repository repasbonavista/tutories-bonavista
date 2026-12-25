"""Send protected appointment notifications through Apple iCloud SMTP."""
import datetime
import email.message
import os
import smtplib
import ssl
import sys
import urllib.request
import json

DAYS = ("gener", "febrer", "març", "abril", "maig", "juny", "juliol",
        "agost", "setembre", "octubre", "novembre", "desembre")


def call(operation, data=None):
    url = os.environ["SUPABASE_URL"].rstrip("/") + "/functions/v1/tutories/" + operation
    request = urllib.request.Request(
        url, data=json.dumps(data or {}).encode(),
        headers={"Authorization": "Bearer " + os.environ["WORKER_SECRET"],
                 "Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def message_for(notice=None):
    msg = email.message.EmailMessage()
    msg["From"] = "Tutories Bonavista <" + os.environ["SMTP_EMAIL"] + ">"
    msg["To"] = os.environ["SMTP_EMAIL"]
    if notice is None:
        msg["Subject"] = "Prova de correu · Tutories Bonavista"
        msg.set_content("Este és un missatge de prova del sistema de tutories del CEIP Bonavista.")
        return msg
    day = datetime.date.fromisoformat(notice["day"])
    label = f"{day.day} de {DAYS[day.month - 1]}"
    change = "confirmada" if notice["kind"] == "confirmed" else "anul·lada"
    start = notice["time"]
    end = "14:30" if start == "14:00" else "15:00"
    msg["Subject"] = f"Tutoria {change} · {label} · {start}"
    msg["Message-ID"] = f"<tutories-{notice['id']}@icloud.com>"
    msg.set_content(f"Tutoria núm. {notice['number']} {change}.\n"
                    f"{label} · {start} – {end}\n"
                    f"{os.environ['SITE_URL']}#/docent")
    return msg


def main():
    test = "--test" in sys.argv
    if not test:
        call("maintenance")
    with smtplib.SMTP("smtp.mail.me.com", 587, timeout=30) as smtp:
        smtp.ehlo()
        smtp.starttls(context=ssl.create_default_context())
        smtp.ehlo()
        smtp.login(os.environ["SMTP_EMAIL"], os.environ["SMTP_PASSWORD"])
        if test:
            smtp.send_message(message_for())
            print("Correu de prova acceptat pel servidor SMTP.")
            return
        failed = 0
        for notice in call("notice-claim"):
            try:
                smtp.send_message(message_for(notice))
                call("notice-sent", {"id": notice["id"]})
            except Exception:
                failed += 1
        if failed:
            raise RuntimeError("Hi ha avisos pendents de reintent.")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        # Never emit SMTP credentials, addresses, tokens, or appointment details.
        sys.exit("Error enviant correu: " + type(exc).__name__)
