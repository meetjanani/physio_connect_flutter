/// Browser push helpers. Real implementation on web, no-ops elsewhere.
export 'web_push_bridge_stub.dart'
    if (dart.library.js_interop) 'web_push_bridge_web.dart';
