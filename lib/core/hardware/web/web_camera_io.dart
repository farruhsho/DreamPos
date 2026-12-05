import 'dart:typed_data';

/// Browser camera capture; native builds never use it (Android takes photos
/// through `DeviceChannel.takePhoto`).
Future<Uint8List?> captureWebCameraPhoto({Duration? cancelAfterReturn}) =>
    throw UnsupportedError('browser build only');
