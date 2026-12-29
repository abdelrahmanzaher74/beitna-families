# Beitna for Families

[العربية](README.ar.md)

**Beitna** ("our home") is an Arabic family app that measures success by how often the family sits down together, not by screen time. The Android app is built with Flutter, and the server is plain Python with no third-party packages.

<a href="https://abdelrahmanzaher74.github.io/beitna/"><img src="docs/watch-video.svg" height="48" alt="Watch the video"></a>

![Home, Mum's corner and the children's overview](docs/shots/home.png)

![Map and zones, the child's own location page, and a son's corner](docs/shots/location.png)

The family in the screenshots is made up. It comes from `server/demo.py`.

## Features

- **Together:** who is coming to lunch, a daily question whose answers stay hidden until you answer, outings with a vote, reminders to call grandparents, and shared memories
- **The home:** money, groceries, the fridge, chores and appointments, plus sections each family builds from templates
- **A corner for everyone:** Mum, Dad and each child get their own tools, such as the weekly menu, permission to go out, pocket money, points and rewards
- **Children's location, by consent:** only the child can switch it on, from their own phone, and only Mum and Dad can see it. They get an alert when the child leaves a zone
- **Phone-free hour:** the app goes quiet until the family is done
- **Invite codes, roles and permissions** for every member and section

## How it works

- **One database file per family.** Accounts live in their own SQLite file, and family code never opens another family's file
- **Notifications carry no content.** Firebase only wakes the phone, which then fetches the text from the server
- **Small server.** Python standard library only: `http.server` on a laptop, WSGI on a host, `scrypt` for passwords
- **Daily backups,** each one restored as a check before it is kept
- **Admin page** for accounts and server health. It shows no family messages, photos, spending or location, and families are notified of any change made to their accounts

## Project structure

```
app/          Flutter app (Arabic, right to left)
├── lib/      Screens, design system (look.dart) and the house front (front.dart)
├── android/  Kotlin foreground service for location
└── test/     Tests that tap the buttons on every screen
server/       Python server, admin page and tests
docs/         Product plan and hosting guide (Arabic)
```

## Run it

The server has nothing to install beyond Python itself, and has been run on Python 3.13 and 3.14. The app needs a Flutter version that includes Dart 3.13.1 or later.

```bash
git clone https://github.com/abdelrahmanzaher74/beitna-families.git
cd beitna-families/server
python server.py            # http://127.0.0.1:8770
python server.py --lan      # also open to phones on the same Wi-Fi

cd ../app
flutter pub get
flutter build apk --release --no-shrink
```

Without a server address, the build asks for one when it opens. The [hosting guide](docs/HOSTING.md) covers putting it online and adding Firebase.

## Tests

```bash
cd server && python run_tests.py    # 154 server tests
cd app && flutter test              # needs Python too: some tests run against the real server
```

## Status

In a private trial. Background location and instant notifications still need testing on real phones, and the privacy page is a draft.

## Credits

Fonts: Almarai and Rakkas, under the SIL Open Font License 1.1. Map data: © OpenStreetMap contributors.
