/// No database files in the browser build.
void scrubSyncKeysInFile(String path, List<String> keys) =>
    throw UnsupportedError('database files are not available in the browser build');
