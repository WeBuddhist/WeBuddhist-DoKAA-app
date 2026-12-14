# Onboarding Feature

> **LLM context doc** — read this before changing anything under `lib/features/onboarding/`.

## Purpose

First-run multi-step onboarding for signed-in users: welcome, language, live events (while any are live), tradition selection. Tradition is the last page: its Continue completes onboarding and opens Home.

## User-facing functionality

- PageView flow: Welcome → Language → (Live events) → Tradition, whose Continue completes onboarding. Picking a live event ends onboarding there; "Maybe later" goes on to Tradition. Phone (SMS) accounts get a Profile step after Welcome (`onboardingStepsProvider`, `StorageKeys.signInMethod` is `phone`)
- Profile step (phone accounts only): a phone account is created with a placeholder name (`AccountNames.placeholder`, "WeBuddhist User") and a generated username, so the user picks their own display name and username. Continue claims the username first (`PATCH /users/username`, a taken one shows suggestions), then saves the display name (`POST /users/info`). First and last name are sent back unchanged, unless they are still the placeholder: then they are taken from the display name (`UserNotifier.saveProfile`). Each successful save is recorded locally (`StorageKeys.onboardingProfileSaved`, scoped by user id) so a relaunch mid-save restores the fields and does not claim the username again. Accounts that already finished onboarding never see it
- Language step applies the UI locale + backend content language (`selectAppLanguage`) and saves the preference locally
- Tradition step saves selections to the backend (`POST/DELETE /users/me/traditions`, options from `GET /users/me/traditions/onboarding`)
- Live events step (WeBuddhist-app#1264): events live right now, from public spaces too, so a new user with no spaces still sees them (`onboardingLiveEventsProvider` → `GroupProfileRepository.getLiveEvents`). This calls v2 `GET /events?date=today&view=public&language=…&limit=100&include_unjoined=true&skip=…&include_unfollowed=true` (v2 comes from `BASE_API_URL` in the env file; "today" is the day in the `X-Timezone` header), which lists featured events from public spaces plus every event from joined spaces. It keeps only events inside their daily window (`GroupEvent.isLiveAt`; no time set means live all day), then reads each live event's detail (`GET /events/{id}`), because today's items carry no space, image, place, participants or tradition; a failed detail keeps the thin event. Order: featured first, then by participants. The backend has no live endpoint by design: it leaves "live" to the client. The page comes before Tradition and stands in for it. The list starts loading when onboarding opens. Private spaces' events are not listed for users who have not joined them. Language's Continue waits for the list (10 s cap), then the page comes next if anything is live, and Tradition otherwise; going back to Language and continuing again reloads it and can add or remove the page. A failed, slow or empty load leaves it out. Tapping an event joins it with `POST /events/{id}/participants` (which also joins its space on the backend; online and hybrid events are joined with `participation_type` online, see `onboardingJoinsOnline`), then saves the space's tradition as the user's (`EventTraditionService`: `space_tradition.code` from the event detail, then `POST /users/me/traditions`; best effort, a failure or a missing tradition still opens the event), completes onboarding, and sets `pendingOnboardingEventProvider` (`eventId`, `practiceOnline`); Home then opens the event page after its notification prompt, and for an event joined online the page goes straight on to Practice online (`HomeLiveEventPracticeOnlineEntry`), even before the live recitation starts. An in-person-only event stays on the event page. A failed join keeps the user on the page. "Maybe later" goes on to Tradition. Layout follows Figma "Onboarding / 06 Theravada events": title "Ongoing Events:", `OnboardingLiveEventCard` rows (90px cover, space, title, "dates · Live now", place/Online chips, caret), no progress bar (the page is outside the counted steps)
- On completion: save preferences locally, `PUT /users/me/onboarding` (`has_seen_onboarding: true`), call auth `markOnboardingCompleted()`, navigate home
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

- `onboardingProvider` — page index, preferences (**not** autoDispose — page index survives across sessions in one process)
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
