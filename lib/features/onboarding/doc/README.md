# Onboarding Feature

> **LLM context doc** — read this before changing anything under `lib/features/onboarding/`.

## Purpose

First run for everyone (WeBuddhist-app#1426). There is no login page before it: a new person is made a guest with a backend account while the splash is up (`AuthNotifier._beginFirstRun`), picks an event, a language and traditions, may say what to call them, and lands on the event's page.

## User-facing functionality

- PageView flow (`onboardingStepsFor`), two ways in:
  - **From the store:** Events → Language → Tradition → Name
  - **From an event's link** (`onboardingEventLinkProvider`): Language → Tradition → Name
  - No events at all: starts on Language. Someone who signs in from the first page has no Name step; a phone account gets the Profile step instead
- Nothing is saved before the last page. Its Continue (or Skip) runs `OnboardingWrapper._saveAll`: guest account if there is none yet, language to the account, event and space joined, traditions, name, `PUT /users/me/onboarding`. A failure keeps the person there with a message; what was saved is not sent again
- It ends on Home, which opens `pendingOnboardingLandingProvider` on top: the event's page, else a link opened before onboarding
- Name step (guests, optional): saved with `UserNotifier.saveProfile`. Skipped, the backend gives a made-up name ("Gentle Lotus"), which their own Me page shows. The app remembers that nobody chose it (`StorageKeys.guestNamePending`, `guestNeedsNameProvider`): Home greets without a name, and `ensureGuestNamed` asks before a comment, chat message or blessing request
- Links while onboarding is still to do are held by `OnboardingLinkGate`: an event link goes to `onboardingEventLinkProvider`, any other to `linkKeptForAfterOnboardingProvider`, which Home opens when onboarding did not lead to an event. An event link that arrives after onboarding is on screen is offered in `OnboardingInviteSheet`
- Profile step (phone accounts only): a phone account is created with a placeholder name (`AccountNames.placeholder`, "WeBuddhist User") and a generated username, so the user picks their own display name and username. Continue claims the username first (`PATCH /users/username`, a taken one shows suggestions), then saves the display name (`POST /users/info`). First and last name are sent back unchanged, unless they are still the placeholder: then they are taken from the display name (`UserNotifier.saveProfile`). Each successful save is recorded locally (`StorageKeys.onboardingProfileSaved`, scoped by user id) so a relaunch mid-save restores the fields and does not claim the username again. Accounts that already finished onboarding never see it
- Language step applies the UI locale + content language on the phone (`selectAppLanguage`, `syncAccount: false`). Checked to begin with (`preselectedLanguage`): the link's, the phone's if the event has it, the event's main one, English. The event's languages are listed first
- Tradition step: options from `GET /users/me/traditions/onboarding`; the event's `space_tradition` is checked to begin with. Saved at the end (`POST/DELETE /users/me/traditions`)
- Events step (`onboardingEventsProvider` → `GroupProfileRepository.getCurrentAndUpcomingEvents`): every public event of the next 30 days, featured or not, from v2 `GET /events?from_date&to_date&view=public&include_unjoined=true&include_unfollowed=true`, without `language` so titles come in every language. `OnboardingEvents.at` splits live from coming up and drops those over; it is worked out again at each build. Picking one only remembers it. "Log in" opens `LoginDrawer`
- On completion: save preferences locally, `PUT /users/me/onboarding` (`has_seen_onboarding: true`), call auth `markOnboardingCompleted()`, navigate home. The phone also remembers it (`StorageKeys.onboardingProgress`), so a new guest after a sign-out is not onboarded again
- The onboarding *step* no longer enrolls event plans. `EventEnrollmentService` (plan subscribe + routine time block) still lives here but is only used by `features/plans/presentation/plan_info.dart`; `kOnboardingEvents` is currently unreferenced

## Architecture

```
onboarding/
├── application/    notifiers + state (hooks_riverpod)
├── data/             local + remote datasources, models, repository
├── domain/           entities, repository, usecases
├── presentation/     providers, screens, widgets
└── onboarding.dart
```

**Application layer** holds notifiers separate from `presentation/providers/`.

## Key files

| Area | Files |
|------|-------|
| Flow host | `presentation/screens/onboarding_wrapper.dart` |
| State | `application/onboarding_notifier.dart`, `onboarding_state.dart` |
| Traditions | `application/tradition_selection_notifier.dart` |
| Completion | `OnboardingNotifier.submitPreferences()`, `data/repositories/onboarding_repository.dart` |
| Remote | `data/datasource/onboarding_remote_datasource.dart` (`/users/me/onboarding`, `/users/me/traditions*`) |
| Event enrollment (used by plans) | `application/event_enrollment_service.dart`, `presentation/providers/event_enrollment_providers.dart` |
| Analytics | `presentation/utils/onboarding_analytics.dart` |
| Barrel | `onboarding.dart` (not all screens exported) |

## State management

- `onboardingProvider` — preferences (**not** autoDispose). The page, event, language and name are kept by `OnboardingWrapper`
- `traditionSelectionProvider` — multi-select traditions (autoDispose)
- `traditionTagFilterProvider` — keep-alive; the signed-in user's library
  tags from `GET /traditions` (`library_tag_id`) joined to
  `GET /users/me/traditions` by code (`domain/tradition_tag_ids.dart`).
  Empty for guests, none/all selected, or a failed lookup. Stored in the
  screen cache per user so later launches have it synchronously; pending
  while auth boots. Invalidate it after traditions change (onboarding
  submit, profile edit do).
- Uses **hooks_riverpod** in application layer

## Data sources

- **Local:** SharedPreferences / local datasource (preferences; backend preference sync is still a TODO in the repository)
- **Remote:** onboarding status (`GET/PUT /users/me/onboarding`), tradition paths and user traditions, the public tradition catalogue (`GET /traditions`, no auth)

## Cross-feature dependencies

- **auth** — `markOnboardingCompleted()` when onboarding completes (no network round-trip)
- **locale** — `selectAppLanguage` on the language step
- **plans / practice / notifications** — only through `EventEnrollmentService` (consumed by plans)

## Notable patterns

- Completion updates auth flag locally first
- Event enrollment (when used) is best-effort/idempotent
- Barrel hides duplicate `OnboardingPreferences` name

---

## How to make changes (LLM playbook)

### Principles

1. **Completion must call auth `markOnboardingCompleted()`** — router depends on it.
2. **Event enrollment failures are logged, not blocking** — user still reaches home.
3. **Keep application notifiers in `application/`** — don't move to presentation without refactor.
4. Adding steps requires updating `OnboardingStep`, `onboardingStepsFor` and the wrapper's `_buildPage`; the wrapper derives page indices and progress-bar positions from that list.

### Do

- Add l10n for new steps
- Wire new preferences through `OnboardingPreferences` entity + local save
- Trigger notification sync after routine block creation

### Don't

- Don't block home navigation on enrollment API failure
- Don't fetch onboarding status before auth init completes
- Don't duplicate plan enrollment logic — use plans use cases

### Common tasks

| Task | Where to start |
|------|----------------|
| New onboarding step | screen widget + `OnboardingStep` + `onboardingStepsFor` + wrapper `_buildPage` |
| New preference field | entity → local model → notifier → save use case |
| Event plan enrollment | `event_enrollment_service.dart` (called from plans) |
| Tradition options | remote datasource + tradition selection notifier |

### Testing

- Test completion marks auth onboarding flag
- Test partial progress persistence on kill/relaunch
- Test idempotent re-enrollment
