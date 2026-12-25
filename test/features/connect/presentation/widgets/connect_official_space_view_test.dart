import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/core/widgets/error_state_widget.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/connect/data/datasource/connect_remote_datasource.dart';
import 'package:flutter_pecha/features/connect/data/repositories/connect_repository_impl.dart';
import 'package:flutter_pecha/features/connect/domain/entities/discover_groups_page.dart';
import 'package:flutter_pecha/features/connect/domain/entities/space_sort.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_official_space_view.dart';
import 'package:flutter_pecha/features/group_profile/data/datasource/group_profile_remote_datasource.dart';
import 'package:flutter_pecha/features/group_profile/data/repositories/group_profile_repository_impl.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_profile.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/screens/group_profile_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/fake_screen_cache_store.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Language extends StateNotifier<String>
    implements ContentLanguageNotifier {
  _Language() : super('en');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopAnalytics implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Never answers: these tests are about which space opens, not its contents.
class _PendingSpaceRemote extends GroupProfileRemoteDatasource {
  _PendingSpaceRemote() : super(dio: Dio());

  @override
  Future<Map<String, dynamic>> fetchGroupProfileJson(
    String groupId, {
    required String language,
  }) => Completer<Map<String, dynamic>>().future;
}

class _SpacesRemote extends ConnectRemoteDatasource {
  _SpacesRemote(this.answer) : super(dio: Dio());

  List<GroupProfile> Function() answer;
  bool? includedJoined;

  @override
  Future<DiscoverGroupsPage> fetchDiscoverGroups({
    required String language,
    int skip = 0,
    int limit = 20,
    String? search,
    SpaceSort? sort,
    bool includeJoined = false,
  }) async {
    includedJoined = includeJoined;
    final groups = answer();
    return DiscoverGroupsPage(
      groups: groups,
      skip: skip,
      limit: limit,
      total: groups.length,
    );
  }
}

const _dokaa = GroupProfile(id: 'official', title: 'DoKAA');

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    _SpacesRemote remote, {
    AuthState auth = const AuthState(isLoggedIn: true, isGuest: true),
    String? remembered,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (remembered != null) StorageKeys.connectLastSpaceId: remembered,
    });
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Auth(auth)),
        contentLanguageProvider.overrideWith((ref) => _Language()),
        analyticsServiceProvider.overrideWithValue(_NoopAnalytics()),
        connectRepositoryProvider.overrideWithValue(
          ConnectRepositoryImpl(remote: remote, store: FakeScreenCacheStore()),
        ),
        groupProfileRepositoryProvider.overrideWithValue(
          GroupProfileRepositoryImpl(
            remote: _PendingSpaceRemote(),
            store: FakeScreenCacheStore(),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ConnectOfficialSpaceView()),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  }

  String openSpace(WidgetTester tester) =>
      tester
          .widget<GroupProfileScreen>(find.byType(GroupProfileScreen))
          .groupId;

  for (final (name, auth) in [
    ('a guest', const AuthState(isLoggedIn: true, isGuest: true)),
    ('a signed-in user', const AuthState(isLoggedIn: true)),
  ]) {
    testWidgets('$name sees the space at once, with nothing to create', (
      tester,
    ) async {
      final remote = _SpacesRemote(() => const [_dokaa]);
      await pump(tester, remote, auth: auth);

      expect(openSpace(tester), 'official');
      expect(find.text('Create a space'), findsNothing);
      expect(find.text('Search spaces'), findsNothing);
      // Otherwise the space would vanish from the tab after joining it.
      expect(remote.includedJoined, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.connectLastSpaceId), 'official');
      await unmount(tester);
    });
  }

  testWidgets('the remembered space opens when the list fails to load', (
    tester,
  ) async {
    await pump(
      tester,
      _SpacesRemote(() => throw const NetworkException('offline')),
      remembered: 'official',
    );

    expect(openSpace(tester), 'official');
    await unmount(tester);
  });

  testWidgets('a replaced space is not kept from an earlier visit', (
    tester,
  ) async {
    await pump(
      tester,
      _SpacesRemote(() => const [_dokaa]),
      remembered: 'old-space',
    );

    expect(openSpace(tester), 'official');
    await unmount(tester);
  });

  testWidgets('a first load that fails can be retried', (tester) async {
    final remote = _SpacesRemote(() => throw const NetworkException('offline'));
    await pump(tester, remote);
    expect(find.byType(ErrorStateWidget), findsOneWidget);

    remote.answer = () => const [_dokaa];
    tester
        .widget<ErrorStateWidget>(find.byType(ErrorStateWidget))
        .onRetry!();
    await settle(tester);

    expect(openSpace(tester), 'official');
    await unmount(tester);
  });

  testWidgets('says there is nothing new when no space is published', (
    tester,
  ) async {
    await pump(tester, _SpacesRemote(() => const []), remembered: 'deleted');

    expect(find.byType(GroupProfileScreen), findsNothing);
    expect(find.text('No new updates'), findsOneWidget);
    await unmount(tester);
  });
}
