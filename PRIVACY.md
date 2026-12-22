# Privacy Policy — Edge / OpenStrap

_Last updated: December 22, 2026_

Edge ("the App") is an independent, open-source project. It is not affiliated
with, sponsored by, or endorsed by WHOOP, Inc.

**How the App is distributed**
This copy of the App, EmmaFit, is given out privately through Apple's
TestFlight. There is no public App Store or Play Store build of it, and
nothing in this policy depends on which channel you installed from. If that
changes, this policy changes with it.

**We do not collect your health data**
Your health information is processed and stored entirely on your device. We do
not upload it, we do not operate a backend that receives it, and we never see
it — *unless you explicitly switch on health data contribution, or separately
enable AI Coach or Health app integration, described below, which send specific
data to services you configure, or attach your database to an issue report.
In an EmmaFit build there are two more, both described below: the private
backup, which copies your band data to the real Harry's private database once
you have said yes to it, and Harry, the AI coach, who is on unless you switch
him off. When you open him he sends a short summary of your band data so he
can greet you, and when you send him a message he sends that message and the
band data needed to answer it. Nothing is sent before you open him.*

Health data contribution is **off by default**, and it is off unless you turn
it on yourself in Settings › Privacy › "Contribute my health data". When it is
on, and only then, the App uploads a compressed copy of its **entire local
database** — every derived day and every raw sensor row from the band — at most
once a day, and only while you are on Wi-Fi and charging. It is used to improve
the App's algorithms. Our server keeps only the most recent copy per device.

You can switch it off at any time from the same row, and nothing further is
uploaded from that moment. The App will then tell you the date of the last
upload that did happen, because switching a thing off does not un-send what was
already sent.

Edge is open source, and this feature sits behind a compile-time flag
(`kHealthDataContributionEnabled`, see `lib/telemetry/health_uploader.dart`).
An independent developer can enable it in their *own*, separately-built copy
pointed at a backend of their own choosing. That is their software and their
responsibility; it is not covered by this policy.

**Private backup (EmmaFit builds only, optional)**

EmmaFit can keep a private copy of the band data in a database run by
the real Harry, the person who built this copy of the app for you. It is
**off until you say yes**: the app asks once, after the band is paired, and
the backup sends nothing before you tap "Yes, back up". (The AI coach, below,
is separate; if you use him first, he makes the anonymous sign-in the backup
would otherwise make.) A build made
without the backup's settings cannot send anything at all, and Settings
says "Backup isn't set up in this build".

- **What is sent:** heart rate as one averaged reading per minute (never
  the second-by-second data); each day's stored result as the app holds it
  (sleep score, sleep duration, need and stages, recovery, strain, stress,
  resting heart rate, HRV, breathing rate, skin temperature, calories, steps,
  the charts for that day, and why anything was "not measured"); each sleep
  and nap, including a correction such as "Not sleep"; each workout's type,
  times, duration, strain, heart rate, zones, calories, steps, cadence,
  heart-rate recovery, effort rating and VO2max estimate; and one line per
  backup run with the app version, iOS version, band battery, last sync
  time, how much was sent and any error text from the sync.
- **What is never sent:** your name or profile details, GPS routes or any
  location, journal entries, food, medication, cycle tracking, ECG
  readings, anything imported from Apple Health, anything from the AI
  coach, workout titles, and workouts you marked private.
- **Steps from your iPhone:** EmmaFit counts steps with your iPhone's own
  motion sensor (iOS asks you to allow Motion & Fitness), not Apple Health.
  The sensor's readings stay on the phone; each day's step total goes in
  the private backup as part of that day's result, listed above. Settings →
  "Count steps with my iPhone" turns it off.
- **Who can see it:** only the real Harry. The app signs in with an anonymous
  account that holds no name or email, and the database only lets that
  account write its own rows.
- **Turning it off:** Me → Band & data → Private backup. Off stops uploads
  straight away. It does not delete what was already sent; ask the real
  Harry to delete it and he will.
- Your yes belongs to this phone. Restoring a phone backup on another
  phone does not turn the private backup on there; you are asked again.
- It runs in the background after a band sync and when the app opens, and
  skips quietly when there is no internet.

**Harry, the AI coach (EmmaFit builds only)**

