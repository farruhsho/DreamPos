// Browser-only services of the web build (docs/WEB.md): durable storage,
// one active tab, the «leave page?» guard and the deployed version. Native
// builds get no-ops.
export 'web/web_runtime_io.dart' if (dart.library.js_interop) 'web/web_runtime_web.dart';
