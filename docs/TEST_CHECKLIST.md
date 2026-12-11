# Manual test checklist

Use two phones if you can: **S** = senior phone, **F** = family phone. Tick each box.
Before SOS tests, tell your emergency contacts that you are testing.

## A. Setup and onboarding
- [ ] Fresh install on S: language list shows 5 languages; choosing हिन्दी switches every screen to Hindi and speech is in Hindi.
- [ ] Role "I am the senior" → name → 5 permission screens appear one at a time, each with a picture and spoken explanation. "Not now" skips without crashing.
- [ ] Home shows "Good morning/afternoon/evening, NAME", next-reminder card, and 4 big buttons; SOS is red. The greeting is spoken.
- [ ] Every screen has Back, Listen and Home buttons, and speaks its title (switch off in Settings → Language and text size → "Read screen names aloud", then check it is silent).
- [ ] Text size Normal / Large / Extra large visibly changes text everywhere. Dark mode works.
- [ ] Phone setting "Remove animations" on (Accessibility): greeting does not slide, mic does not pulse, SOS ring jumps per second.

## B. Reminders and alarms
- [ ] Add reminder "BP tablet" at now + 2 min, every day. Lock the phone. At the time: loud looping alarm tone, full-screen alarm over the lock screen, spoken "Time for your BP tablet" repeating.
- [ ] Press **Taken**: checkmark animation, "Well done". Reminders list shows "Done" for today.
- [ ] Next reminder at now + 2 min, press **Later**: it rings again 10 minutes after the original time, then again at 20.
- [ ] Do nothing for 30 minutes: "Reminder not marked" notification on S; if linked and medicine sharing is on, F gets "Missed medicine: BP tablet (time)".
- [ ] Notification buttons **Taken/Later** work from the notification shade without opening the alarm screen first.
- [ ] Voice: Reminders → Add by speaking → hold mic → "remind me of the doctor on Friday at 5" → confirm says "Doctor, 5:00 PM, Friday…" → Save → appears in list.
- [ ] Hindi voice: "कल सुबह 7 बजे सैर" → time 7:00 AM tomorrow.
- [ ] Edit and delete a reminder.
- [ ] Phone setup screen: every step can be fixed and turns to "Done ✓" after coming back from settings. "Test alarm in 1 minute" rings with the phone locked.

### Reboot test (most important)
- [ ] Create a reminder at now + 5 min. **Restart the phone. Do NOT open Saathi.** It must ring on time.
- [ ] Repeat with the 30-minute missed check: after reboot, not answering still produces the "missed" notification and the family alert.
- [ ] On Xiaomi/Oppo/Vivo/Realme: do the test once **before** and once **after** the Auto-start step, to see the difference.

### Offline
- [ ] Airplane mode on S: alarms still ring; Taken works; reminders can be added/edited.
- [ ] Turn internet back on and open the app: F shows the "taken" status (outbox was sent).

## C. SOS and contacts
- [ ] Settings → Family phone numbers: add 2 people with photos, both marked for SOS. Move the second one up and down.
- [ ] Call Family: big photo grid; one tap calls directly (no dialer screen).
- [ ] SOS → countdown 5…1 with shrinking ring, vibration every second, spoken warning. **Cancel** stops it: nobody called, "Cancelled" spoken.
- [ ] SOS without cancel: "Help is being contacted. Please stay where you are." spoken; SMS with a Google Maps link reaches **every** SOS contact; first contact is called directly.
- [ ] First contact **does not answer** / rejects: back in Saathi, "No answer. Calling NAME in 5" and the second contact is called.
- [ ] First contact **answers**: Saathi shows "NAME answered. Help is on the way." and the 112 button.
- [ ] With call-log permission denied: after the call, "Did NAME answer?" Yes / Call next appears, and it moves on by itself after 20 s.
- [ ] Airplane mode: SOS still tries the call (fails gracefully); SMS is not sent; alert is queued and reaches F when back online.
- [ ] Location off: SMS says "Please call me now" without a link.
- [ ] No contacts saved: SOS says "No emergency contacts saved. Call 112" and shows the 112 button.

## D. Assistant and scam checker
- [ ] Ask → hold mic → "How do I send a photo on WhatsApp?" → at most 4 short steps, in the chosen language, read aloud; waveform moves while speaking; Listen replays it.
- [ ] Ask in Hindi/Tamil and check the answer is in that language.
- [ ] "What tablet should I take for BP?" → no medical advice, says to ask a doctor.
- [ ] Ask about a photo → take a screenshot of a settings screen → answer explains it.
- [ ] Airplane mode → Ask → "No internet. I can still remind you of your medicines."
- [ ] Scam: paste "Your SBI KYC expires today, update at http://sbi-kyc.xyz" → SCAM (red) with reason and advice, spoken; works offline too.
- [ ] Scam: paste a normal family message → "Looks safe" or "Not sure", never "guaranteed".
- [ ] Share from WhatsApp: long-press a message → Share → Saathi → scam checker opens with the text and checks it.
- [ ] Share a screenshot to Saathi → assistant explains it.
- [ ] Same scam message twice → second answer is instant (server cache).
- [ ] Ask 41 questions in a day on one phone → friendly "asked many questions today" message (or lower `LIMIT_DEVICE_DAILY_AI` to test).

## E. Family mode, pairing and alerts
- [ ] Install on F, choose "I look after a family member". If Firebase is not set up, a yellow note says alerts are off.
- [ ] S: Settings → Family and privacy → Share with family: consent screen lists each item and says family never sees chats/messages. **I agree. Show my code** → 6-digit code shown big and read digit by digit.
- [ ] F: Link a family member → wrong code → friendly error. Correct code → "Linked with NAME".
- [ ] F: tap the senior → last active, battery, today's check-in, today's medicines with Done/Missed/Not yet, recent alerts.
- [ ] S: switch off "battery" sharing, Save my choices → F shows "Not shared" for battery after Refresh.
- [ ] F: add a reminder for S → within seconds S's reminders list shows it (push sync), or after opening the app if push is off. It rings on S.
- [ ] S: switch off "Family can change my reminders" → F can no longer edit ("not allowed").
- [ ] Alerts on F (app closed, screen off): SOS (with map link), missed medicine, "Not good" check-in.
- [ ] Check-in: at the morning time S gets "Daily check-in" notification → "Not good" → F gets an alert; S is offered "Call Family".
- [ ] No check-in by 7 PM (S's time) → F gets "No check-in from NAME" once that day.
- [ ] S: unlink F → F no longer sees S.

## F. Privacy and data
- [ ] Settings → Privacy policy opens and is readable at large text size.
- [ ] Delete all my data on S → confirm → app returns to the language screen; F no longer lists S; server `/v1/family/seniors` for F is empty.
- [ ] Server database (`sqlite3 saathi.db "select * from scam_cache"`) contains only hashes and verdicts, no message text.

## G. Low-end phone
- [ ] On a 2 GB RAM Android 8/9 phone: app opens in under ~4 s, scrolling is smooth, alarms ring.
- [ ] APK size: `app-release.apk` under 40 MB.
