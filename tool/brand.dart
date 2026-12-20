// Sets up and checks a community app's brand folder.
//
//   dart run tool/brand.dart new <app-id> --name "<App name>" --package <package.name>
//   dart run tool/brand.dart doctor <app-id> [--store]
//   dart run tool/brand.dart sha1
//
// `--root <folder>` runs a command on another copy of the repo (tests use it).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The backend's pattern for an application slug.
final RegExp appIdPattern = RegExp(r'^[a-z][a-z0-9-]{1,31}$');

/// Brand folders that ship with the mother app.
const Set<String> reservedAppIds = <String>{'webuddhist', 'template'};

/// A reverse-domain package name, as Android accepts it.
final RegExp packageNamePattern = RegExp(
  r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$',
);

final RegExp colourPattern = RegExp(r'^0x[0-9A-Fa-f]{8}$');

/// The interface languages a brand can offer, as `BRAND_LANGUAGES` spells
/// them.
const Set<String> knownLanguages = <String>{
  'en',
  'zh',
  'zh-Hans',
  'bo',
  'hi',
  'mr',
  'mn',
  'ne',
  'th',
  'my',
  'vi',
  'si',
  'it',
};

/// What `.env.staging` must fill in: community apps run on the testing server.
const List<String> requiredStagingKeys = <String>[
  'BASE_API_URL',
  'LIBRARY_API_URL',
  'LIBRARY_API_KEY',
  'LIBRARY_CHANTS_TAG_ID',
  'ENVIRONMENT',
];

/// Template values that stand in for the app's own, with their labels.
const Map<String, String> placeholderKeys = <String, String>{
  'BRAND_ID': 'app ID',
  'BRAND_APP_NAME': 'app name',
  'BRAND_PACKAGE_NAME': 'package name',
};

class UsageException implements Exception {
  const UsageException(this.message);
  final String message;
}

class BrandException implements Exception {
  const BrandException(this.message);
  final String message;
}

// ---------------------------------------------------------------------------
// new
// ---------------------------------------------------------------------------

/// Copies `brand/template/` to `brand/<appId>/` with the app's ID, name and
/// package, and adds a launch configuration. Returns what it did, line by line.
List<String> createBrand(
  Directory root, {
  required String appId,
  required String name,
  required String packageName,
}) {
  if (!appIdPattern.hasMatch(appId)) {
    throw BrandException(
      'The app ID "$appId" must be 2 to 32 characters: lowercase letters, '
      'digits and hyphens, starting with a letter.',
    );
  }
  if (reservedAppIds.contains(appId)) {
    throw BrandException('"$appId" is taken by the mother app.');
  }
  if (name.trim().isEmpty) {
    throw const BrandException('Give the app a name with --name.');
  }
  if (!packageNamePattern.hasMatch(packageName)) {
    throw BrandException(
      'The package name "$packageName" must look like org.example.app.',
    );
  }
  if (packageName == 'org.pecha.app' || packageName == 'org.example.app') {
    throw BrandException('"$packageName" belongs to another app.');
  }

  final Directory template = _brandDir(root, 'template');
  final Directory target = _brandDir(root, appId);
  if (!template.existsSync()) {
    throw BrandException('${_relative(root, template)} is missing.');
  }
  if (target.existsSync()) {
    throw BrandException('${_relative(root, target)} already exists.');
  }

  _copyDirectory(template, target);

  final File brandFile = File(_join(target.path, 'brand.json'));
  final Map<String, Object?> values =
      jsonDecode(brandFile.readAsStringSync()) as Map<String, Object?>;
  values['BRAND_ID'] = appId;
  values['BRAND_APP_NAME'] = name;
  values['BRAND_PACKAGE_NAME'] = packageName;
  values['BRAND_WORDMARK_FIRST'] = name;
  brandFile.writeAsStringSync(encodeBrandFile(values));

  final File icons = File(_join(target.path, 'flutter_launcher_icons.yaml'));
  if (icons.existsSync()) {
    icons.writeAsStringSync(
      icons.readAsStringSync().replaceAll('brand/template/', 'brand/$appId/'),
    );
  }

  // The brand's own images; this app's pubspec.yaml bundles the folder.
  final Directory assets = Directory(_join(target.path, 'assets'))
    ..createSync(recursive: true);
  File(_join(assets.path, '.gitkeep')).writeAsStringSync('');

  final List<String> lines = <String>['Made brand/$appId/ from the template.'];
  final String assetsFolder = 'brand/$appId/assets/';
  final File pubspec = File(_join(root.path, 'pubspec.yaml'));
  final String? withAssets =
      pubspec.existsSync()
          ? addAssetsFolder(pubspec.readAsStringSync(), assetsFolder)
          : null;
  if (withAssets != null) {
    pubspec.writeAsStringSync(withAssets);
    lines.add(
      'Added $assetsFolder to the assets in pubspec.yaml: put the app\'s logo '
      'and other images there.',
    );
  } else {
    lines.add(
      'Add "- $assetsFolder" under "flutter: assets:" in pubspec.yaml, so the '
      'app includes the brand\'s images.',
    );
  }
  final String entry = launchConfiguration(appId: appId, name: name);
  final File launch = File(_join(root.path, '.vscode', 'launch.json'));
  final String? updated =
      launch.existsSync()
          ? addLaunchConfiguration(launch.readAsStringSync(), entry)
          : null;
  if (updated != null) {
    launch.writeAsStringSync(updated);
    lines.add('Added "$name (testing server)" to .vscode/launch.json.');
  } else {
    lines
      ..add('Add this to "configurations" in .vscode/launch.json:')
      ..add(entry);
  }
  lines
    ..add('')
    ..add('Next: dart run tool/brand.dart doctor $appId');
  return lines;
}

