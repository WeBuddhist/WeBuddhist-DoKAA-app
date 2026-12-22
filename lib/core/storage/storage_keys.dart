/// Storage keys - Single source of truth for all storage keys.
///
/// This class consolidates all storage keys used throughout the app.
/// All SharedPreferences and SecureStorage keys should be defined here.
///
/// Note: This replaces the old AppStorageKeys class which was in
/// lib/core/constants/app_storage_keys.dart
class StorageKeys {
  StorageKeys._();

  // ========== AUTHENTICATION ==========
  /// User data JSON
  static const String userData = 'user_data';

  /// Guest mode flag
  static const String isGuestMode = 'is_guest_mode';

  /// With [isGuestMode]: the guest has an account on the backend (`POST
  /// /auth/guest`), and the stored session tokens are its own.
  static const String isGuestAccount = 'is_guest_account';

  /// The guest was made without a name, so the backend gave them one
  /// ("Gentle Lotus") that they have not replaced yet. See
  /// `guestNeedsNameProvider`.
  static const String guestNamePending = 'guest_name_pending';

  // ========== AUTH TOKENS (Secure Storage) ==========
  /// Access token for API calls
  static const String accessToken = 'access_token';

  /// Refresh token for getting new access tokens
  static const String refreshToken = 'refresh_token';

  /// Unused since sign-in moved to Firebase; kept so the key is not reused.
  static const String idToken = 'id_token';

  /// User ID
  static const String userId = 'user_id';

  // ========== ONBOARDING ==========
  /// Onboarding preferences JSON
  static const String onboardingPreferences = 'onboarding_preferences';

  /// Whether onboarding was done on this phone: `pending` from a first
  /// launch until it is finished, then `done`. Unset on a phone that used the
  /// app before guests had onboarding. See `AuthNotifier`.
  static const String onboardingProgress = 'onboarding_progress';

  /// ID of the currently logged-in user, written before the router fires
  /// so feature code can resolve the active account.
  ///
  /// This is the id **local data is keyed by** (mala counts, pending timer
  /// stops and plan actions, caches) and the analytics identity. It is the
  /// backend user id, except for an account that was signed in on this phone
  /// before sign-in moved from Auth0 to Firebase: that account keeps the id it
  /// had then (see [legacyAuth0UserId]). To compare with ids the backend
  /// returns, use the profile's id (`userProvider`), not this.
  static const String currentUserId = 'current_user_id';

  /// The [currentUserId] the Auth0 builds used for the account that was
  /// signed in when the app was updated: the Auth0 subject (`google-oauth2|…`).
  /// Kept for good, with [legacyAuth0BackendUserId], so that account goes on
  /// using it and nothing stored under it is stranded.
  static const String legacyAuth0UserId = 'legacy_auth0_user_id';

  /// The backend user id of that same account, which is how a later sign-in
  /// is recognised as it.
  static const String legacyAuth0BackendUserId = 'legacy_auth0_backend_user_id';

  /// How the signed-in account logged in: `google`, `apple` or `phone`.
  static const String signInMethod = 'sign_in_method';

  /// The method last used to sign in on this phone. Unlike [signInMethod] it
  /// is kept after signing out, so the sign-in buttons can mark it "Last
  /// used" and the person does not pick another by mistake and land in a
  /// different, empty account.
  static const String lastSignInMethod = 'last_sign_in_method';

  /// Current onboarding step
  static const String onboardingStep = 'onboarding_step';

  // ========== CALENDAR ==========
  /// Calendar type the calendar is shown in (`phugpa`, `tsurphu`, …)
  static const String calendarType = 'calendar_type';

  /// The viewer's calendars (JSON: tradition calendar codes and spaces),
  /// suffixed with the user id when signed in; guests use it bare. Replaces
  /// [calendarType], which is read once to carry an old pick over.
  static const String calendarSelection = 'calendar_selection';

  /// Set once the viewer closed the first-visit "Change calendar" card or
  /// changed their calendars.
  static const String calendarIntroDismissed = 'calendar_intro_dismissed';

  /// The viewer's birthday (`yyyy-MM-dd`), suffixed with their user id.
  static const String calendarBirthday = 'calendar_birthday';

  /// Onboarding data JSON
  static const String onboardingData = 'onboarding_data';

