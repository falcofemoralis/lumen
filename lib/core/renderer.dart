import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const MethodChannel _channel = MethodChannel('lumen/renderer');

/// Whether the app is drawn in the compatibility mode (see Renderer.kt), which is of this
/// device and not among the settings: it is needed before there is any Dart. Null where there
/// is nothing to choose.
final FutureProvider<bool?> compatibleRendererProvider =
    FutureProvider<bool?>((ref) => _channel.invokeMethod<bool>('isCompatible'));

/// Restarts the app: the renderer is picked once, as it starts.
Future<void> setCompatibleRenderer(bool value) => _channel.invokeMethod<void>('setCompatible', value);