/// The entries of `flutter: assets:` in [pubspec], as written.
List<String> listedAssets(String pubspec) {
  final List<String> lines = pubspec.split('\n');
  final (int start, int end)? block = _assetsBlock(lines);
  if (block == null) return <String>[];
  return <String>[
    for (int i = block.$1; i < block.$2; i++)
      if (RegExp(r'^\s+-\s+').hasMatch(lines[i]))
        lines[i]
            .replaceFirst(RegExp(r'^\s+-\s+'), '')
            .replaceAll(RegExp(r'''["']'''), '')
            .trim(),
  ];
}

/// [pubspec] with [folder] added at the end of `flutter: assets:`, leaving
/// the rest as it was. Unchanged when it's there already; null when there's
/// no such list.
String? addAssetsFolder(String pubspec, String folder) {
  if (listedAssets(pubspec).contains(folder)) return pubspec;
  final List<String> lines = pubspec.split('\n');
  final (int start, int end)? block = _assetsBlock(lines);
  if (block == null) return null;
  int last = -1;
  for (int i = block.$1; i < block.$2; i++) {
    if (RegExp(r'^\s+-\s+').hasMatch(lines[i])) last = i;
  }
  if (last < 0) return null;
  final String indent = RegExp(r'^\s+').firstMatch(lines[last])![0]!;
  lines.insert(last + 1, '$indent- $folder');
  return lines.join('\n');
}

/// The lines after `flutter:`'s `assets:`, up to the next key at its level or
/// above: (first, end).
(int, int)? _assetsBlock(List<String> lines) {
  final int flutter = lines.indexWhere(
    (String line) => RegExp(r'^flutter:\s*$').hasMatch(line),
  );
  if (flutter < 0) return null;
  int? assets;
  int indent = 0;
  for (int i = flutter + 1; i < lines.length; i++) {
    final String line = lines[i];
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final int lineIndent = line.length - line.trimLeft().length;
    // The next top-level key ends `flutter:`, and its `assets:` with it.
    if (lineIndent == 0) return assets == null ? null : (assets, i);
    if (assets == null) {
      if (RegExp(r'^\s+assets:\s*$').hasMatch(line)) {
        assets = i + 1;
        indent = lineIndent;
      }
      continue;
    }
    if (lineIndent <= indent) return (assets, i);
  }
  return assets == null ? null : (assets, lines.length);
}

/// A brand file as the repo keeps it: two-space JSON and a final newline.
String encodeBrandFile(Map<String, Object?> values) =>
    '${const JsonEncoder.withIndent('  ').convert(values)}\n';

/// The VS Code launch configuration that runs [appId] on the testing server.
String launchConfiguration({required String appId, required String name}) {
  final String args = <String>[
    '--flavor',
    'prod',
    '--dart-define-from-file=brand/$appId/brand.json',
  ].map(jsonEncode).join(', ');
  return '    {\n'
      '      "name": ${jsonEncode('$name (testing server)')},\n'
      '      "request": "launch",\n'
      '      "type": "dart",\n'
      '      "program": "lib/main_staging.dart",\n'
      '      "args": [$args]\n'
      '    }';
}

/// [launchJson] with [entry] added at the end of "configurations", leaving the
/// rest as it was. Null when the file isn't JSON in the shape VS Code writes.
String? addLaunchConfiguration(String launchJson, String entry) {
  final Object? decoded;
  try {
    decoded = jsonDecode(launchJson);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, Object?> ||
      decoded['configurations'] is! List<Object?> ||
      decoded.keys.last != 'configurations') {
    return null;
  }
  final bool empty = (decoded['configurations']! as List<Object?>).isEmpty;
  final int close = launchJson.lastIndexOf(']');
  final String before = launchJson.substring(0, close).trimRight();
  final String after = launchJson.substring(close);
  return '$before${empty ? '' : ','}\n$entry\n  $after';
}

// ---------------------------------------------------------------------------
// doctor
// ---------------------------------------------------------------------------

enum CheckStatus { pass, warn, fail }

class CheckResult {
  const CheckResult(
    this.status,
    this.message, {
    this.fix,
    this.thisComputer = false,
  });

  final CheckStatus status;
  final String message;
  final String? fix;

  /// Caused by this computer's setup, not by the brand.
  final bool thisComputer;

  String get line {
    final String mark = switch (status) {
      CheckStatus.pass => '✓',
      CheckStatus.warn => '!',
      CheckStatus.fail => '✗',
    };
    final String where =
        thisComputer && status != CheckStatus.pass ? ' (this computer)' : '';
    return fix == null ? '$mark $message$where' : '$mark $message$where: $fix';
  }
}

/// What the server said to a request, or why there was no answer.
class ServerAnswer {
  const ServerAnswer({this.statusCode, this.body = '', this.error});
  final int? statusCode;
  final String body;
  final String? error;
}