  /// JSON of what the onboarding profile step already saved for the signed-in
  /// account (`userId`, `username`, `displayName`), so a relaunch mid-save
  /// restores the fields and does not claim the username again.
  static const String onboardingProfileSaved = 'onboarding_profile_saved';

  // ========== USER PREFERENCES ==========
  /// Theme mode preference (light/dark/system)
  static const String themeMode = 'theme_mode';

  /// Reader page background (a ReaderBackground name, e.g. ricePaper)
  static const String readerBackground = 'reader_background';

  /// App UI language/locale preference (bounded to bundled ARB translations)
  static const String preferredLanguage = 'locale';

  /// Content language code sent to backend APIs. May be a language the app has
  /// no UI translation for; the UI then falls back to English.
  static const String contentLanguage = 'content_language';

  /// Chant list language picked on the all-recitations screen. Independent of
  /// [contentLanguage] and kept across restarts.
  static const String chantListLanguage = 'chant_list_language';

  /// The reader's old single font size; read once to pick the first size
  /// steps below.
  static const String fontSize = 'font_size';

  /// Reader size step (1-7) of the original line
  static const String readerOriginalStep = 'reader_original_step';

  /// Reader size step (1-7) of the translation line
  static const String readerTranslationStep = 'reader_translation_step';

  /// Reader spacing: compact, normal or relaxed
  static const String readerSpacing = 'reader_spacing';

  /// JSON of the reader fonts picked per line and script, e.g.
  /// `{"original":{"tibetan":"jomolhari"}}`; defaults are not stored
  static const String readerFonts = 'reader_fonts';

  /// Whether the reader shows verse numbers (default true)
  static const String readerVerseNumbers = 'reader_verse_numbers';

  /// First launch flag
  static const String firstLaunch = 'first_launch';

  // ========== NOTIFICATIONS ==========
  /// Daily reminder time
  static const String dailyReminderTime = 'daily_reminder_time';

  /// Daily reminder enabled flag
  static const String dailyReminderEnabled = 'daily_reminder_enabled';

  /// Set once this install has asked for the OS notification permission. Tells
  /// a first ask from a blocked one on Android; analytics only.
  static const String notificationPermissionAsked =
      'notification_permission_asked';

  /// App-level master notification toggle. When false the app cancels all
  /// scheduled notifications without touching OS permission. Re-enabling
  /// re-schedules from the stored routine. Default: true.
  static const String notificationMasterEnabled = 'notification_master_enabled';

  /// App-level toggle for routine (plan) block notifications. Default: true.
  static const String notificationRoutineEnabled =
      'notification_routine_enabled';

  /// App-level toggle for recitation block notifications. Default: true.
  static const String notificationRecitationEnabled =
      'notification_recitation_enabled';

  /// App-level toggle for practice (mala / accumulator) block notifications.
  /// Default: true.
  static const String notificationPracticeEnabled =
      'notification_practice_enabled';

  /// App-level toggle for timer block notifications (the "starting now"
  /// reminder). Default: true.
  static const String notificationTimerEnabled = 'notification_timer_enabled';

  /// Latest Firebase Cloud Messaging registration token for this install.
  static const String fcmToken = 'fcm_token';

  /// Stable per-install identifier sent as `device_id` when registering the
  /// push token, so token refreshes update the same backend record. Generated
  /// once (UUID) and persisted for the lifetime of the install.
  static const String pushDeviceId = 'push_device_id';

  /// The backend's id for this device's push registration (`id` in the
  /// register response). Needed to `DELETE /users/me/push-devices/{id}`
  /// when the master notification switch is turned off. Cleared after a
  /// successful unregister.
  static const String pushDeviceServerId = 'push_device_server_id';

  /// The plan/series reminder choice this device last wrote to the signed-in
  /// account (`ROUTINE_REMINDER` + `SERIES` preferences). Unset means the
  /// account is on the backend default (on), so a device that never touched
  /// the Routine switch does not overwrite a choice made on another device.
  /// Cleared when the install detaches from the account.
  static const String routineRemindersSynced = 'routine_reminders_synced';

  /// The backend user id this device last put on the analytics person, so a
  /// restored session sends it once and not on every start.
  static const String analyticsBackendUserIdSent =
      'analytics_backend_user_id_sent';

  /// The email and name this device last put on the analytics person, so they
  /// go out again only after a change. Removed at sign-out.
  static const String analyticsPersonProfileSent =
      'analytics_person_profile_sent';

