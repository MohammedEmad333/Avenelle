# Android Action Engine

Avenelle can set reminders, keep notes, and open apps and websites. The user types a request in the chat and a card there shows the result. [ADR 0015](../adr/0015-actions-in-the-chat.md) explains the design.

| Request | Example | What happens |
|---|---|---|
| Reminder | "Remind me to call Sara at 5" · «ذكّرني أتصل بسارة الساعة 5» | Saved at once, with Undo and Edit. A missing or unclear time is asked for. |
| Note | "Make a note to buy milk" · «سجلي ملاحظة شراء الحليب» | Saved at once, with Undo and Edit. |
| Open an app | "Open YouTube" · «افتح يوتيوب» | One **Open** button. Up to four are offered when several apps match. |
| Open a website | "Open example.org" | One **Open** button. HTTPS only. |
| See the list | "Show my notes" · «اعرض تذكيراتي» | Opens **Notes & reminders**, also in the conversation drawer. |

## Parts

- `action_request.dart` reads the message with fixed patterns, on the phone. Everything else is ordinary chat, including "open" followed by something that is not an installed app. "Just chat" on a card that needs an answer sends the message to the chat instead.
- `action_card.dart` holds one request in the chat. Cards last until another conversation is opened or the user signs out. The saved items stay.
- `action_list_screen.dart` lists, edits and deletes saved items.
- `action_engine.dart` owns one account's notes and reminder titles and calls Android. Changes run one at a time.

## Times

"At 5" with no am or pm means 5 PM. Hours from 7 to 11 mean the next one today, or the morning when another day is named. The card always shows the exact result. "By 5pm", "before Friday", two times in one message, or a time already past are asked about. Repeating reminders are not supported and the card says so. A reminder can be up to a year away.

## Storage and delivery

Notes and reminder titles are kept in one encrypted snapshot per account, using the action store's own Android Keystore key. The native scheduler keeps the account ID, reminder ID, time, locale and status in the app's private storage, and uses an immutable PendingIntent for each reminder. It also keeps the title until the reminder is shown or cancelled, because the notification must work while the app is closed. It drops the oldest finished rows when its 150-row limit is reached.

The notification shows the title. A lock screen set to hide private content shows only "Avenelle reminder". Reminders saved before titles were kept there show the generic text until they are edited.

Reminders use exact alarms when Android allows them. Newer Android versions can withhold this permission. The reminder is then still set, may arrive a few minutes late, and the app offers **Allow exact time**, which opens the Android setting. Granting it rearms pending reminders. Reboot and process start also rearm them. Force-stop, vendor background restrictions and delayed reboot broadcasts can still postpone delivery until the next launch. [Android alarm timing](https://developer.android.com/develop/background-work/services/alarms)

A card says a reminder is saved only after Android accepts the alarm. If the answer never arrives, the card says so, and trying again reuses the same reminder ID instead of adding a second one.
