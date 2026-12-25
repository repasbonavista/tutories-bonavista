import os
import unittest
from scripts.send_notices import calendar_card, message_for

class CalendarCards(unittest.TestCase):
    def setUp(self):
        os.environ["SMTP_EMAIL"] = "teacher@example.invalid"
        os.environ["SITE_URL"] = "https://example.invalid/"
        self.notice = {
            "id": "test-notice", "uid": "test-appointment", "number": 12,
            "kind": "confirmed", "day": "2027-01-07", "time": "14:00",
            "stamp": "2026-12-25T10:00:00Z",
        }

    def test_calendar_card_winter(self):
        card = calendar_card(self.notice)
        self.assertIn("DTSTART:20270107T130000Z", card)
        self.assertIn("DTEND:20270107T133000Z", card)
        self.assertIn("UID:test-appointment@tutories-bonavista", card)

    def test_calendar_card_summer(self):
        self.notice["day"] = "2027-07-15"
        card = calendar_card(self.notice)
        self.assertIn("DTSTART:20270715T120000Z", card)

    def test_confirmation_attachment(self):
        msg = message_for(self.notice)
        attachments = list(msg.iter_attachments())
        self.assertEqual(len(attachments), 1)
        self.assertEqual(attachments[0].get_content_type(), "text/calendar")
        self.assertEqual(attachments[0].get_filename(), "tutoria.ics")
        self.assertIn("SUMMARY:Tutoria · núm. 12", attachments[0].get_content())

    def test_cancelled_message(self):
        self.notice["kind"] = "cancelled"
        self.assertEqual(list(message_for(self.notice).iter_attachments()), [])

if __name__ == "__main__":
    unittest.main()
