# Testing

Two kinds of tests:

| Kind | Where | Runs | Command |
|---|---|---|---|
| Unit and widget tests | `test/` | In CI on every PR | `flutter test` |
| Integration tests (the real app on the iOS Simulator) | `integration_test/` | By hand before a release | `ci/scripts/e2e.sh` |

This page is about the integration tests. The guide they were built from is
[docs/implementation/BUTTON_CRAWLER_TEST.md](docs/implementation/BUTTON_CRAWLER_TEST.md)
(issue #1196).

## Run them

There are two servers the tests can use. Each has its own settings file:

| Server | Settings file | API it talks to | `--env` |
|---|---|---|---|
| **test** (default) | `.env.staging` | `test.api.webuddhist.com` | `--env test`, or leave it out |
| **dev** | `.env.dev` | `dev.api.webuddhist.com` | `--env dev` |
| production | — | — | not possible: the script and the tests both refuse it |

The test server's file is called `.env.staging` for historical reasons; the
server itself is "test" (it is what the testing TestFlight build uses).

### Before the first run (once)

1. macOS with Xcode and at least one iOS Simulator
   (`xcrun simctl list devices available` lists them). Use an **iOS 26 or
   newer** simulator, such as the default iPhone 17 Pro Max: built with Xcode
   27, the app stops at launch on iOS 18 (`flutter_inappwebview_ios` needs
   `libswiftWebKit.dylib`, which iOS 18 doesn't have). The run then waits
   after "Xcode build done" and never ends; the crash report is in
   `~/Library/Logs/DiagnosticReports/Runner-*.ips`.
2. The Flutter version in `pubspec.yaml` (`environment: flutter:`) or newer:
   `flutter --version`. An older Flutter fails at `flutter pub get`.
3. `flutter pub get` in the repository root.
4. The settings file for the server you want, in the repository root:
   `.env.staging` for test, `.env.dev` for dev. They are not in git; if you
   can run the app against that server (`flutter run --flavor prod -t lib/main_staging.dart`
   or `--flavor prod -t lib/main_dev.dart`), you already have it. Otherwise ask a teammate
   for it. Its `BASE_API_URL` must point at the API in the table above, or
   the tests stop at once. The app bundles `.env.dev`, `.env.staging` and
   `.env.prod` (see `pubspec.yaml` assets), so the build needs all three in
   the repository root, even though a run only reads one of them.

### On the test server

From the repository root:

```sh
# Smoke test, session store + guest crawler (what to run before a release)
ci/scripts/e2e.sh

# The guest crawler only
ci/scripts/e2e.sh integration_test/crawler_guest_test.dart

# The smoke test only (about a minute: checks the setup works)
ci/scripts/e2e.sh integration_test/smoke_test.dart
```

`--env test` is the default, so it can be left out. Results go to
`build/e2e/<timestamp>-test/`.

### On the dev server

The same commands with `--env dev`:

```sh
# Smoke test, session store + guest crawler
ci/scripts/e2e.sh --env dev

# The guest crawler only
ci/scripts/e2e.sh --env dev integration_test/crawler_guest_test.dart

# The smoke test only
ci/scripts/e2e.sh --env dev integration_test/smoke_test.dart
```

Results go to `build/e2e/<timestamp>-dev/`. Dev data is less complete than
test (e.g. missing ambient sounds), so a failure there may be the data, not
the app: check it on test before filing a bug.

### Not on production

There is no `--env prod`. `ci/scripts/e2e.sh --env prod` stops with "the
tests never run against production", and the tests themselves refuse any API
other than `test.api` or `dev.api`. The crawler taps everything; one wrong
skip could change real data.

### Which server to use when

| Situation | Server |
|---|---|
| Before a release, or checking a PR | test |
| Checking the app against a backend change not yet on test | dev |

### Check which server a run used

- The script's first line says it: `server: dev (.env.dev)  device: ...`
- The results folder ends in `-test` or `-dev`.
- In `smoke_test.log` the test is named `test server, ...` or `dev server, ...`.

### More options

| Option | Default | Meaning |
|---|---|---|
| `--env test\|dev` | `test` | Which server (see above). |
| `--device <name or UDID>` | `iPhone 17 Pro Max` | Which simulator. Use one nobody else is using: the tests take it over. |
| `--out <dir>` | `build/e2e` | Where results go. |
| test files | smoke, session store, guest crawler | Which tests to run, any number. |

Options can be combined, in any order before the test files:

```sh
ci/scripts/e2e.sh --env dev --device "iPhone 17" integration_test/crawler_guest_test.dart
```

### How long it takes

The first run builds the app (several minutes). After that the smoke test
takes about a minute and the guest crawl 10 to 20 minutes. Leave the
simulator alone while it runs.

### Results

Results go to `build/e2e/<timestamp>-<env>/`:

- `report.md`: the crawler's coverage table and lists (see below)
- `shots/`: a screenshot of every screen and every page a tap opened
- `<test>.log`: the full output of each test

The script exits 0 only if every test passed.

## What they cover

| Test | What it checks |
|---|---|
| `smoke_test.dart` | The app talks to the chosen server (not production), analytics are off, and a fresh install starts up to onboarding. |
| `session_store_device_test.dart` | The login store on the simulator's real Keychain, with the options the app ships with (card #1374): each server (prod, testing, dev) keeps its own login, so switching between TestFlight and store builds keeps both; a testing login an older build left in prod's entry is moved, not deleted; signing out on one build leaves the other signed in. No server needed. It removes the logins it touches, so don't run it between the two reinstall tests. |
| `reinstall_1_sign_in_test.dart`, then `reinstall_2_still_signed_in_test.dart` | Deleting and reinstalling the app on iOS keeps the login (card #1374). Part 1 enters as a guest on a fresh install and checks the session is saved under its server's entry. Flutter's test runner uninstalls the app after each run, so part 2 starts as after a reinstall: the Keychain kept, preferences gone. It must land on the main tabs with the same session. Always run the two together, part 1 first: `ci/scripts/e2e.sh integration_test/reinstall_1_sign_in_test.dart integration_test/reinstall_2_still_signed_in_test.dart`. Not in the default run yet: part 2 fails, because a guest's flag lives in the preferences, so after a reinstall the guest comes back as a full account and is sent to onboarding (card #1380). |
| `crawler_guest_test.dart` | As a guest (it types a name in the "What should we call you?" sheet): opens the tabs (Home, Learn when `LEARN_TAB_ENABLED` is on, Practice, Connect, Me), a plan as a guest opens one (the plan's day preview, then each of its tasks, with the audio player's buttons when a task has audio; seeking is covered by `plan_audio_player_bar_test.dart`), and 13 screens a guest can reach (Settings, About, Legal, Terms, Privacy, Notification settings, My practices, Bookmarks, Poems, Community feed, Group events, Calendar, Practice explore), and taps every enabled button, switch, chip and list row on each. It never taps Enroll, Add to routine, Like or Save. The Learn tab reads the reels API: with the local `.env.staging` start `tool/reels_mock` first (see its README). |

A signed-in crawl (Chats, Groups, Mala, Timers, Profile...) is not written yet. It
needs a dedicated test account on the test server and a Firebase test phone
number to sign in with.

## Safety

- The tests load `.env.staging` (or `.env.dev` with `--env dev`) and fail at
  once if it points at production.
- PostHog, Clarity and Crashlytics are switched off for the run, so test taps
  are not counted as real use.
- Every run starts from a fresh install: preferences, keychain and Hive boxes
  are wiped first. The one exception is `reinstall_2_still_signed_in_test.dart`,
  which keeps what `reinstall_1_sign_in_test.dart` left in the Keychain.
- Native sheets never open: the share sheet, links (Safari, App Store),
  notification and other permission prompts are answered by fakes in
  `integration_test/support/harness.dart`.
- The crawler never taps sign-in, sign-out, delete, reset, join, leave,
  invite, send, post, report or block buttons (`defaultSkip` in
  `integration_test/support/crawler.dart`). Dialogs and sheets a tap opens are
  closed again, never tapped inside.

## Reading the report

```
| Screen | Tapped | Route | Changed | Sound | No change | Errors |
```

Each tap gets one outcome:

| Outcome | Meaning | Fails the test? |
|---|---|---|
| Route | A page, dialog or sheet opened (screenshot taken, then closed). | No |
| Changed | Something on the screen changed (text, toggle, selection). | No |
| Sound | Not detected yet; taps that only play audio show as No change. | No |
| No change | Nothing visible happened. | No, listed for review |
| Errors | An exception or a layout overflow. | **Yes** |

Under the table:

- **Taps with no observable effect**: each is either a dead button (file
  it) or an effect the crawler can't see, such as audio or haptics.
- **Errors**: fix the app, or file an issue. Change the crawler only when it
  misreads the screen, and say why in the commit.

Buttons without a label show as `(GestureDetector 48x48 at 12,640)`. Give
them a `tooltip:` or `Semantics(label:)`: that makes the app accessible and
the report readable.

## Adding to it

- A new screen for guests: add its route to `guestScreens` in
  `crawler_guest_test.dart`. Leave out login-only screens
  (`AppRoutes.guestBlockedRoutes` and the like): a guest is sent Home there.
- A button the crawler must never tap: add its label to `defaultSkip`, or
  better a `Key` to `defaultSkipKeys`, with a comment saying why.
- Keep `support/crawler.dart` generic; screens and skips for one test belong
  in that test file.
