"""Send protected appointment notifications through Apple iCloud SMTP."""
import datetime
from zoneinfo import ZoneInfo
from uuid import uuid4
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


def utc_ical(moment):
    return moment.astimezone(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def calendar_card(notice):
    madrid = ZoneInfo("Europe/Madrid")
    day = datetime.date.fromisoformat(notice["day"])
    start = datetime.datetime.combine(day, datetime.time.fromisoformat(notice["time"]), madrid)
    end = start + datetime.timedelta(minutes=30)
    stamp = datetime.datetime.fromisoformat(notice["stamp"].replace("Z", "+00:00"))
    title = f"Tutoria · núm. {notice['number']}" if notice["number"] else "Prova de tutoria"
    return "\r\n".join([
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//CEIP Bonavista//Tutories//CA",
        "CALSCALE:GREGORIAN",
        "METHOD:PUBLISH",
        "BEGIN:VEVENT",
        f"UID:{notice['uid']}@tutories-bonavista",
        f"DTSTAMP:{utc_ical(stamp)}",
        f"DTSTART:{utc_ical(start)}",
        f"DTEND:{utc_ical(end)}",
        f"SUMMARY:{title}",
        "STATUS:CONFIRMED",
        "END:VEVENT",
        "END:VCALENDAR",
        "",
    ])


def attach_calendar(msg, notice):
    msg.add_attachment(
        calendar_card(notice),
        subtype="calendar",
        filename="tutoria.ics",
        params={"method": "PUBLISH"},
    )


def message_for(notice=None):
    msg = email.message.EmailMessage()
    msg["From"] = "Tutories Bonavista <" + os.environ["SMTP_EMAIL"] + ">"
    msg["To"] = os.environ["SMTP_EMAIL"]
    if notice is None:
        now = datetime.datetime.now(ZoneInfo("Europe/Madrid"))
        day = now.date() + datetime.timedelta(days=(3 - now.weekday()) % 7 or 7)
        msg["Subject"] = "Prova de targeta de calendari · Tutories Bonavista"
        msg.set_content(
            "Este és un missatge de prova del sistema de tutories del CEIP Bonavista.\n"
            "Obri la targeta adjunta per a triar si vols afegir-la al teu calendari."
        )
        attach_calendar(msg, {
            "uid": str(uuid4()), "number": 0, "day": day.isoformat(),
            "time": "14:00", "stamp": now.isoformat(),
        })
        return msg
    day = datetime.date.fromisoformat(notice["day"])
    label = f"{day.day} de {DAYS[day.month - 1]}"
    confirmed = notice["kind"] == "confirmed"
    change = "confirmada" if confirmed else "anul·lada"
    start = notice["time"]
    end = "14:30" if start == "14:00" else "15:00"
    msg["Subject"] = f"Tutoria {change} · {label} · {start}"
    msg["Message-ID"] = f"<tutories-{notice['id']}@icloud.com>"
    action = (
        "Obri la targeta adjunta si vols afegir la cita al teu calendari."
        if confirmed else
        "Si vas afegir esta cita manualment al teu calendari, revisa que s’haja eliminat."
    )
    msg.set_content(f"Tutoria núm. {notice['number']} {change}.\n"
                    f"{label} · {start} – {end}\n\n"
                    f"{action}\n\n"
                    f"{os.environ['SITE_URL']}#/docent")
    if confirmed:
        attach_calendar(msg, notice)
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
