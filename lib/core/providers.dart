import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'device.dart';
import 'storage.dart';

/// Initialized in `main` before the app starts and injected with overrides.
final Provider<AppStorage> storageProvider =
    Provider<AppStorage>((ref) => throw UnimplementedError('storageProvider is set in main'));

final Provider<DeviceInfo> deviceProvider =
    Provider<DeviceInfo>((ref) => throw UnimplementedError('deviceProvider is set in main'));