/// The doctor's ways of looking outside the repo; tests replace them.
class DoctorProbes {
  const DoctorProbes({
    this.flutterVersion = runningFlutterVersion,
    this.androidToolchain = androidToolchainLine,
    this.askServer = requestWithAppId,
  });

  /// The version of the Flutter running this tool, or null when unknown.
  final Future<String?> Function() flutterVersion;

  /// `flutter doctor`'s Android toolchain line, or null when it has none.
  final Future<String?> Function() androidToolchain;

  final Future<ServerAnswer> Function(Uri uri, String appId) askServer;
}

/// Checks [appId]'s brand folder and this computer's setup for it.
Future<List<CheckResult>> runDoctor(
  Directory root,
  String appId, {
  bool store = false,
  DoctorProbes probes = const DoctorProbes(),
}) async {
  final List<CheckResult> results = <CheckResult>[];
  final Map<String, Object?>? values = _checkBrandFile(root, appId, results);
  if (values != null) {
    _checkPackage(root, appId, values, results);
    _checkLogo(root, values, results);
    if (!reservedAppIds.contains(appId)) {
      results.add(_checkAssetsFolder(root, appId));
    }
  }
  final Map<String, String>? staging = _checkEnvFiles(root, results);
  if (appId != 'webuddhist' && staging != null) {
    results.add(await _checkServer(staging, appId, probes));
  }
  if (values != null) {
    _checkMicrophone(root, appId, values, results);
    _checkConnectHasSpaces(values, results);
  }
  results.add(await _checkFlutterVersion(root, probes));
  results.add(await _checkAndroidToolchain(probes));
  results.add(_checkLaunchConfiguration(root, appId));
  if (values != null && appId != 'template') {
    _checkPlaceholders(root, appId, values, store, results);
  }
  return results;
}

