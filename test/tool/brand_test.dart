import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/brand.dart';

/// A copy of the files the tool reads, with made-up `.env` files: the real
/// ones, `brand/` and `.vscode/` are never touched.
Directory _copyRepo() {
  final Directory repo = Directory.current;
  final Directory root = Directory.systemTemp.createTempSync('brand_tool_');
  void copy(String path) {
    final File from = File('${repo.path}/$path');
    final File to = File('${root.path}/$path');
    to.parent.createSync(recursive: true);
    from.copySync(to.path);
  }

  for (final String brand in <String>['webuddhist', 'template']) {
    for (final FileSystemEntity entity in Directory(
      '${repo.path}/brand/$brand',
    ).listSync(recursive: true)) {
      if (entity is File) copy(entity.path.substring(repo.path.length + 1));
    }
  }
  copy('.vscode/launch.json');
  copy('.fvmrc');
  copy('pubspec.yaml');
  copy('android/app/src/prod/google-services.json');
  copy('assets/images/webuddhist_logo.png');
  _writeEnv(root);
  return root;
}

const String _secret = 'not-a-real-value-123';

void _writeEnv(Directory root, {String? staging}) {
  File('${root.path}/.env.dev').writeAsStringSync('# Not used\n');
  File('${root.path}/.env.prod').writeAsStringSync('# Not used\n');
  File('${root.path}/.env.staging').writeAsStringSync(
    staging ??
        'BASE_API_URL=https://example.test/api/v1\n'
            'LIBRARY_API_URL=https://library.example.test\n'
            'LIBRARY_API_KEY=$_secret\n'
            'LIBRARY_CHANTS_TAG_ID=$_secret\n'
            'ENVIRONMENT=staging\n',
  );
}

String _pinnedFlutter() =>
    (jsonDecode(File('.fvmrc').readAsStringSync()) as Map)['flutter'] as String;

DoctorProbes _probes({
  String? flutter,
  String? android = '[✓] Android toolchain - develop for Android devices',
  ServerAnswer answer = const ServerAnswer(statusCode: 200, body: '[]'),
  List<String>? askedWith,
}) => DoctorProbes(
  flutterVersion: () async => flutter ?? _pinnedFlutter(),
  androidToolchain: () async => android,
  askServer: (Uri uri, String appId) async {
    askedWith?.add('$uri $appId');
    return answer;
  },
);

Map<String, Object?> _readBrand(Directory root, String appId) =>
    jsonDecode(File('${root.path}/brand/$appId/brand.json').readAsStringSync())
        as Map<String, Object?>;

void _writeBrand(Directory root, String appId, Map<String, Object?> values) =>
    File(
      '${root.path}/brand/$appId/brand.json',
    ).writeAsStringSync(encodeBrandFile(values));

List<CheckResult> _with(List<CheckResult> results, CheckStatus status) =>
    results.where((CheckResult r) => r.status == status).toList();

