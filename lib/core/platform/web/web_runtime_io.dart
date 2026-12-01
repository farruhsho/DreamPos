/// Browser services; every member is a no-op in a native build.
abstract final class WebRuntime {
  static Future<bool?> persistStorage() async => null;

  static Future<bool> holdSingleTab({bool steal = false, void Function()? onLost}) async => true;

  static void setLeaveGuard(bool Function()? warn) {}

  static Future<({String version, int build})?> deployedVersion() async => null;

  static void reload() {}
}
