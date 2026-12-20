import 'package:flutter_pecha/core/brand/brand.dart';

/// The backend's application slug for WeBuddhist. WeBuddhist sends no app ID:
/// the backend treats a request without one as WeBuddhist's
/// (`pecha_api/applications/applications_constants.py`).
const String webuddhistAppId = 'webuddhist';

/// Request headers that tell the API which app is asking: `X-Application`
/// for a community app, none for WeBuddhist. The API then shows only the
/// spaces linked to that app.
Map<String, String> appIdHeaders([String appId = Brand.id]) =>
    appId == webuddhistAppId ? const {} : {'X-Application': appId};

/// The same for a WebSocket, which carries no headers: an `application`
/// query parameter.
Map<String, String> appIdQueryParameters([String appId = Brand.id]) =>
    appId == webuddhistAppId ? const {} : {'application': appId};
