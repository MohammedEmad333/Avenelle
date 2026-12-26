import 'dart:convert';

import 'package:flutter/services.dart';

import 'avatar/avatar_state.dart';

/// Settings that belong to this phone rather than the account: they survive
/// sign-out, app restarts and reinstalls.
class DevicePreferences {
  const DevicePreferences({
    this.arabic = false,
    this.tone = 'balanced',
    this.avatar = const AvatarPreferences(),
  });

  final bool arabic;
  final String tone;
  final AvatarPreferences avatar;

  static const tones = {'balanced', 'warm', 'concise'};

  String encode() => jsonEncode({
    'arabic': arabic,
    'tone': tone,
    'avatar': {
      'visible': avatar.visible,
      'animate': avatar.animate,
      'reducedMotion': avatar.reducedMotion,
      'large': avatar.large,
      'threeD': avatar.threeD,
    },
  });

  /// Unknown or damaged values fall back to the defaults one by one.
  static DevicePreferences decode(String data) {
    final json = jsonDecode(data);
    if (json is! Map) return const DevicePreferences();
    final avatar = json['avatar'] is Map ? json['avatar'] as Map : const {};
    bool flag(Map source, String key, bool fallback) =>
        source[key] is bool ? source[key] as bool : fallback;
    const defaults = AvatarPreferences();
    return DevicePreferences(
      arabic: flag(json, 'arabic', false),
      tone: tones.contains(json['tone']) ? json['tone'] as String : 'balanced',
      avatar: AvatarPreferences(
        visible: flag(avatar, 'visible', defaults.visible),
        animate: flag(avatar, 'animate', defaults.animate),
        reducedMotion: flag(avatar, 'reducedMotion', defaults.reducedMotion),
        large: flag(avatar, 'large', defaults.large),
        threeD: flag(avatar, 'threeD', defaults.threeD),
      ),
    );
  }
}

abstract interface class PreferenceStore {
  Future<String?> read();
  Future<void> write(String data);
}

/// Kept in the app's no-backup storage like the other device stores.
class AndroidPreferenceStore implements PreferenceStore {
  const AndroidPreferenceStore();

  static const _channel = MethodChannel('avenelle/preferences');
  // The native store is keyed by a UUID; this device has a single slot.
  static const _slot = {'owner': '00000000-0000-4000-8000-000000000001'};

  @override
  Future<String?> read() => _channel.invokeMethod<String>('read', _slot);

  @override
  Future<void> write(String data) =>
      _channel.invokeMethod<void>('write', {..._slot, 'data': data});
}