Map<String, Object?>? _checkBrandFile(
  Directory root,
  String appId,
  List<CheckResult> results,
) {
  final File file = File(_join(_brandDir(root, appId).path, 'brand.json'));
  final String path = _relative(root, file);
  if (!file.existsSync()) {
    results.add(
      CheckResult(
        CheckStatus.fail,
        '$path is missing',
        fix:
            'run `dart run tool/brand.dart new $appId --name "<App name>" '
            '--package <package.name>`',
      ),
    );
    return null;
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (error) {
    results.add(
      CheckResult(
        CheckStatus.fail,
        '$path isn\'t valid JSON',
        fix: error.message,
      ),
    );
    return null;
  }
  if (decoded is! Map<String, Object?>) {
    results.add(
      CheckResult(
        CheckStatus.fail,
        '$path isn\'t a JSON object',
        fix: 'compare it with brand/template/brand.json',
      ),
    );
    return null;
  }

  final Map<String, Object?> brand = decoded;
  final Map<String, Object?> reference =
      jsonDecode(
            File(
              _join(_brandDir(root, 'webuddhist').path, 'brand.json'),
            ).readAsStringSync(),
          )
          as Map<String, Object?>;
  final List<String> missing =
      reference.keys.where((String key) => !brand.containsKey(key)).toList();
  final List<String> unknown =
      brand.keys.where((String key) => !reference.containsKey(key)).toList();
  if (missing.isEmpty && unknown.isEmpty) {
    results.add(
      CheckResult(CheckStatus.pass, '$path has every brand key, and no others'),
    );
  } else {
    results.add(
      CheckResult(
        CheckStatus.fail,
        '$path has the wrong keys',
        fix: <String>[
          if (missing.isNotEmpty) 'add ${missing.join(', ')}',
          if (unknown.isNotEmpty) 'remove ${unknown.join(', ')}',
        ].join('; '),
      ),
    );
  }

  final List<String> invalid = <String>[
    for (final MapEntry<String, Object?> entry in reference.entries)
      if (brand.containsKey(entry.key) &&
          !_validValue(entry.key, entry.value, brand[entry.key]))
        entry.key,
  ];
  results.add(
    invalid.isEmpty
        ? const CheckResult(CheckStatus.pass, 'Every value has the right form')
        : CheckResult(
          CheckStatus.fail,
          'Some values have the wrong form: ${invalid.join(', ')}',
          fix:
              'colours are "0xAARRGGBB", sizes are numbers, switches are '
              'true or false, languages come from brand/README.md',
        ),
  );

  final Object? id = brand['BRAND_ID'];
  if (id == appId && appIdPattern.hasMatch(appId)) {
    results.add(
      CheckResult(CheckStatus.pass, 'BRAND_ID matches the folder name'),
    );
  } else {
    results.add(
      CheckResult(
        CheckStatus.fail,
        'BRAND_ID must be the folder name, "$appId"',
        fix:
            appIdPattern.hasMatch(appId)
                ? 'set BRAND_ID to "$appId"'
                : 'rename the folder: lowercase letters, digits and hyphens, '
                    'starting with a letter',
      ),
    );
  }
  return brand;
}

bool _validValue(String key, Object? reference, Object? value) {
  if (key.startsWith('BRAND_COLOR_')) {
    return value is String && colourPattern.hasMatch(value);
  }
  if (key == 'BRAND_LANGUAGES') {
    if (value is! String || value.trim().isEmpty) return false;
    return value
        .split(',')
        .map((String code) => code.trim())
        .every(knownLanguages.contains);
  }
  return switch (reference) {
    bool _ => value is bool,
    // The build reads sizes as whole numbers: 12.5 would quietly become
    // the default.
    int _ => value is int && value > 0,
    String _ => value is String,
    _ => false,
  };
}

void _checkPackage(
  Directory root,
  String appId,
  Map<String, Object?> values,
  List<CheckResult> results,
) {
  final Object? package = values['BRAND_PACKAGE_NAME'];
  if (package is! String || !packageNamePattern.hasMatch(package)) {
    results.add(
      const CheckResult(
        CheckStatus.fail,
        'BRAND_PACKAGE_NAME isn\'t a package name',
        fix: 'use a reverse domain, like org.example.app',
      ),
    );
    return;
  }
  if (package == 'org.pecha.app' && appId != 'webuddhist') {
    results.add(
      const CheckResult(
        CheckStatus.fail,
        'BRAND_PACKAGE_NAME is WeBuddhist\'s',
        fix: 'give the app its own package name',
      ),
    );
    return;
  }
  results.add(CheckResult(CheckStatus.pass, 'Package name $package'));

  final File firebase = File(
    _join(root.path, 'android', 'app', 'src', 'prod', 'google-services.json'),
  );
  final Set<String> clients = _firebaseAndroidPackages(firebase);
  if (clients.contains(package)) {
    results.add(
      CheckResult(CheckStatus.pass, 'Firebase has an Android app for $package'),
    );
  } else {
    results.add(
      CheckResult(
        CheckStatus.fail,
        'Firebase has no Android app for $package',
        fix:
            'add one in your Firebase project, then save its '
            'google-services.json as android/app/src/prod/google-services.json',
      ),
    );
  }
}

Set<String> _firebaseAndroidPackages(File file) {
  if (!file.existsSync()) return <String>{};
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException {
    return <String>{};
  }
  final Set<String> packages = <String>{};
  final Object? clients =
      decoded is Map<String, Object?> ? decoded['client'] : null;
  if (clients is! List<Object?>) return packages;
  for (final Object? client in clients) {
    if (client case {
      'client_info': {
        'android_client_info': {'package_name': final String name},
      },
    }) {
      packages.add(name);
    }
  }
  return packages;
}

void _checkLogo(
  Directory root,
  Map<String, Object?> values,
  List<CheckResult> results,
) {
  final Object? logo = values['BRAND_LOGO_ASSET'];
  if (logo is! String || logo.isEmpty) return;
  if (!File(_join(root.path, logo)).existsSync()) {
    results.add(
      CheckResult(
        CheckStatus.fail,
        'The logo $logo is missing',
        fix: 'add the image there, or set BRAND_LOGO_ASSET to ""',
      ),
    );
    return;
  }
  // Flutter bundles a listed folder's own files, not its subfolders'.
  final List<String> bundled = _bundledAssets(root);
  final String folder = logo.substring(0, logo.lastIndexOf('/') + 1);
  results.add(
    bundled.contains(logo) || bundled.contains(folder)
        ? CheckResult(CheckStatus.pass, 'The logo $logo is in the app')
        : CheckResult(
          CheckStatus.fail,
          'The logo $logo isn\'t in a folder the app includes',
          fix:
              'move it to the brand\'s assets folder, which pubspec.yaml lists',
        ),
  );
}

List<String> _bundledAssets(Directory root) {
  final File pubspec = File(_join(root.path, 'pubspec.yaml'));
  return pubspec.existsSync()
      ? listedAssets(pubspec.readAsStringSync())
      : <String>[];
}

/// A community app's own images live in `brand/<app>/assets/`, which its
/// pubspec.yaml lists.
CheckResult _checkAssetsFolder(Directory root, String appId) {
  final String folder = 'brand/$appId/assets/';
  final bool listed = _bundledAssets(root).contains(folder);
  final bool exists =
      Directory(_join(_brandDir(root, appId).path, 'assets')).existsSync();
  if (listed && exists) {
    return CheckResult(
      CheckStatus.pass,
      'pubspec.yaml includes the brand\'s images ($folder)',
    );
  }
  if (listed) {
    return CheckResult(
      CheckStatus.fail,
      'pubspec.yaml lists $folder, which is missing, so the build fails',
      fix: 'create the folder with an empty .gitkeep file in it',
    );
  }
  return CheckResult(
    CheckStatus.warn,
    'pubspec.yaml doesn\'t list $folder, so the app can\'t include the '
    'brand\'s own images',
    fix:
        '${exists ? '' : 'create the folder, then '}add "- $folder" under '
        '"flutter: assets:" in pubspec.yaml',
  );
}

/// Checks the three `.env` files and returns `.env.staging`'s values, or null
/// when it's missing. Reports key names only, never values.
Map<String, String>? _checkEnvFiles(Directory root, List<CheckResult> results) {
  final List<String> missing = <String>[
    for (final String name in <String>['.env.dev', '.env.staging', '.env.prod'])
      if (!File(_join(root.path, name)).existsSync()) name,
  ];
  results.add(
    missing.isEmpty
        ? const CheckResult(
          CheckStatus.pass,
          '.env.dev, .env.staging and .env.prod exist',
        )
        : CheckResult(
          CheckStatus.fail,
          'Missing ${missing.join(', ')}',
          fix:
              'pubspec.yaml bundles all three; get them from your lead '
              'developer (the unused ones can hold one comment line)',
          thisComputer: true,
        ),
  );
  final File staging = File(_join(root.path, '.env.staging'));
  if (!staging.existsSync()) return null;

  final Map<String, String> values = <String, String>{};
  final Set<String> repeated = <String>{};
  for (final String raw in staging.readAsLinesSync()) {
    final String line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final int equals = line.indexOf('=');
    if (equals <= 0) continue;
    final String key =
        line
            .substring(0, equals)
            .replaceFirst(RegExp(r'^export\s+'), '')
            .trim();
    String value = line.substring(equals + 1).trim();
    if (value.length >= 2 &&
        (value.startsWith('"') && value.endsWith('"') ||
            value.startsWith("'") && value.endsWith("'"))) {
      value = value.substring(1, value.length - 1);
    }
    if (values.containsKey(key)) repeated.add(key);
    values[key] = value;
  }

  final List<String> empty = <String>[
    for (final String key in requiredStagingKeys)
      if ((values[key] ?? '').isEmpty) key,
  ];
  results.add(
    empty.isEmpty
        ? CheckResult(
          CheckStatus.pass,
          '.env.staging fills in ${requiredStagingKeys.join(', ')}',
        )
        : CheckResult(
          CheckStatus.fail,
          '.env.staging leaves out ${empty.join(', ')}',
          fix: 'get the values from your lead developer',
          thisComputer: true,
        ),
  );
  if (repeated.isNotEmpty) {
    results.add(
      CheckResult(
        CheckStatus.fail,
        '.env.staging has ${repeated.join(', ')} more than once',
        fix: 'keep one line for each',
        thisComputer: true,
      ),
    );
  }
  return values;
}

Future<CheckResult> _checkServer(
  Map<String, String> staging,
  String appId,
  DoctorProbes probes,
) async {
  final String base = staging['BASE_API_URL'] ?? '';
  final Uri? uri = Uri.tryParse(
    '${base.replaceFirst(RegExp(r'/+$'), '')}/languages',
  );
  if (base.isEmpty || uri == null || !uri.hasScheme) {
    return const CheckResult(
      CheckStatus.warn,
      'Didn\'t ask the testing server about the app ID: BASE_API_URL in '
      '.env.staging isn\'t a URL',
      thisComputer: true,
    );
  }
  final ServerAnswer answer = await probes.askServer(uri, appId);
  if (answer.statusCode == null) {
    return CheckResult(
      CheckStatus.warn,
      'Couldn\'t reach the testing server (BASE_API_URL in .env.staging)',
      fix: answer.error ?? 'check your connection and try again',
      thisComputer: true,
    );
  }
  if (answer.statusCode == 400 && answer.body.contains('Unknown application')) {
    return CheckResult(
      CheckStatus.fail,
      'The testing server doesn\'t know the app ID "$appId"',
      fix: 'ask the backend developer to register it',
    );
  }
  final int status = answer.statusCode!;
  if (status < 200 || status >= 300) {
    return CheckResult(
      CheckStatus.warn,
      'The testing server answered $status, so the app ID wasn\'t checked',
      fix: 'check BASE_API_URL in .env.staging, then try again later',
      thisComputer: true,
    );
  }
  return CheckResult(
    CheckStatus.pass,
    'The testing server accepts the app ID "$appId"',
  );
}

void _checkMicrophone(
  Directory root,
  String appId,
  Map<String, Object?> values,
  List<CheckResult> results,
) {
  if (values['BRAND_FEATURE_PRAYER_REQUESTS'] != true) return;
  final File manifest = File(
    _join(_brandDir(root, appId).path, 'android', 'AndroidManifest.xml'),
  );
  if (manifest.existsSync() &&
      removesRecordAudio(manifest.readAsStringSync())) {
    results.add(
      CheckResult(
        CheckStatus.fail,
        'Prayer requests are on, but ${_relative(root, manifest)} removes '
        'RECORD_AUDIO, so voice prayers would fail',
        fix: 'delete the RECORD_AUDIO line there',
      ),
    );
  } else {
    results.add(
      const CheckResult(
        CheckStatus.pass,
        'Prayer requests are on and keep the microphone',
      ),
    );
  }
}

/// For members, Connect is a space page, so it needs spaces.
void _checkConnectHasSpaces(
  Map<String, Object?> values,
  List<CheckResult> results,
) {
  if (values['BRAND_FEATURE_CONNECT'] == true &&
      values['BRAND_FEATURE_SPACES'] != true) {
    results.add(
      const CheckResult(
        CheckStatus.warn,
        'Connect is on but spaces are off: members would see an empty tab',
        fix: 'turn BRAND_FEATURE_SPACES on, or BRAND_FEATURE_CONNECT off',
      ),
    );
  }
}

/// Whether an Android manifest removes the microphone permission.
bool removesRecordAudio(String manifest) {
  final String withoutComments = manifest.replaceAll(
    RegExp(r'<!--.*?-->', dotAll: true),
    '',
  );
  return RegExp(r'<uses-permission\b[^>]*>')
      .allMatches(withoutComments)
      .map((Match match) => match[0]!)
      .any(
        (String tag) =>
            tag.contains('android.permission.RECORD_AUDIO') &&
            RegExp(r'''tools:node\s*=\s*["']remove["']''').hasMatch(tag),
      );
}

Future<CheckResult> _checkFlutterVersion(
  Directory root,
  DoctorProbes probes,
) async {
  final File fvmrc = File(_join(root.path, '.fvmrc'));
  String? pinned;
  if (fvmrc.existsSync()) {
    try {
      final Object? decoded = jsonDecode(fvmrc.readAsStringSync());
      if (decoded is Map<String, Object?> && decoded['flutter'] is String) {
        pinned = decoded['flutter']! as String;
      }
    } on FormatException {
      pinned = null;
    }
  }
  if (pinned == null) {
    return const CheckResult(
      CheckStatus.warn,
      'No Flutter version in .fvmrc to compare with',
    );
  }
  final String? running = await probes.flutterVersion();
  if (running == null) {
    return CheckResult(
      CheckStatus.warn,
      'Couldn\'t tell which Flutter runs this tool; the app needs $pinned',
      fix: 'run it with `fvm dart run tool/brand.dart …`',
      thisComputer: true,
    );
  }
  return running == pinned
      ? CheckResult(CheckStatus.pass, 'Flutter $running, as .fvmrc pins')
      : CheckResult(
        CheckStatus.fail,
        'Flutter $running runs this tool; .fvmrc pins $pinned',
        fix: 'run `fvm install`, then use `fvm flutter` and `fvm dart`',
        thisComputer: true,
      );
}

Future<CheckResult> _checkAndroidToolchain(DoctorProbes probes) async {
  final String? line = await probes.androidToolchain();
  if (line == null) {
    return const CheckResult(
      CheckStatus.warn,
      'Couldn\'t read the Android toolchain from `flutter doctor`',
      thisComputer: true,
    );
  }
  if (line.startsWith('[✓]') || line.startsWith('[√]')) {
    return const CheckResult(CheckStatus.pass, 'Android toolchain is ready');
  }
  return CheckResult(
    line.startsWith('[!]') ? CheckStatus.warn : CheckStatus.fail,
    'Android toolchain isn\'t ready',
    fix: 'run `flutter doctor` and follow what it says',
    thisComputer: true,
  );
}

CheckResult _checkLaunchConfiguration(Directory root, String appId) {
  if (appId == 'webuddhist') {
    return const CheckResult(
      CheckStatus.pass,
      'WeBuddhist runs without a brand flag',
    );
  }
  final File launch = File(_join(root.path, '.vscode', 'launch.json'));
  final String flag = '--dart-define-from-file=brand/$appId/brand.json';
  if (launch.existsSync() && launch.readAsStringSync().contains(flag)) {
    return const CheckResult(
      CheckStatus.pass,
      'A launch configuration in .vscode/launch.json uses the brand file',
    );
  }
  return CheckResult(
    CheckStatus.warn,
    'No launch configuration in .vscode/launch.json uses the brand file',
    fix: 'add one with the args "--flavor", "prod", "$flag"',
  );
}

void _checkPlaceholders(
  Directory root,
  String appId,
  Map<String, Object?> values,
  bool store,
  List<CheckResult> results,
) {
  final Map<String, Object?> template =
      jsonDecode(
            File(
              _join(_brandDir(root, 'template').path, 'brand.json'),
            ).readAsStringSync(),
          )
          as Map<String, Object?>;
  final CheckStatus status = store ? CheckStatus.fail : CheckStatus.warn;
  const String why = 'still the template\'s';

  for (final MapEntry<String, String> entry in placeholderKeys.entries) {
    if (values[entry.key] == template[entry.key]) {
      results.add(
        CheckResult(status, 'The ${entry.value} is $why', fix: entry.key),
      );
    }
  }
  if ((values['BRAND_LOGO_ASSET'] ?? '') == '') {
    results.add(
      CheckResult(
        status,
        'No logo yet: the app shows its first letter',
        fix:
            'put the image in brand/$appId/assets/ and set BRAND_LOGO_ASSET '
            'to its path',
      ),
    );
  }
  if (values['BRAND_WORDMARK_FIRST'] == template['BRAND_WORDMARK_FIRST'] &&
      values['BRAND_WORDMARK_SECOND'] == template['BRAND_WORDMARK_SECOND']) {
    results.add(
      CheckResult(
        status,
        'The wordmark is $why',
        fix: 'BRAND_WORDMARK_FIRST, BRAND_WORDMARK_SECOND',
      ),
    );
  }
  final List<String> colours = <String>[
    for (final String key in template.keys)
      if (key.startsWith('BRAND_COLOR_') && values[key] == template[key]) key,
  ];
  if (colours.isNotEmpty) {
    results.add(
      CheckResult(status, 'Some colours are $why', fix: colours.join(', ')),
    );
  }
  if (_usesTemplateIcon(root, appId)) {
    results.add(
      CheckResult(
        status,
        'The app icon is $why',
        fix:
            'replace the images in brand/$appId/icon/, then run '
            '`dart run flutter_launcher_icons -f '
            'brand/$appId/flutter_launcher_icons.yaml`',
      ),
    );
  }
}

bool _usesTemplateIcon(Directory root, String appId) {
  final File config = File(
    _join(_brandDir(root, appId).path, 'flutter_launcher_icons.yaml'),
  );
  if (!config.existsSync()) return false;
  final RegExpMatch? match = RegExp(
    r'''^\s*image_path:\s*["']?([^"'\n]+)["']?\s*$''',
    multiLine: true,
  ).firstMatch(config.readAsStringSync());
  if (match == null) return false;
  final File icon = File(_join(root.path, match[1]!.trim()));
  final File templateIcon = File(
    _join(_brandDir(root, 'template').path, 'icon', 'app_icon.png'),
  );
  if (!icon.existsSync() || !templateIcon.existsSync()) return false;
  final List<int> a = icon.readAsBytesSync();
  final List<int> b = templateIcon.readAsBytesSync();
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The version of the Flutter whose Dart runs this tool.
Future<String?> runningFlutterVersion() async {
  // Dart runs from <flutter>/bin/cache/dart-sdk/bin/.
  final Directory cache =
      File(Platform.resolvedExecutable).parent.parent.parent;
  final File version = File(_join(cache.path, 'flutter.version.json'));
  if (version.existsSync()) {
    try {
      final Object? decoded = jsonDecode(version.readAsStringSync());
      if (decoded is Map<String, Object?> &&
          decoded['frameworkVersion'] is String) {
        return decoded['frameworkVersion']! as String;
      }
    } on FormatException {
      // Fall through to asking flutter.
    }
  }
  try {
    final ProcessResult result = await Process.run(_flutterCommand(), <String>[
      '--version',
      '--machine',
    ], runInShell: true);
    final Object? decoded = jsonDecode(result.stdout.toString());
    if (decoded is Map<String, Object?> &&
        decoded['frameworkVersion'] is String) {
      return decoded['frameworkVersion']! as String;
    }
  } on Object {
    return null;
  }
  return null;
}

/// `flutter doctor`'s Android toolchain line, like
/// `[✓] Android toolchain - develop for Android devices`.
Future<String?> androidToolchainLine() async {
  try {
    final ProcessResult result = await Process.run(_flutterCommand(), <String>[
      'doctor',
    ], runInShell: true);
    for (final String line in const LineSplitter().convert(
      result.stdout.toString(),
    )) {
      if (line.contains('Android toolchain')) return line.trim();
    }
  } on Object {
    return null;
  }
  return null;
}

/// The Flutter next to the Dart running this tool, else the one on PATH.
String _flutterCommand() {
  final Directory flutterBin =
      File(Platform.resolvedExecutable).parent.parent.parent.parent;
  final File flutter = File(
    _join(flutterBin.path, Platform.isWindows ? 'flutter.bat' : 'flutter'),
  );
  return flutter.existsSync() ? flutter.path : 'flutter';
}

/// GETs [uri] with `X-Application: <appId>`.
Future<ServerAnswer> requestWithAppId(Uri uri, String appId) async {
  final HttpClient client =
      HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final HttpClientRequest request = await client.getUrl(uri);
    request.headers
      ..set('X-Application', appId)
      ..set('Accept', 'application/json');
    final HttpClientResponse response = await request.close().timeout(
      const Duration(seconds: 20),
    );
    final String body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
    return ServerAnswer(statusCode: response.statusCode, body: body);
  } on Object catch (error) {
    return ServerAnswer(error: error.runtimeType.toString());
  } finally {
    client.close(force: true);
  }
}

// ---------------------------------------------------------------------------
// sha1
// ---------------------------------------------------------------------------

/// Where to look for `keytool`, first match wins.
List<String> keytoolCandidates(Map<String, String> environment) {
  final String exe = Platform.isWindows ? 'keytool.exe' : 'keytool';
  final String? javaHome = environment['JAVA_HOME'];
  return <String>[
    if (javaHome != null && javaHome.isNotEmpty) _join(javaHome, 'bin', exe),
    if (Platform.isMacOS)
      '/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool',
    if (Platform.isWindows)
      r'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe',
  ];
}

Future<int> printDebugKeyFingerprints() async {
  final Map<String, String> environment = Platform.environment;
  final String home = environment['HOME'] ?? environment['USERPROFILE'] ?? '';
  final File keystore = File(_join(home, '.android', 'debug.keystore'));
  if (!keystore.existsSync()) {
    stderr.writeln(
      'No debug key yet (${keystore.path}). Build the app for Android once, '
      'then run this again.',
    );
    return 1;
  }
  final String keytool = keytoolCandidates(environment).firstWhere(
    (String path) => File(path).existsSync(),
    orElse: () => 'keytool',
  );
  final ProcessResult result;
  try {
    result = await Process.run(keytool, <String>[
      '-list',
      '-v',
      '-keystore',
      keystore.path,
      '-alias',
      'androiddebugkey',
      '-storepass',
      'android',
    ], runInShell: true);
  } on ProcessException {
    stderr.writeln(
      'Couldn\'t find keytool. Install Android Studio, or set JAVA_HOME.',
    );
    return 1;
  }
  final List<String> fingerprints =
      const LineSplitter()
          .convert(result.stdout.toString())
          .map((String line) => line.trim())
          .where(
            (String line) =>
                line.startsWith('SHA1:') || line.startsWith('SHA256:'),
          )
          .toList();
  if (result.exitCode != 0 || fingerprints.isEmpty) {
    stderr.writeln(result.stderr.toString().trim());
    stderr.writeln('keytool couldn\'t read the debug key.');
    return 1;
  }
  stdout
    ..writeln(
      'This computer\'s debug key, for Firebase (Google and phone '
      'sign-in):',
    )
    ..writeAll(fingerprints.map((String line) => '  $line'), '\n')
    ..writeln();
  return 0;
}

// ---------------------------------------------------------------------------
// Command line
// ---------------------------------------------------------------------------

class ParsedArguments {
  ParsedArguments(List<String> arguments) {
    for (int i = 0; i < arguments.length; i++) {
      final String argument = arguments[i];
      if (!argument.startsWith('--')) {
        positional.add(argument);
        continue;
      }
      final int equals = argument.indexOf('=');
      final String name = equals < 0 ? argument : argument.substring(0, equals);
      if (_valueOptions.contains(name)) {
        if (equals >= 0) {
          options[name] = argument.substring(equals + 1);
        } else if (i + 1 < arguments.length) {
          options[name] = arguments[++i];
        } else {
          throw UsageException('$name needs a value.');
        }
      } else if (_flagOptions.contains(name) && equals < 0) {
        flags.add(name);
      } else {
        throw UsageException('Unknown option: $argument');
      }
    }
  }

  static const Set<String> _valueOptions = <String>{
    '--name',
    '--package',
    '--root',
  };
  static const Set<String> _flagOptions = <String>{'--store', '--help'};

  final List<String> positional = <String>[];
  final Map<String, String> options = <String, String>{};
  final Set<String> flags = <String>{};
}

Future<void> main(List<String> arguments) async {
  try {
    final ParsedArguments parsed = ParsedArguments(arguments);
    if (parsed.positional.isEmpty || parsed.flags.contains('--help')) {
      _printUsage();
      exitCode =
          parsed.positional.isEmpty && !parsed.flags.contains('--help')
              ? 64
              : 0;
      return;
    }
    final String command = parsed.positional.first;
    final Directory root =
        parsed.options.containsKey('--root')
            ? Directory(parsed.options['--root']!).absolute
            : _findRepositoryRoot();

    switch (command) {
      case 'new':
        if (parsed.positional.length != 2 ||
            !parsed.options.containsKey('--name') ||
            !parsed.options.containsKey('--package')) {
          throw const UsageException(
            'new needs an app ID, --name and --package.',
          );
        }
        createBrand(
          root,
          appId: parsed.positional[1],
          name: parsed.options['--name']!,
          packageName: parsed.options['--package']!,
        ).forEach(stdout.writeln);
      case 'doctor':
        if (parsed.positional.length != 2) {
          throw const UsageException('doctor needs an app ID.');
        }
        final String appId = parsed.positional[1];
        final List<CheckResult> results = await runDoctor(
          root,
          appId,
          store: parsed.flags.contains('--store'),
        );
        stdout.writeln('Brand doctor: $appId');
        results.map((CheckResult r) => r.line).forEach(stdout.writeln);
        final int failures =
            results
                .where((CheckResult r) => r.status == CheckStatus.fail)
                .length;
        final int warnings =
            results
                .where((CheckResult r) => r.status == CheckStatus.warn)
                .length;
        stdout.writeln();
        stdout.writeln(
          failures == 0 && warnings == 0
              ? 'All good.'
              : '$failures to fix, $warnings to look at.',
        );
        if (failures > 0) exitCode = 1;
      case 'sha1':
        exitCode = await printDebugKeyFingerprints();
      default:
        throw UsageException('Unknown command: $command');
    }
  } on UsageException catch (error) {
    stderr
      ..writeln(error.message)
      ..writeln();
    _printUsage();
    exitCode = 64;
  } on BrandException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  }
}

