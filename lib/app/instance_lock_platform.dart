// One running copy per store, per platform (docs/WEB.md): the desktop file
// lock of app/instance_lock.dart natively; in the browser the single-tab
// lock of WebRuntime.holdSingleTab (main.dart) plays that part, so the web
// side holds nothing here.
export 'instance_lock_io.dart' if (dart.library.js_interop) 'instance_lock_web.dart';
