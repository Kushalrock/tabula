# Tabula Android app

The Flutter app: offline-first capture and the full money picture on the phone. It works signed in to a Tabula
server (synced with the website) or on its own ("Just this phone", no server). See the main
[README](../README.md) and [docs/SETUP.md](../docs/SETUP.md).

## Run

```sh
flutter pub get
flutter run                     # from the emulator, a dev server is at http://10.0.2.2:8788
flutter build apk --release     # build/app/outputs/flutter-apk/app-release.apk
```

Release builds only connect to `https://` servers. The release build is signed with the debug key until you add
your own signing config in `android/app/build.gradle.kts`.

## Check

```sh
flutter analyze                 # must be clean
flutter test                    # Dart copies against spec/cases, plus a sync test against :8788 if running
dart run build_runner build     # after changing lib/data/db.dart
```

## Layout

```
lib/data/      store (drift records table + sync engine), session, reports, backups, jobs, message reading
lib/shared/    Dart copies of shared/src (planning maths, money, quick add, message reader); keep in step
lib/schema/    generated from schema/src/entities.ts by `bun run gen`; never edit by hand
lib/native/    bridge.dart ↔ Kotlin in android/ (SMS, notifications, edge handle, tile, widget, UPI, NFC)
lib/ui/        screens and widgets
test/          spec-case tests and behaviour tests
```

Anything in `lib/shared/` has a TypeScript twin in `shared/src`; change both in the same commit and add a case in
`spec/cases/` (see [AGENTS.md](../AGENTS.md)).