void _printUsage() {
  stdout.writeln('''
Usage:
  dart run tool/brand.dart new <app-id> --name "<App name>" --package <package.name>
      Makes brand/<app-id>/ from the template and adds a launch configuration.
  dart run tool/brand.dart doctor <app-id> [--store]
      Checks the brand folder and this computer's setup. --store also fails
      on values still the template's.
  dart run tool/brand.dart sha1
      Prints this computer's debug key fingerprints, for Firebase.

  --root <folder>  run on another copy of the repo''');
}

// ---------------------------------------------------------------------------
// Files
// ---------------------------------------------------------------------------

Directory _findRepositoryRoot() {
  Directory current = Directory.current.absolute;
  while (true) {
    if (File(_join(current.path, 'pubspec.yaml')).existsSync() &&
        Directory(_join(current.path, 'brand')).existsSync()) {
      return current;
    }
    final Directory parent = current.parent;
    if (parent.path == current.path) {
      throw const UsageException(
        'Run this inside the app repo, or pass --root.',
      );
    }
    current = parent;
  }
}

Directory _brandDir(Directory root, String appId) =>
    Directory(_join(root.path, 'brand', appId));

String _join(
  String first, [
  String? a,
  String? b,
  String? c,
  String? d,
  String? e,
]) => <String?>[
  first,
  a,
  b,
  c,
  d,
  e,
].whereType<String>().join(Platform.pathSeparator);

String _relative(Directory root, FileSystemEntity entity) {
  final String prefix = '${root.path}${Platform.pathSeparator}';
  final String path =
      entity.path.startsWith(prefix)
          ? entity.path.substring(prefix.length)
          : entity.path;
  return path.replaceAll(Platform.pathSeparator, '/');
}

void _copyDirectory(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final FileSystemEntity entity in from.listSync()) {
    final String name = entity.uri.pathSegments.lastWhere(
      (String segment) => segment.isNotEmpty,
    );
    if (entity is Directory) {
      _copyDirectory(entity, Directory(_join(to.path, name)));
    } else if (entity is File) {
      entity.copySync(_join(to.path, name));
    }
  }
}