EmmaFit has an AI coach called Harry. He is an AI, not the real Harry who
built this copy of the app. A round blue "H" button sits in the bottom
corner of Today. Tapping it opens Harry in a sheet over Today: a short
greeting about your day, three suggested questions, and a box to ask your
own. The first time, a small note above the greeting says he is an AI and
where your messages go; it stays until you tap "Got it" and blocks nothing.
The sheet's "..." menu has New chat, Past chats, Delete chats and About
Harry, which opens his page in Settings (Settings › Privacy ›
"Harry (AI coach)") with his on/off switch and "Delete Harry's chats". While
he is switched off the button is hidden.

- **When anything is sent:** when you open Harry, when you send him a
  message, and when you tap a thumb. Opening him counts: the first time you
  open him each day, the app sends a summary of today and the seven most
  recent days your band recorded before it, so he can write the greeting.
  After that the day's greeting is kept on the phone, and opening him again
  that day sends nothing (unless the greeting failed, in which case opening
  him tries once more). If the app has no band data at all, he says so
  himself and nothing is sent. A thumbs up or down sends only "up" or
  "down". Never when the app starts, never in the background, never before
  your first tap on his button, and never while Harry is switched off. He
  is on by default and has his own on/off switch in Settings › Privacy ›
  "Harry (AI coach)", separate from the private backup's: neither changes
  the other. Off stops all sending at once and keeps your chats on this
  phone until you delete them.