  // ========== FEATURES ==========
  /// Profile data JSON
  static const String profileData = 'profile_data';

  /// Whether the dual-slot reader's secondary panel is enabled. Global UX
  /// preference (bool). Slot picks (language/version/script) are per-text
  /// and live in memory only — they don't survive navigating to a different
  /// text because `versionId` is text-scoped and won't resolve elsewhere.
  static const String readerSecondaryEnabled = 'reader_secondary_enabled';

  /// JSON map of source language code → transliteration script id the
  /// reader shows that language in (e.g. `{"pi":"si"}`). Global preference.
  static const String readerScriptPreference = 'reader_script_preference';

  /// Whether the reader shows the original text when a translation is on.
  /// Global preference (bool), default true; ignored when no translation is
  /// showing so the screen is never empty.
  static const String readerOriginalVisible = 'reader_original_visible';

  /// JSON of what the reader changed inside one layout context (`event`,
  /// `chant`, `plan`): original on/off, translation on/off and language,
  /// original language, script per source language. Only touched fields are
  /// stored; the library context uses the three keys above instead.
  static const String readerLayoutPrefsPrefix = 'reader_layout_';
  static String readerLayoutPrefs(String context) =>
      '$readerLayoutPrefsPrefix$context';

  /// The app content language the context stores above were made under. A
  /// different language drops them, so the reader starts from that
  /// language's defaults; the library keys are left alone.
  static const String readerLayoutLanguage = 'reader_layouts_language';

  /// The account the reader settings on this device last synced with, so one
  /// account's settings are never uploaded to another.
  static const String readerSettingsOwner = 'reader_settings_owner';

  /// JSON of the reader settings last known to be on the server. Local values
  /// that differ from it have not been saved yet.
  static const String readerSettingsSynced = 'reader_settings_synced';

  /// Bead-tap sound on the mala counter. Default: true.
  static const String malaSoundEnabled = 'mala_sound_enabled';

  /// Haptic feedback on the mala counter. Default: true.
  static const String malaVibrationEnabled = 'mala_vibration_enabled';

  /// Mirror the mala counter for left-handed use. Default: false.
  static const String malaLeftHanded = 'mala_left_handed';

  /// Scroll speed multiplier for the mantra text marquee. Default: 1.0.
  static const String malaMantraSpeed = 'mala_mantra_speed';

  /// Whether the mantra text marquee scrolls. Default: true.
  static const String malaPlayAnimation = 'mala_play_animation';

  /// Per-preset accumulation source: `personal` or `group:{uuid}`.
  static const String malaAccumulationSelectionPrefix =
      'mala_accumulation_selection_';

  /// Per user (`{prefix}{userId}`): the preset the user last counted on here,
  /// as JSON `{preset_id, at}`. Orders the mala carousel before the server
  /// has the count.
  static const String malaLastUsedPresetPrefix = 'mala_last_used_preset_';

  /// Space the Connect tab last showed, by group id.
  static const String connectLastSpaceId = 'connect_last_space_id';

  /// Group ids of the spaces the Connect tab has already opened, so a space
  /// opens on its info the first time and on its feed after that.
  static const String connectOpenedSpaceIds = 'connect_opened_space_ids';

  /// Group ids of the spaces opened most recently, newest first, so "Your
  /// spaces" lists the last-opened ones on top.
  static const String connectRecentSpaceIds = 'connect_recent_space_ids';

  /// Per plan (`{prefix}{planId}`): title of the recording the listener
  /// picked from a task's Audio versions, played on the plan's other tasks.
  static const String planAudioChoicePrefix = 'plan_audio_choice_';

  /// Whether a live event page opens on its prayer requests panel. Closing
  /// the panel opens the next event on its plan or text instead.
  static const String eventPrayerPanelOpen = 'event_prayer_panel_open';

  // ========== BUSINESS LOGIC ==========
  /// Last profile update timestamp
  static const String lastProfileUpdate = 'last_profile_update';

  /// Current streak count
  static const String streakCount = 'streak_count';

  // ========== CACHE METADATA ==========
  /// Last sync timestamp
  static const String lastSyncTime = 'last_sync_time';

  /// Cache version for invalidation
  static const String cacheVersion = 'cache_version';
}
