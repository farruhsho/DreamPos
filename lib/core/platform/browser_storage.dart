// Storage of the browser build (docs/WEB.md): small values in localStorage
// ([LocalKv]) and binary files (product photos, invoice photos, a staged
// restore, safety copies) in IndexedDB ([BlobStore]). Native builds keep
// using files next to the database and never construct these.
export 'web/browser_storage_io.dart' if (dart.library.js_interop) 'web/browser_storage_web.dart';
