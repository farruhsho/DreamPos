import 'dart:typed_data';

/// No native sound API here (the browser build).
bool playWav(Uint8List wav) => false;
