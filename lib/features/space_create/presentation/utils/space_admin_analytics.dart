import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/analytics_tracking.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/tradition_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where "Create space" was opened from, carried as `source`.
enum SpaceCreateSource {
  /// The Connect tab before the member has a space.
  connectLanding,

  /// The "Your spaces" list.
  yourSpaces;

  String get key => switch (this) {
    SpaceCreateSource.connectLanding => 'connect_landing',
    SpaceCreateSource.yourSpaces => 'your_spaces',
  };
}

/// Why making a space failed, carried as `reason`.
enum SpaceCreateFailure {
  /// The backend refused the name.
  nameRejected,

  /// Anything else: network, upload, server.
  error;

  String get key => switch (this) {
    SpaceCreateFailure.nameRejected => 'name_rejected',
    SpaceCreateFailure.error => 'error',
  };
}

/// Product analytics for making and running spaces: the owner's and admins'
/// side. One method per tracked action; every call fires and forgets, after
/// the server confirmed. Only ids, counts and yes/no go out, never a name,
/// description or link.
class SpaceAdminAnalytics {
  const SpaceAdminAnalytics(this._analytics);

  final AnalyticsService _analytics;

  /// The "Create space" form opened.
  void spaceCreateOpened({required SpaceCreateSource source}) {
    _analytics.trackInBackground(AnalyticsEvents.spaceCreateOpened, {
      AnalyticsProperties.source: source.key,
    });
  }

  /// A space was made and published. [traditionCode] is the server's code;
  /// the tradition's name is sent. [languageCount] is how many languages the
  /// space was given a name in. [customLogo] and [customBanner] are true for
  /// a picture the member chose, false for one of the app's presets.
  void spaceCreated({
    required String groupId,
    required bool isPublic,
    required String traditionCode,
    required int languageCount,
    required bool customLogo,
    required bool customBanner,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.spaceCreated, {
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.isPublic: isPublic,
      AnalyticsProperties.spaceTradition: _traditionName(traditionCode),
      AnalyticsProperties.languageCount: languageCount,
      AnalyticsProperties.customLogo: customLogo,
      AnalyticsProperties.customBanner: customBanner,
    });
  }

  /// Making or publishing a space failed.
  void spaceCreateFailed({required SpaceCreateFailure reason}) {
    _analytics.trackInBackground(AnalyticsEvents.spaceCreateFailed, {
      AnalyticsProperties.reason: reason.key,
    });
  }

  /// A space's details were saved: which parts changed.
  void spaceUpdated({
    required String groupId,
    required bool textsChanged,
    required bool visibilityChanged,
    required bool logoChanged,
    required bool bannerChanged,
    required bool traditionChanged,
    required bool linksChanged,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.spaceUpdated, {
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.textsChanged: textsChanged,
      AnalyticsProperties.visibilityChanged: visibilityChanged,
      AnalyticsProperties.logoChanged: logoChanged,
      AnalyticsProperties.bannerChanged: bannerChanged,
      AnalyticsProperties.traditionChanged: traditionChanged,
      AnalyticsProperties.linksChanged: linksChanged,
    });
  }

  /// The owner deleted the space.
  void spaceDeleted({required String groupId}) {
    _analytics.trackInBackground(AnalyticsEvents.spaceDeleted, {
      AnalyticsProperties.groupId: groupId,
    });
  }

  /// An admin made an accumulation ([isNew]) or saved changes to one.
  void groupAccumulatorSaved({
    required bool isNew,
    required String groupId,
    required String accumulatorId,
    required int? targetCount,
    required bool hasMantra,
    required bool hasEndDate,
  }) {
    _analytics.trackInBackground(
      isNew
          ? AnalyticsEvents.groupAccumulatorCreated
          : AnalyticsEvents.groupAccumulatorUpdated,
      {
        AnalyticsProperties.groupId: groupId,
        AnalyticsProperties.groupAccumulatorId: accumulatorId,
        AnalyticsProperties.targetCount: targetCount,
        AnalyticsProperties.hasMantra: hasMantra,
        AnalyticsProperties.hasEndDate: hasEndDate,
      },
    );
  }

  /// An admin deleted an accumulation.
  void groupAccumulatorDeleted({
    required String groupId,
    required String accumulatorId,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.groupAccumulatorDeleted, {
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.groupAccumulatorId: accumulatorId,
    });
  }

  /// An admin asked for a mala for the space; it waits for review.
  void spaceMalaRequested({
    required String groupId,
    required int beadsPerRound,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.spaceMalaRequested, {
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.beadsPerRound: beadsPerRound,
    });
  }

  static String _traditionName(String code) =>
      TraditionAnalytics.traditionNames([code]).first;
}

final spaceAdminAnalyticsProvider = Provider<SpaceAdminAnalytics>((ref) {
  return SpaceAdminAnalytics(ref.watch(analyticsServiceProvider));
});
