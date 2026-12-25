# Calendar Feature

> **LLM context doc** — read this before changing anything under `lib/features/calendar/`.

## Purpose

Tibetan lunar calendar: Gregorian grid with lunar day info and moon phases (screen at `/home/calendar`, opened from the home header calendar button). The engine is also used by group events for lunar repeat rules.

## User-facing functionality

- Calendar screen (`TibetanCalendarScreen`, route `AppRoutes.calendar` = `/home/calendar`): back, "Calendar", ⋮ menu
- Below the header: the selected day with a Today pill (disabled while today is selected and its month is in the grid), the first-visit calendar card, the top card, the selected day's items, month navigation and the grid
- **Top card:** with a Vajrayana calendar, the astrology card ("Today's astrology" / "Astrology", "Day 10 · 10th lunar month · 2153" in the viewer's Tibetan calendar, "(repeated)" on a doubled day) opening `/home/calendar/astrology?date=`; otherwise the lunar card (`CalendarHeaderCard`)
- **Items** of the selected day: the first, then "Show N more". Tradition calendar items (practice days 8/10/15/25/30, Losar, observances and anniversaries from the data), space calendar items, space events, personal events. Calendar items open a detail sheet only when they have a description
- **Grid:** Gregorian date, lunar day bottom right, "M10 1" at the 1st and where a lunar month starts, "3ʹ" on a doubled lunar day, one blue dot per day with items, today outlined (also when selected), another selected day black. Long-press adds a personal event on that day
- **⋮ menu** (`CalendarSettingsSheet`): Add event, Calendars, Birthday (Vajrayana only)
- **Choose calendars** (`ChooseCalendarSheet`): several calendars, one section per tradition (the viewer's own, plus any they have a calendar of; every tradition for guests); the tradition's default marked "(default)"; "From your groups" lists joined spaces with a calendar; the last calendar can't be removed; adding a calendar never changes the main one (the first added); guests sign in to save
- **Astrology page** (`CalendarAstrologyScreen`): "Your astrology" (birthday → `GET /calendar/about-me`) and "General astrology" (the Nyingma day's `details`, plus lunar mansion and solar term from the viewer's Tibetan calendar). Both date astrology with `astrologyLunarDayProvider`: the main calendar's day when Tibetan, else the first Tibetan calendar added (`personalCalendarTypeProvider`), never a Chinese or Theravada main calendar's
- **Birthday** (`BirthdaySheet`): wheels, Done, Remove with an Undo toast
- **Loading** (main month, nothing saved): skeleton blocks where the cards go; the grid shows dates only (no lunar days, dots or lunar-month line). **Failed** with nothing saved (offline or not): dates only, no cards, "Couldn't load the calendar" with Try again. **Offline with saved data**: the saved month shows with "You're offline. Showing saved dates." (on open and when the connection drops)
- **Festival calendar** (`Brand.featureFestivalCalendar`, DoKAA): a Calendar tab replaces this screen, and calendar links open there. It lives in `lib/dokaa/calendar/` (`DokaaCalendarScreen`, `DokaaDayCard`, festival widgets) and reads its festivals from `brand/dokaa/assets/festivals.json`. They are samples until the Department approves them, and `DokaaSampleNotice` says so

## Architecture

```
calendar/
├── data/       remote datasource, kharag engine, models, repository impl
├── domain/     entities, models (events/phases), repository, usecases, engine interface
└── presentation/  providers, screen, widgets, l10n utils
```

**No barrel file** — import paths directly.

## Key files

| Area | Files |
|------|-------|
| Screen | `presentation/screens/tibetan_calendar_screen.dart` |
| Providers | `presentation/providers/tibetan_calendar_providers.dart` |
| Offline engine | `data/kharag_tibetan_calendar_service.dart` |
| Engine interface | `domain/tibetan_calendar_service.dart` |
| Remote API | `data/datasource/calendar_remote_datasource.dart` |
| Day items | `presentation/widgets/calendar_events_section.dart`, `calendar_event_card.dart`, `calendar_item_detail_sheet.dart` |
| Astrology | `presentation/screens/calendar_astrology_screen.dart`, `widgets/calendar_astrology_card.dart`, `widgets/birthday_sheet.dart` |
| Calendar types | `domain/models/calendar_type.dart`, `presentation/providers/calendar_type_providers.dart`, `presentation/calendar_type_l10n.dart`, `widgets/choose_calendar_sheet.dart`, `widgets/calendar_type_settings_row.dart` |

## State management

- `StateProvider`: `selectedCalendarDayProvider`, `focusedCalendarMonthProvider`
- `calendarSelectionProvider` (`CalendarSelectionNotifier`): the viewer's calendars (tradition codes + `CalendarSpace`s), kept on device per account under `StorageKeys.calendarSelection_<userId>` (guests: the bare key; an old `StorageKeys.calendarType` pick carries over). The provider watches the viewer's id, so signing in, out or switching account makes a fresh notifier: nothing carries between accounts and in the account as `preferences.calendars` (`/users/me/settings`, merged by key). `syncCalendarPreferences` reads the account once per screen visit; "Choose calendars" also reads it, and waits, when opened before this device has (`accountChecked`), so a first change can't replace the account's calendars with this device's defaults
- `selectedCalendarTypeProvider` (`Provider<String>`): the main calendar = the first tradition calendar the viewer added (the selection keeps the order added). The grid, today and the space feed use it. Personal events use `personalCalendarTypeProvider`: the main calendar when Tibetan, else the first Tibetan one added, else Phugpa (the backend repeats personal events by the Tibetan calendar only)
- **Calendars follow the viewer's traditions** (`CalendarSelection.matchTraditions`, driven by `userTraditionCodesProvider` in `calendarSelectionProvider`): user codes map to calendar traditions (`tibetan`→`vajrayana`, `pali`→`theravada`, `chinese`→`mahayana`). The selection stores the traditions it was last matched to (`traditions` in `preferences.calendars`). A tradition taken up adds its default calendar (Phugpa / Maha Nikaya / Chinese) unless one of its calendars is already there; one given up removes all its calendars; a selection never matched (older saves, the Phugpa everyone starts with) is matched in full. Space calendars stay. Matching neither answers the first-visit card nor is sent to the account before this device's list was checked against it. Guests aren't matched
- The app asks for a calendar by `calendar_type` only: the backend finds its tradition (sending `tradition` too adds nothing and errors on a mismatch)
- `showsAstrologyProvider`: true when a Vajrayana calendar (`vajrayanaCalendarTypes`) is added and the viewer follows the Tibetan tradition (`userTraditionCodesProvider`); guests, and signed-in viewers while their traditions first load, need only the calendar. Others get the lunar card (`CalendarHeaderCard`). Astrology exists only for Tibetan calendars, always read from Nyingma (`astrologyCalendarType`)
- `birthdayProvider` (`BirthdayNotifier`): per account on device (`StorageKeys.calendarBirthday_<userId>`) and in `preferences.birth_date`
- `calendarIntroVisibleProvider`: first-visit card until closed or calendars change
- Months: `calendarMonthProvider` keyed by `(year, month, calendarType)` → `CalendarMonthData` (days + failure); `spaceCalendarMonthProvider` keyed by `(year, month, spaceId)`; `calendarTypeDaysProvider`, `backendMonthOverlayProvider`, `resolvedMonthDaysProvider`, `resolvedDayProvider`, `isRepeatedLunarDayProvider`, `mainMonthStatusProvider`
- Items: `monthItemsProvider(month)` (by date) → `monthEventsProvider`, `dayEventsProvider`; `calendarItemsFor` builds a tradition calendar's items for one day
- Astrology: `astrologyDayProvider`, `astrologyLoadingProvider`, `personalAstrologyProvider`
- None of the month providers are `autoDispose`

## Data sources

- **Remote:** `GET /calendar/{year}/{month}` (`calendar_type`, or `space_id` for a space's calendar), `GET /calendar/today`, `GET /calendar/types`, `GET /calendar/about-me`, `GET /users/me/calendar/spaces`, `/users/me/settings` preferences. Cache keys include the calendar type or space id
- Only Nyingma serves `events` and `details` (practice day, observances, general astrology) today; Phugpa serves the lunar mansion (in `day_summary`) and `solar`. The app names practice days and Losar itself for Tibetan calendars whose data doesn't list them
- **Supported calendars:** `supportedCalendarTypes` = the backend `CalendarType` enum: Vajrayana `phugpa`, `tsurphu`, `nyingmapa`; Theravada `mahanikaya` (labelled Maha Nikaya), `myanmar` (labelled Myanmar); Mahayana `chinese`. Other codes `/calendar/types` may list stay hidden until added here (with a label in `calendar_type_l10n.dart`). `fallbackCalendarTraditions` also tells a calendar's tradition offline
- **Non-Tibetan calendars:** the offline engine computes Phugpa only, so a non-Tibetan main calendar shows lunar days only from its data (no engine fallback). They get no practice days, Losar or astrology; their items are the data's `events` (Theravada Uposatha days, Chinese fasting days and birthdays, with `name_zh` shown in Chinese), plus "Uposatha eve" where Myanmar's `uposatha.type` is `eve`. Lunar days stay 1–30 (not waxing/waning numbers)
- **Offline engine:** `KharagTibetanCalendarService` — always available fallback. It computes Phugpa only, so for another calendar the grid shows Phugpa values until (or, offline, unless) that calendar's month arrives
- No persistent cache; engine computes synchronously

## Cross-feature dependencies

- **home** — `home_header.dart` pushes `AppRoutes.calendar`. (`CalendarBannerCard` in home is a stateless widget that is not currently rendered and does not read calendar providers.)
- **group_profile** — `group_event_repeats_sheet.dart` / `group_event_schedule_utils.dart` use `TibetanCalendarService` (Phugpa) for lunar recurrence. Calendar space cards open `/home/events/:id`
- **Personal Calendar API** — `calendarFeedProvider` reads `GET /users/me/calendar` (personal and joined-space events) a month at a time; `PersonalCalendarController` creates, edits and deletes through `/users/me/calendar-events`, and the Repeats sheet reads `/repeat-options`. Moon-phase events stay computed locally so guests and offline users keep them. The API has no single-date exceptions, so deleting a repeating personal event removes every date
- **core** — `dioProvider`, l10n, router

## Hybrid resolution pattern

**Backend-primary, engine-fallback.** UI never blocks on network. Backend refines when available. Do not invert this — the grid must render immediately from the engine.

---

## How to make changes (LLM playbook)

### Principles

1. **Never block UI on network** — engine data renders first.
2. **Register all `ref.watch` before first `await`** in async providers (documented in codebase).
3. **Gregorian-month keyed API** with neighbour-month prefetch for grid padding.
4. Keep `domain/models/` for events/phases; `domain/entities/` for full entities.

### Do

- Extend moon-phase logic in `domain/models/moon_phase.dart`
- Add new event sources in `monthEventsProvider`
- Update l10n via `calendar_l10n_utils.dart`
- Keep `TibetanCalendarService` stable — group events depend on it

### Don't

- Don't remove offline engine fallback
- Don't add blocking loading states for the month grid
- Don't create a barrel file without team agreement (feature has none today)

### Common tasks

| Task | Where to start |
|------|----------------|
| New practice day / observance | `calendarItemsFor`, `TibetanObservance`, `observanceLabel` |
| Cell UI change | `calendar_day_cell.dart`, `tibetan_calendar_grid.dart` |
| API shape change | models → repository → `resolvedMonthDaysProvider` merge logic |
| Home entry point | `home/.../home_header.dart` (calendar button) |

### Testing

- Test engine-only path (no network)
- Test backend overlay merge
- Test month boundary / padding days
- Test a month containing a DST transition (range loops use `DateTime.add(Duration(days: 1))` on local dates)
