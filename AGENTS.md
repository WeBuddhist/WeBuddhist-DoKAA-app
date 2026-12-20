# AGENTS.md

Rules for AI coding tools in this repo.

## What this repo is
The WeBuddhist app, in Flutter, and the mother app for community apps. A community app is a copy of this repo for one community, with its own name, look and features, and it pulls changes from `develop`.

## Run and check
- The Flutter version is pinned in `.fvmrc`. With fvm, use `fvm flutter` and `fvm dart`.
- Run an app on the testing server: `flutter run --flavor prod -t lib/main_staging.dart --dart-define-from-file=brand/<app>/brand.json`. Without the flag, the app is WeBuddhist.
- The checks CI runs, in order:
  ```sh
  flutter pub get --enforce-lockfile
  dart run tool/generate_tolgee_bridge.dart --check
  dart run tool/tolgee_sync.dart doctor
  flutter analyze --no-fatal-infos --no-fatal-warnings
  flutter test
  flutter test --dart-define-from-file=brand/webuddhist/brand.json test/core/brand/
  flutter test --dart-define-from-file=brand/template/brand.json test/core/brand/
  ```
- `dart run tool/brand.dart doctor <app>` checks a brand folder and this computer's setup for it.

## Branches and commits
- In the mother app, branch from `develop` and open pull requests to `develop`. Never push to `develop` or `main`.
- In a community app, work on `main`.
- Conventional Commits with a scope: `feat(brand): …`, `fix(reader): …`.

## Brands
- An app's name, package name, look, languages and feature switches live only in `brand/<app>/brand.json`, read through `lib/core/brand/brand.dart`. Don't write them anywhere else. `brand/README.md` lists every key.
- A brand's images live in its folder: the app icon in `brand/<app>/icon/` (regenerate with `dart run flutter_launcher_icons -f brand/<app>/flutter_launcher_icons.yaml`), and a community app's logo and other images in `brand/<app>/assets/`.
- A new feature built in a community app goes behind a new `BRAND_FEATURE_*` switch, added to every `brand.json` and to `brand.dart`, and off in `brand/webuddhist/` and `brand/template/`. Then it can go to the mother app without changing WeBuddhist.
- A switch removes only the feature's ways in: its tabs, buttons, tiles, rows and feed sections. A link into a feature that's off opens Home. No user ever sees a "not available" screen.

## Translations
Every app shares one Tolgee project. Add new keys as `docs/tolgee.md` says, and leave the wording of existing keys to the mother app.

## Secrets
Never print, paste or commit the values in `.env*` files. Name keys only.

## More
- [brand/README.md](brand/README.md): brand keys and switches
- [docs/tolgee.md](docs/tolgee.md): translations
- [docs/README.md](docs/README.md): the documentation hub
