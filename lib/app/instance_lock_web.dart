/// Web: one tab per browser is the instance lock (WebRuntime.holdSingleTab
/// in main.dart); nothing else to hold.
Future<bool> holdAppInstance(Future<String> Function() uiLocale) async => true;
