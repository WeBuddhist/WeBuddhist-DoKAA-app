/// Microsoft Clarity, or a no-op stand-in on web.
///
/// clarity_flutter doesn't compile to JavaScript (its xxh3 dependency uses
/// 64-bit integer literals), so the web build gets [clarity_web_stub.dart].
/// Import this file instead of `package:clarity_flutter`.
library;

export 'package:clarity_flutter/clarity_flutter.dart'
    if (dart.library.js_interop) 'clarity_web_stub.dart'
    show
        Clarity,
        ClarityConfig,
        ClarityMask,
        ClarityUnmask,
        ClarityWidget,
        LogLevel;
