# Third-party notices

Tabula itself is licensed under the GNU General Public License v3.0 (see [LICENSE](LICENSE)). This repository
also bundles the following third-party assets, which keep their own licences.

## Fonts

All three typefaces are licensed under the **SIL Open Font License, Version 1.1**. The full licence text is
in [licenses/OFL-1.1.txt](licenses/OFL-1.1.txt) and at <https://openfontlicense.org>. The fonts are
redistributed unmodified (the website copies are the per-subset WOFF/WOFF2 files published by Fontsource).

| Font | Copyright | Source | Bundled as |
| --- | --- | --- | --- |
| Geist | Copyright The Geist Project Authors | <https://github.com/vercel/geist-font> | `app/assets/fonts/Geist.ttf`, `web/public/fonts/geist-*.woff(2)` |
| Geist Mono | Copyright The Geist Project Authors | <https://github.com/vercel/geist-font> | `app/assets/fonts/GeistMono.ttf`, `web/public/fonts/geist-mono-*.woff(2)` |
| Instrument Serif | Copyright 2022 The Instrument Serif Project Authors | <https://github.com/Instrument/instrument-serif> | `app/assets/fonts/InstrumentSerif-*.ttf`, `web/public/fonts/instrument-serif-*.woff(2)` |

## Other assets

- The Tabula icon (`web/public/icon.svg`) and the Android launcher icons are part of Tabula and covered by the
  project licence.
- Bank message samples in `rules/` and all names, banks and amounts in tests, spec cases and screenshots
  are made up.

## Dependencies

Libraries installed by the package managers (npm/Bun packages listed in each `package.json`, Dart and
Flutter packages in `app/pubspec.yaml`, Gradle dependencies they pull in) are not vendored in this
repository and keep their own licences. Builds you distribute (the Docker image, the APK) include them;
check their licences when you redistribute. QR scanning uses `flutter_zxing` (MIT) with zxing-cpp (Apache-2.0); no Google ML Kit or Play
services are bundled.
