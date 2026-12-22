# More Feature

> **LLM context doc** — read this before changing anything under `lib/features/more/`.

## Purpose

**Me tab** (profile, stats, streak) and **Settings hub** (More): language, theme, notifications, legal, account management.

## User-facing functionality

- Me tab: profile header with traditions; "My practice" (streak with this month's days, then totals, or ways to start for a new member); the user's lists with counts (prayer requests, spaces, bookmarks)
- Guest account: `MeLogInButton` under the profile header opens `LoginDrawer` (`me_log_in`); a full account does not see it
- My practice (See all, or the streak card): any past month day by day, the year's months, milestones
- Settings (`/home/settings`): edit profile (signed-in only), language, notifications link, theme toggle, about, legal, Help & contact (→ **feedback**), sign in / log out
- Delete account: reached from Edit profile (`/delete-account`), not from Settings directly
- Legal hub (`/legal`) → terms of service (`/terms-of-service`) and privacy policy (`/privacy-policy`)
- Streak sharing sheet (verse-of-day integration)
- Mantra accumulation breakdown sheet
- Practice days / series completion history sheet
- Tradition selection on profile edit (reuses onboarding API)
- Guest vs logged-in views with login prompts

## Architecture

```
more/
├── data/       user stats datasource (local + remote), models, repository
├── domain/     entities, repository, usecases
└── presentation/  screens at feature root + providers + widgets
```

**Note:** screens live at `presentation/` root, not `presentation/screens/`.

## Key files

| Area | Files |
|------|-------|
| Me tab | `presentation/me_screen.dart`, `widgets/me_practice_section.dart`, `widgets/me_links_card.dart` |
| My practice | `presentation/my_practice_screen.dart`, `widgets/practice_month_grid.dart`, `widgets/practice_year_card.dart`, `utils/practice_milestones.dart` |
| Settings | `presentation/more_screen.dart` |
| Profile edit | `presentation/edit_profile_screen.dart` |
| Stats | `presentation/providers/user_stats_provider.dart` |
| Traditions | `user_traditions_provider`, onboarding datasource reuse |
| Delete account | `presentation/delete_account_screen.dart` |
| Legal / about | `presentation/{legal,terms_of_service_screen,privacy_policy_screen,about_screen}.dart` |
| Language picker | bottom sheet in `more_screen.dart` → `selectAppLanguage()` (`core/config/locale`) |
| Analytics | `presentation/utils/me_analytics.dart` |

## State management

- `userStatsFutureProvider` — `StreamProvider<Either<Failure, UserStats>>`, auth-gated
- `practiceDaysProvider(year)` — the streak's days of a calendar year, stored copy first. A listed day with all zeros means the app was opened; a day that isn't listed breaks the streak
- Mantra counts, series days — Future/stream providers
- Guests return `Left(AuthenticationFailure(...))`

## Data sources

- **Remote:** user stats and counts (`/users/me/stats`), practice days (`/users/me/practice-days`, at most 366 days a request), mantra counts, series completions
- **Local:** Hive/cache for offline stats
- **Onboarding remote:** tradition paths for profile edit

## Cross-feature dependencies

- **auth** — profile, delete account, guest gating
- **notifications** — settings screen link
- **feedback** — Help & contact row (`HelpContactScreen.open`)
- **core/config/locale** — `selectAppLanguage` (PUTs `/users/me/language` first when signed in)
- **onboarding** — tradition models/datasource
- **home** — verse of day in streak share
- **plans** — series-day DTO references

---

## How to make changes (LLM playbook)

### Principles

1. **Auth-gate stats providers** — return `AuthenticationFailure` for guests, show login CTA in UI.
2. **Reuse onboarding tradition infra** — don't duplicate tradition API calls.
3. **Match screen placement convention** — screens at `presentation/` root for this feature.
4. Settings navigates out to other features (notifications) — don't duplicate their logic.

### Do

- Add new stat rows via entity → repository → provider → `MePracticeSection`
- Keep `total_practice_days` (plan days completed) apart from `active_days` (days on the streak)
- Use stream providers when data should update reactively after practice
- Apply Tibetan strut styles in settings app bar (existing pattern)

### Don't

- Don't fetch stats for guests without graceful failure UI
- Don't duplicate notification settings UI — link to notifications feature
- Don't move screens into `screens/` subfolder without team refactor

### Common tasks

| Task | Where to start |
|------|----------------|
| New stat metric | remote datasource → entity → use case → provider → widget |
| Settings row | `more_screen.dart` |
| Streak share | `streak_share_sheet.dart`, home verse provider |
| Profile field | coordinate with **auth** `UserNotifier` |

### Testing

- Test guest Me screen shows login prompts, not errors
- Test stats stream updates after auth login