- **What is sent:** for the greeting, the summary above (recovery, strain
  and sleep for today, and each day's band figures for those seven days).
  For a question, your messages in that chat and the band data needed to
  answer them (sleep, heart rate, HRV, recovery, strain, breathing rate, skin
  temperature, stress, steps, calories and workouts). It goes to the real
  Harry's private server, which passes it to Anthropic, the company that
  makes the AI, to write the reply. Both the summary and each message
  carry your phone's date, time and time zone, so he knows what "today" and
  "last night" mean. Anthropic normally deletes them within
  30 days, unless they're flagged for safety or the law requires keeping
  them.
- **What the app never adds:** your name, location, food, medication,
  journal, cycle tracking, ECG readings, calendar, weather, anything
  imported from Apple Health, and the details of workouts you marked
  private or have not finished. Day totals such as strain and calories
  still include those workouts. Anything you type yourself is sent as you
  typed it.
- **Signing in:** Harry uses the same anonymous account as the private
  backup, with no name or email. If the backup is off, that account is
  made the first time you use Harry.
- **Your chats stay on this phone.** They are not in the private backup,
  not in an export, and are left out of iPhone and iCloud backups, so they
  do not move to a new phone. The real Harry cannot read them: his server
  keeps only counts (questions, amount of text, cost, errors, thumbs up or
  down).
  "Delete Harry's chats" on his Settings page, and "Delete chats" in the
  sheet's menu, ask the same question and delete every chat and today's
  greeting from this phone, whether he is on or off. An open sheet clears
  at once, and an answer still on its way is neither shown nor saved. "Reset all
  data" deletes them too. Neither can delete what was already sent to
  Anthropic.
- **What he shows:** text, simple bold and lists, and charts drawn on the
  phone. An answer cannot load a picture or open a link.
- Harry can be wrong and is not a doctor.

**Anonymous diagnostics**
Aside from the optional, user-initiated things described here, the App sends
basic crash/error and performance monitoring off your device, via Firebase
(Google) — Crashlytics, Performance Monitoring, and Analytics. This is **off by
default**: nothing is collected until you turn it on in Settings › Privacy ›
"Crash reports", and turning it back off stops any further collection
immediately. It never includes your health data — only crash reports, basic
device info (OS/model/app version), your phone's and band's battery level,
whether the band is connected, and coarse performance timing. It does not
include the band's serial number or any other hardware identifier. This data is
handled under Firebase's own privacy and security practices, not a system we
built or operate ourselves — see Google's Firebase privacy & security
documentation: https://firebase.google.com/support/privacy.

**Issue reports**
Settings › Privacy › "Report an issue" lets you send us a problem report. Nothing
is sent until you tap Create ticket, and the screen lists every file in the report
before you do. A report holds your title and description, the app and phone
details (app version, phone model, system version, language, time zone and a
random install ID), your paired band and sensors with their battery and last
sync, the app's recent sync log and error records, and a screenshot if you add
one. It contains no health data unless you switch on "Include the last 2 weeks
of health data" or the screenshot you add shows some. That option is off every time and attaches a copy of your database
cut down to the last 14 days of health data (your sleep, heart rate and other
health data), plus your daily scores and settings. If that would make the
report too big to upload (the limit is 95 MB), the second-by-second data
covers fewer days (7, 3 or 1) and everything else keeps 14. A separate switch, "Full
health database (share locally only)", also off every time, puts your whole
database in the report instead; it turns Create ticket off, so the full
database is never uploaded and only goes where you send it with "Share
locally".

The report is encrypted on your phone before it leaves, with a key only the
maintainers hold, so the service that stores it cannot read it. It is stored
on Cloudflare. A report is deleted after 30 days, or after 14 days if it
includes health data. The report's ID, your install ID, category, title, description, app version,
platform, system version, phone model, and whether a database or screenshot is
attached (and how many days of second-by-second data the database covers) are kept unencrypted so we can track it, and that record is deleted
after 90 days. You can delete a report sooner at any time from "My reports" on the same
screen. "Share locally" hands the report to your phone's share sheet and uploads nothing; that ZIP is not encrypted.

**Update checks**
EmmaFit comes through TestFlight, and TestFlight is what tells you about a
new version and installs it. This copy makes no update check of its own: the
check below is left out when EmmaFit is built, so no such request is made and
Settings has no "Check for updates" switch.

The check exists for copies of the App handed out outside an app store
(an Android file installed by hand), and only when the person building that
copy turns it on. Such a copy can check its release server for a newer
version and for any urgent notice. That check is a plain request for a small
file: it carries no health data, no account and no identifier, but like any
network request it discloses your IP address (and therefore your approximate
location) and the time you opened the App. It runs when the App starts and
when you bring it back to the foreground. In such a copy it is on by default,
because an app installed by hand has no store to tell you a security fix
exists, and Settings › Privacy › "Check for updates" turns it off.

**Barcode lookup for food logging**
The food log can read a barcode with the camera and fill in the nutrition
figures for you. Doing that means asking a database, so it is **on by
default**: what leaves is a number the manufacturer printed on the packet, and
nothing about you goes with it. Turn it off and the scan stops asking anybody
anything.

- **What is sent is the barcode.** It goes to openfoodfacts.org, the free and
  open food database. Nothing about you, your meals, your health or your device
  goes with it. Like any network request it discloses your IP address to them.
- **Only when you scan.** There is no background lookup, no batch and no
  pre-fetch. One barcode, one request, and only because you pointed the camera
  at a packet.
- **A barcode you have scanned before is answered from your own phone.** The
  App keeps a local copy of what it has fetched, so re-scanning the same packet
  asks nobody anything.
- **The camera reads digits and nothing else.** No photo is taken, stored or
  sent. Declining camera access leaves the rest of the food log working.
- **Everything still works with it off.** Typing the numbers off the pack was
  always the way in and still is.

You can turn it off at any time in Settings › Privacy › "Look barcodes up
online", and the App then makes no food-related network request at all.

Their data is contributed by the public, is licensed under the Open Database
License, and their own terms say it must not be used for medical purposes. So a
scanned figure is treated as something you typed rather than something the App
measured: anything that fails a basic plausibility check is left blank instead
of filled in, and every filled box is yours to edit before you save.

**Weather and air (optional)**
If you turn on "Weather and air" in Profile › Connected apps, the AI Coach can
look up the weather, air quality and pollen around your days, to check whether
something outside might explain a rough night or a low HRV.

- **Off by default**, and it needs location permission.
- **Only two things start a lookup.** The AI Coach, during a conversation you
  are having with it, deciding it needs the weather; and opening the summary of
  an outdoor workout that has a route and is less than 92 days old, which adds a
  line when it was hot or high. There is no background lookup and no schedule.
- **What is sent is a rounded location.** The App takes one coarse location
  reading on your phone, rounds it to one decimal place (about 11 km) and sends
  only that and a number of past days to Open-Meteo (open-meteo.com), a free
  weather service that needs no account or key. Nothing about you, your health
  or your device goes with it. Like any network request it discloses your IP
  address to them. For the workout line it is the route's start point, rounded
  the same way, and how many days ago the workout was. The route itself, the
  heart rate and everything else stay on the phone.
- **The answer goes to your AI Coach provider.** The daily weather figures are
  handed to the coach, so they reach the AI provider you configured, like any
  other coach reply. Your coordinates are not included.
- **For the coach, they stay in that conversation.** The figures become part of
  the chat, so they are saved with it on your phone and sent to your AI Coach
  provider again with later messages in the same conversation, like anything
  else said in it.
- **The workout line stays on the summary.** It is not given to the coach and
  not saved: opening that summary again looks it up again.

Turn it off in the same place and the App makes no weather request at all.
Weather data by Open-Meteo.com (CC BY 4.0).

**Location and workout routes**
If you record a run, ride or walk, the App uses your device's location to draw
that workout's route. This is the most sensitive permission the App asks for,
so to be specific about it:

- **Only during a workout, or for a weather lookup you switched on.** Location
  is read while a run, ride or walk is actively recording, and it stops the
  moment you finish. The one other read is the weather lookup described under
  "Weather and air" above: off by default, one coarse reading, only while you
  are using the AI Coach. The heat line on a workout summary reads no new
  location, it uses the start point already saved in that workout's route. The
  App never reads your location in the background at any other time.
- **We never ask for "always" access.** The App requests *while-in-use*
  location only. Recording does continue while your screen is locked or you
  switch apps — otherwise a workout would stop being recorded the moment you
  put your phone in your pocket — but that is scoped to the active workout, not
  a standing permission to follow you.
- **It is visible while it happens.** On iOS the system's blue location
  indicator is shown for the whole time the App is reading location in the
  background. On Android the workout runs as a foreground service with a
  visible, persistent notification.
- **The App never sends your routes anywhere.** A route is written to a local
  database table on your phone and nowhere else. The one thing taken from it is
  the start point, rounded to about 11 km, which goes to the weather service
  when you have turned on "Weather and air" and open that workout, and nothing
  else of the route leaves. We do not upload it, it is not
  included in anonymous diagnostics, and it is not sent to your AI Coach
  provider — the coach is technically prevented from reading route data, not
  merely asked not to.
- **No map tiles are fetched.** A route is drawn on your phone from your own
  points, against no basemap. The App does not contact a tile provider, so
  opening a route tells nobody which part of the world you are looking at.
- **The exceptions are the ones you start.** If you tap Share on a workout, the
  image you are shown includes a picture of your route, and whatever you send it
  to receives it. If you are signed in to intervals.icu and tap upload on a
  workout, the TCX file it sends includes the route. Either is your choice, you
  start it, and it goes where you send it — not to us.
- **You can delete it.** Deleting a workout deletes its route with it, and
  uninstalling the App removes all of it immediately.

You can decline or revoke location access at any time in your device settings.
The App still records the workout — heart rate, duration, strain and the rest —
it simply has no map for it.

**Optional, user-initiated integrations**
If you choose to enable them, the App can also send data to services *you*
configure:
- **AI Coach** — if you enable this feature and supply your own API key,
  summaries of your data are sent to the AI provider you configure (by
  default, OpenAI) to generate coaching responses. Off by default and
  requires your own API key, or signing in with ChatGPT (Plus or Pro), in
  which case the same data goes to OpenAI under your ChatGPT account and your
  ChatGPT data controls, including model-training settings, may apply to it.
  Check them in ChatGPT settings. The sign-in tokens are kept in the device
  keychain/keystore and sent only to OpenAI.
- **Health app integration** — if you enable it, the App can write derived
  daily metrics to Apple Health or Google Health Connect, which are controlled
  by your device's own OS-level health app, not by us. The App can also *read*
  from that same health app when you tap an import — your height, weight, date
  of birth and sex, your resting heart rate, blood pressure, blood glucose and
  body temperature readings, and your workouts and their routes. Every import
  is something you start by hand, never a background sync, and what it reads
  stays on your device: reading from your health app sends nothing anywhere.
- **OpenRouter sign-in** — you can sign in at openrouter.ai instead of pasting
  an AI Coach key. The sign-in happens in your browser; OpenRouter hands the App
  a key for your own OpenRouter account, which is kept in the device
  keychain/keystore and sent only to OpenRouter. Coach requests then go to
  OpenRouter like any other provider you configure.
- **intervals.icu** — if you sign in (with an API key or the intervals.icu
  sign-in), the App sends your daily resting heart rate, HRV, sleep duration,
  readiness, SpO2, respiration and steps for the last two days to your
  intervals.icu account, after an analysis, about once an hour at most while the App stays open
  (closing and reopening it can send sooner). A figure a
  day doesn't have is left out. This runs on its own once you are signed in;
  "Stop sending automatically" in Profile › Connected apps turns it off, and
  signing out removes the credential from the device. A single workout is sent
  only when you tap upload on it, as a TCX file with its times, heart rate and,
  if it has one, its route. The credential is kept in the device
  keychain/keystore and sent only to intervals.icu.
- **Philips Hue** — the App talks to your Hue bridge over your local network to
  set wake-up light schedules, with the bridge's certificate pinned the first
  time. No cloud account. To find the bridge the App can ask Philips' discovery
  service (discovery.meethue.com), which sees your IP address and answers with
  the bridge addresses on your network; you can type the bridge address in
  instead.
- **Calendar** — if you switch it on, the AI Coach can read event titles,
  times and the name of the calendar each one is in from the calendars already on your phone, to weigh tomorrow's plans
  against your recovery, and add an event you approve. Those details reach your
  AI Coach provider like any other coach input. The App asks for calendar
  access when you turn it on.
- **Strava** — there is no Strava connection. Sharing a workout to Strava saves
  a GPX file and opens Strava's own upload page in your browser, where you pick
  the file. The App sends nothing to Strava.

**What we don't do**
We do not sell your data. We do not send your health data to WHOOP, Inc. or
any advertising network. We do not require a WHOOP account or credentials to
use the App. We do not operate a backend that stores your health data, except an issue
report you choose to send with your database attached (see Issue reports).
In an EmmaFit build, the private backup you said yes to is stored in the real
Harry's private database (see Private backup) and goes to nobody else. When
you open Harry, the AI coach, or send him a message, a summary of your band
data, your messages and the band data needed to answer them go through the
real Harry's private server to Anthropic (see Harry, the AI coach); that
server keeps only counts. Neither goes to
OpenStrap or WHOOP.

**Your controls**
Every one of these is a row in Settings › Privacy, and each takes effect the
moment you tap it:
- **Crash reports** — off by default; turning it off stops any further
  collection immediately.
- **Contribute my health data** — off by default; turning it off stops any
  further upload immediately, and the App tells you when the last one was.
- **Check for updates** — only in a copy installed by hand that has the
  check built in (not EmmaFit, see Update checks); turning it off stops the
  App making any network request of its own accord.
- **Look barcodes up online** — on by default; turning it off stops any
  further lookup immediately, and the food log keeps working by hand.

You can also disable AI Coach or Health app integration at any time in Settings
if you'd previously turned them on. In an EmmaFit build, the private backup
has its own switch: Me → Band & data → Private backup. Harry, the AI coach,
has his: Settings › Privacy › "Harry (AI coach)". It is on by default, off
stops all sending at once, and the same page has "Delete Harry's chats".

**Getting your data out, and deleting it**
Settings › Your data exports everything the App holds: your derived days,
workouts, sleep, journal, lab results, meals, medication, habits, breathing
sessions and logged sets as spreadsheets, and the complete database as a single
file. The same screen can take a scheduled local copy, and restore one.

Settings › "Reset all data" deletes everything on the device: every table in
the database, every preference, any AI key you stored, the home-screen widget's
copy of your numbers, and every scheduled reminder. The dialog lists what it
covers. It is not reversible and the band cannot re-send history it has already
handed over, so export first if you want a copy. It does not delete a copy
already in the private backup, or messages already sent to Anthropic for
Harry, the AI coach.

Uninstalling the App deletes all of your locally stored data immediately.
That's the whole picture *unless* you had separately enabled one of the
optional integrations above — in that case, uninstalling stops the App from
sending anything further, but does not reach back and delete data already
sent:
- Anonymous diagnostics already sent to Firebase are retained and governed by
  Firebase's own practices (linked above), not by us.
- Data already sent to your configured AI Coach provider (e.g. OpenAI) is
  retained and governed by that provider's own policies, not by us.
- Metrics already written to Apple Health or Google Health Connect are
  retained and governed by that platform's own data controls, not by us —
  manage or delete them from that app directly.
- In an EmmaFit build, the copy already in the private backup stays in
  the real Harry's private database until you ask him to delete it.
- In an EmmaFit build, messages already sent to Anthropic for Harry, the AI
  coach, are normally deleted by Anthropic within 30 days, unless they're
  flagged for safety or the law requires keeping them.

**Children**
This App is not directed to children under 13 (or the relevant age of digital
consent in your jurisdiction) and we do not knowingly collect data from them.

**Changes**
We may update this policy; material changes will be reflected here with an
updated date.

**Contact**
Questions about this policy: this copy's page on GitHub is
https://github.com/hazzap1928/Whoop.
