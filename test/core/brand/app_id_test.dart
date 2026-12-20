import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_pecha/core/analytics/posthog_analytics_service.dart';
import 'package:flutter_pecha/core/brand/app_id.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/api_config.dart';
import 'package:flutter_pecha/core/di/core_providers.dart';
import 'package:flutter_pecha/features/auth/auth_service.dart';
import 'package:flutter_pecha/features/recitation/data/datasource/recitation_live_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app ID tells the API which app is asking. Community apps send it;
/// WeBuddhist sends nothing, as the backend expects.
void main() {
  const config = ApiConfig(baseUrl: 'https://api.example.com/api/v1');

  test('the builds send their own brand\'s app ID', () {
    expect(appIdHeaders(), appIdHeaders(Brand.id));
    expect(appIdQueryParameters(), appIdQueryParameters(Brand.id));
    expect(
      apiBaseOptions(config).headers,
      apiBaseOptions(config, appId: Brand.id).headers,
    );
  });

  group('a community app', () {
    const appId = 'template';

    test('sends X-Application from the main, retry and reels clients', () {
      final options = apiBaseOptions(config, appId: appId);
      expect(options.headers['X-Application'], appId);
      // The retry client copies the options; reels change only the base URL.
      expect(Dio(options).options.headers['X-Application'], appId);
      expect(
        options
            .copyWith(baseUrl: 'https://reels.example.com')
            .headers['X-Application'],
        appId,
      );
    });

    test('sends X-Application from the sign-in token client', () {
      expect(tokenClientHeaders(appId: appId)['X-Application'], appId);
    });

    test('names itself on the recitation socket', () {
      final uri = RecitationLiveClient.liveUri(
        restBaseUrl: 'https://api.example.com/api/v1',
        token: 'tok',
        eventId: 'ev1',
        appId: appId,
      );
      expect(uri.queryParameters, {'token': 'tok', 'application': appId});
    });
  });

  group('WeBuddhist', () {
    const appId = 'webuddhist';

    test('sends no X-Application', () {
      expect(apiBaseOptions(config, appId: appId).headers, {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      });
      expect(tokenClientHeaders(appId: appId), {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      });
    });

    test('keeps the recitation socket address as it was', () {
      final uri = RecitationLiveClient.liveUri(
        restBaseUrl: 'https://api.example.com/api/v1',
        token: 'tok',
        eventId: 'ev1',
        appId: appId,
      );
      expect(uri.queryParameters, {'token': 'tok'});
    });
  });

  test('analytics carry the app ID, WeBuddhist\'s too', () {
    dotenv.testLoad(fileInput: 'ENVIRONMENT=staging\n');
    for (final appId in ['webuddhist', 'template']) {
      final properties = PostHogAnalyticsService.defaultSuperProperties(
        installId: 'install-1',
        appId: appId,
      );
      expect(properties['application'], appId);
      expect(properties['environment'], 'staging');
    }
    expect(
      PostHogAnalyticsService.defaultSuperProperties(
        installId: 'install-1',
      )['application'],
      Brand.id,
    );
  });
}