void main() {
  late Directory root;

  setUp(() => root = _copyRepo());
  tearDown(() => root.deleteSync(recursive: true));

  group('new', () {
    test('copies the template with the app ID, name and package', () {
      final String launchBefore =
          File('${root.path}/.vscode/launch.json').readAsStringSync();

      createBrand(
        root,
        appId: 'lotus-sangha',
        name: 'Lotus Sangha',
        packageName: 'org.lotus.app',
      );

      final Map<String, Object?> values = _readBrand(root, 'lotus-sangha');
      final Map<String, Object?> template = _readBrand(root, 'template');
      expect(values.keys, template.keys);
      expect(values['BRAND_ID'], 'lotus-sangha');
      expect(values['BRAND_APP_NAME'], 'Lotus Sangha');
      expect(values['BRAND_PACKAGE_NAME'], 'org.lotus.app');
      expect(values['BRAND_WORDMARK_FIRST'], 'Lotus Sangha');
      expect(values['BRAND_COLOR_PRIMARY'], template['BRAND_COLOR_PRIMARY']);

      final String icons =
          File(
            '${root.path}/brand/lotus-sangha/flutter_launcher_icons.yaml',
          ).readAsStringSync();
      expect(icons, contains('"brand/lotus-sangha/icon/app_icon.png"'));
      expect(icons, isNot(contains('brand/template/')));
      expect(
        File(
          '${root.path}/brand/lotus-sangha/android/AndroidManifest.xml',
        ).existsSync(),
        isTrue,
      );
      expect(
        File(
          '${root.path}/brand/lotus-sangha/icon/app_icon.png',
        ).readAsBytesSync(),
        File('${root.path}/brand/template/icon/app_icon.png').readAsBytesSync(),
      );

      final String launch =
          File('${root.path}/.vscode/launch.json').readAsStringSync();
      final List<Object?> configurations =
          (jsonDecode(launch) as Map)['configurations'] as List<Object?>;
      expect(configurations.last, <String, Object?>{
        'name': 'Lotus Sangha (testing server)',
        'request': 'launch',
        'type': 'dart',
        'program': 'lib/main_staging.dart',
        'args': <String>[
          '--flavor',
          'prod',
          '--dart-define-from-file=brand/lotus-sangha/brand.json',
        ],
      });
      // Only the new entry is added; the rest keeps its layout.
      final int lastEntry = launchBefore.lastIndexOf(
        '}',
        launchBefore.lastIndexOf(']'),
      );
      expect(launch, startsWith(launchBefore.substring(0, lastEntry + 1)));
    });

    test('gives the brand an assets folder that pubspec.yaml lists', () {
      final String before =
          File('${root.path}/pubspec.yaml').readAsStringSync();

      createBrand(
        root,
        appId: 'lotus',
        name: 'Lotus',
        packageName: 'org.lotus.app',
      );

      expect(
        File('${root.path}/brand/lotus/assets/.gitkeep').existsSync(),
        isTrue,
      );
      final String after = File('${root.path}/pubspec.yaml').readAsStringSync();
      expect(listedAssets(after).last, 'brand/lotus/assets/');
      expect(listedAssets(after).length, listedAssets(before).length + 1);
      // Only that line is added.
      expect(after.replaceFirst('    - brand/lotus/assets/\n', ''), before);
      expect(addAssetsFolder(after, 'brand/lotus/assets/'), after);
    });

    test('ends the assets list at the next top-level key', () {
      const String pubspec =
          'flutter:\n'
          '  assets:\n'
          '    - assets/images/\n'
          'flutter_launcher_icons:\n'
          '  image_path:\n'
          '    - not/an/asset/\n';
      expect(listedAssets(pubspec), <String>['assets/images/']);
      expect(
        addAssetsFolder(pubspec, 'brand/lotus/assets/'),
        pubspec.replaceFirst(
          '    - assets/images/\n',
          '    - assets/images/\n    - brand/lotus/assets/\n',
        ),
      );
    });

    test('refuses bad and taken app IDs and package names', () {
      void refuses(String appId, {String package = 'org.lotus.app'}) => expect(
        () => createBrand(
          root,
          appId: appId,
          name: 'Lotus',
          packageName: package,
        ),
        throwsA(isA<BrandException>()),
        reason: '$appId / $package',
      );

      for (final String appId in <String>[
        'x',
        'Lotus',
        '1lotus',
        'lotus_sangha',
        'webuddhist',
        'template',
      ]) {
        refuses(appId);
      }
      refuses('lotus', package: 'lotus');
      refuses('lotus', package: 'org.pecha.app');
      refuses('lotus', package: 'org.example.app');

      createBrand(root, appId: 'lotus', name: 'Lotus', packageName: 'org.a.b');
      refuses('lotus');
    });

    test('leaves launch.json alone when it has comments', () {
      const String withComments = '{\n  // mine\n  "configurations": []\n}\n';
      expect(addLaunchConfiguration(withComments, '{}'), isNull);
      final String? added = addLaunchConfiguration(
        '{\n  "version": "0.2.0",\n  "configurations": []\n}\n',
        launchConfiguration(appId: 'lotus', name: 'Lotus'),
      );
      expect((jsonDecode(added!) as Map)['configurations'], hasLength(1));
    });
  });

  group('doctor', () {
    test('passes WeBuddhist', () async {
      final List<String> asked = <String>[];
      final List<CheckResult> results = await runDoctor(
        root,
        'webuddhist',
        probes: _probes(askedWith: asked),
      );
      expect(
        results.map((CheckResult r) => r.line),
        everyElement(startsWith('✓')),
      );
      expect(asked, isEmpty, reason: 'WeBuddhist sends no app ID');
    });

    test(
      'a new brand lists its placeholders and the missing Firebase app',
      () async {
        createBrand(
          root,
          appId: 'lotus',
          name: 'Lotus',
          packageName: 'org.lotus.app',
        );
        final List<String> asked = <String>[];
        final List<CheckResult> results = await runDoctor(
          root,
          'lotus',
          probes: _probes(askedWith: asked),
        );

        expect(
          _with(results, CheckStatus.fail).map((CheckResult r) => r.message),
          <String>['Firebase has no Android app for org.lotus.app'],
        );
        final List<String> warnings =
            _with(
              results,
              CheckStatus.warn,
            ).map((CheckResult r) => r.message).toList();
        expect(warnings, contains(startsWith('No logo yet')));
        expect(warnings, contains('Some colours are still the template\'s'));
        expect(warnings, contains('The app icon is still the template\'s'));
        expect(warnings, isNot(contains(startsWith('The app name'))));
        expect(asked, <String>['https://example.test/api/v1/languages lotus']);

        final List<CheckResult> forStore = await runDoctor(
          root,
          'lotus',
          store: true,
          probes: _probes(),
        );
        expect(_with(forStore, CheckStatus.warn), isEmpty);
        expect(_with(forStore, CheckStatus.fail).length, greaterThan(3));
      },
    );

    test('names wrong keys and values', () async {
      createBrand(root, appId: 'lotus', name: 'Lotus', packageName: 'org.a.b');
      final Map<String, Object?> values =
          _readBrand(root, 'lotus')
            ..remove('BRAND_RADIUS_CHIP')
            ..['BRAND_EXTRA'] = true
            ..['BRAND_COLOR_PRIMARY'] = '#E94043'
            ..['BRAND_LANGUAGES'] = 'en,xx'
            ..['BRAND_FEATURE_MALA'] = 'yes'
            ..['BRAND_RADIUS_CARD'] = 12.5
            ..['BRAND_ID'] = 'other';
      _writeBrand(root, 'lotus', values);

      final List<String> failures =
          _with(
            await runDoctor(root, 'lotus', probes: _probes()),
            CheckStatus.fail,
          ).map((CheckResult r) => r.line).toList();

      expect(
        failures,
        contains(
          allOf(
            contains('add BRAND_RADIUS_CHIP'),
            contains('remove BRAND_EXTRA'),
          ),
        ),
      );
      expect(
        failures,
        contains(
          allOf(
            startsWith('✗ Some values have the wrong form'),
            contains('BRAND_COLOR_PRIMARY'),
            contains('BRAND_LANGUAGES'),
            contains('BRAND_FEATURE_MALA'),
            contains('BRAND_RADIUS_CARD'),
          ),
        ),
      );
      expect(failures, contains(startsWith('✗ BRAND_ID must be')));
    });

    test('names .env keys, never their values', () async {
      _writeEnv(
        root,
        staging:
            'BASE_API_URL=https://example.test/api/v1\n'
            'LIBRARY_API_URL=$_secret\n'
            'LIBRARY_API_KEY=\n'
            'ENVIRONMENT=staging\n'
            'ENVIRONMENT=$_secret\n',
      );
      File('${root.path}/.env.prod').deleteSync();

      final List<CheckResult> results = await runDoctor(
        root,
        'webuddhist',
        probes: _probes(),
      );
      final List<String> lines =
          results.map((CheckResult r) => r.line).toList();
      expect(lines, contains(startsWith('✗ Missing .env.prod')));
      expect(
        lines,
        contains(
          startsWith(
            '✗ .env.staging leaves out LIBRARY_API_KEY, LIBRARY_CHANTS_TAG_ID',
          ),
        ),
      );
      expect(
        lines,
        contains(startsWith('✗ .env.staging has ENVIRONMENT more than once')),
      );
      expect(lines.join('\n'), isNot(contains(_secret)));
      expect(
        _with(
          results,
          CheckStatus.fail,
        ).every((CheckResult r) => r.thisComputer),
        isTrue,
      );
    });

    test('fails when the testing server doesn\'t know the app ID', () async {
      createBrand(root, appId: 'lotus', name: 'Lotus', packageName: 'org.a.b');
      final List<CheckResult> unknown = await runDoctor(
        root,
        'lotus',
        probes: _probes(
          answer: const ServerAnswer(
            statusCode: 400,
            body: '{"detail": "Unknown application"}',
          ),
        ),
      );
      expect(
        unknown.map((CheckResult r) => r.line),
        contains(startsWith('✗ The testing server doesn\'t know the app ID')),
      );

      final List<CheckResult> offline = await runDoctor(
        root,
        'lotus',
        probes: _probes(answer: const ServerAnswer(error: 'SocketException')),
      );
      expect(
        offline.map((CheckResult r) => r.line),
        contains(startsWith('! Couldn\'t reach the testing server')),
      );

      for (final int status in <int>[404, 500, 503]) {
        final List<String> lines =
            (await runDoctor(
              root,
              'lotus',
              probes: _probes(
                answer: ServerAnswer(statusCode: status, body: ''),
              ),
            )).map((CheckResult r) => r.line).toList();
        expect(
          lines,
          contains(startsWith('! The testing server answered $status')),
        );
        expect(lines, isNot(contains(contains('accepts the app ID'))));
      }
    });

    test('fails when prayer requests are on without the microphone', () async {
      createBrand(root, appId: 'lotus', name: 'Lotus', packageName: 'org.a.b');
      _writeBrand(
        root,
        'lotus',
        _readBrand(root, 'lotus')..['BRAND_FEATURE_PRAYER_REQUESTS'] = true,
      );
      final List<CheckResult> results = await runDoctor(
        root,
        'lotus',
        probes: _probes(),
      );
      expect(
        results.map((CheckResult r) => r.line),
        contains(contains('removes RECORD_AUDIO')),
      );
    });

    test('checks the logo and the assets folder are in the app', () async {
      createBrand(root, appId: 'lotus', name: 'Lotus', packageName: 'org.a.b');
      File(
        '${root.path}/brand/lotus/assets/logo.png',
      ).writeAsBytesSync(<int>[0]);
      File('${root.path}/brand/lotus/logo.png').writeAsBytesSync(<int>[0]);

      Future<List<String>> linesWith(String logo) async {
        _writeBrand(
          root,
          'lotus',
          _readBrand(root, 'lotus')..['BRAND_LOGO_ASSET'] = logo,
        );
        return (await runDoctor(
          root,
          'lotus',
          probes: _probes(),
        )).map((CheckResult r) => r.line).toList();
      }

      final List<String> inAssets = await linesWith(
        'brand/lotus/assets/logo.png',
      );
      expect(inAssets, contains(startsWith('✓ The logo')));
      expect(inAssets, contains(startsWith('✓ pubspec.yaml includes')));
      expect(
        await linesWith('brand/lotus/logo.png'),
        contains(
          startsWith('✗ The logo brand/lotus/logo.png isn\'t in a folder'),
        ),
      );

      Directory('${root.path}/brand/lotus/assets').deleteSync(recursive: true);
      expect(
        await linesWith(''),
        contains(startsWith('✗ pubspec.yaml lists brand/lotus/assets/')),
      );
    });

    test('warns about Connect without spaces', () async {
      _writeBrand(
        root,
        'webuddhist',
        _readBrand(root, 'webuddhist')..['BRAND_FEATURE_SPACES'] = false,
      );
      final List<CheckResult> results = await runDoctor(
        root,
        'webuddhist',
        probes: _probes(),
      );
      expect(
        results.map((CheckResult r) => r.line),
        contains(startsWith('! Connect is on but spaces are off')),
      );
    });

    test('flags this computer\'s Flutter and Android toolchain', () async {
      final List<CheckResult> results = await runDoctor(
        root,
        'webuddhist',
        probes: _probes(
          flutter: '0.0.1',
          android: '[✗] Android toolchain - develop for Android devices',
        ),
      );
      final List<CheckResult> failures = _with(results, CheckStatus.fail);
      expect(failures.map((CheckResult r) => r.line), <Matcher>[
        startsWith('✗ Flutter 0.0.1 runs this tool'),
        startsWith('✗ Android toolchain isn\'t ready (this computer)'),
      ]);
    });
  });

  test('reads tools:node="remove" for RECORD_AUDIO only', () {
    expect(
      removesRecordAudio(
        '<uses-permission tools:node="remove" '
        'android:name="android.permission.RECORD_AUDIO"/>',
      ),
      isTrue,
    );
    expect(
      removesRecordAudio(
        '<!-- <uses-permission android:name="android.permission.RECORD_AUDIO" '
        'tools:node="remove" /> -->',
      ),
      isFalse,
    );
    expect(
      removesRecordAudio(
        '<uses-permission android:name="android.permission.CAMERA" '
        'tools:node="remove" />',
      ),
      isFalse,
    );
  });

  test('knows every language WeBuddhist offers', () {
    final String languages =
        (jsonDecode(File('brand/webuddhist/brand.json').readAsStringSync())
                as Map)['BRAND_LANGUAGES']
            as String;
    expect(languages.split(',').toSet(), knownLanguages);
  });

  test('writes brand files in the layout the repo keeps', () {
    for (final String brand in <String>['webuddhist', 'template']) {
      final String text = File('brand/$brand/brand.json').readAsStringSync();
      expect(encodeBrandFile(jsonDecode(text) as Map<String, Object?>), text);
    }
  });
}
