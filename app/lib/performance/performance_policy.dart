// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

enum DeviceTier { low, medium, high }

enum PerformanceMode { auto, full, light }

class PerformanceSnapshot {
  const PerformanceSnapshot({
    this.sequence = -1,
    this.device = const {},
    this.thermal = const {},
    this.loaded = false,
    this.available = false,
  });

  factory PerformanceSnapshot.fromMap(Map<Object?, Object?> raw) {
    Map<String, Object?> section(Object? value) => value is Map
        ? {
            for (final entry in value.entries)
              if (entry.key is String) entry.key as String: entry.value,
          }
        : const {};
    return PerformanceSnapshot(
      sequence: (raw['sequence'] as num?)?.toInt() ?? 0,
      device: section(raw['device']),
      thermal: section(raw['thermal']),
      loaded: raw['device'] is Map,
      available: true,
    );
  }

  final int sequence;
  final Map<String, Object?> device;
  final Map<String, Object?> thermal;
  final bool loaded;
  final bool available;

  DeviceTier get tier =>
      DeviceTier.values.asNameMap()[device['tier']] ?? DeviceTier.medium;

  bool get thermalLightweight => thermal['lightweight'] == true;
  bool get powerSave => thermal['powerSave'] == true;
  int? get thermalStatus => (thermal['status'] as num?)?.toInt();
  double? get thermalHeadroom => (thermal['headroom'] as num?)?.toDouble();
  double? get maxRefreshRateHz =>
      (device['maxRefreshRateHz'] as num?)?.toDouble();

  Map<String, Object?> toMap() => {
    'available': available,
    'loaded': loaded,
    'device': device,
    'thermal': thermal,
  };
}

enum RefreshRateMode { auto, max, system }

class PerformancePrefs {
  const PerformancePrefs({
    this.mode = PerformanceMode.auto,
    this.blur,
    this.animations,
    this.fluid,
    this.progressiveBlur,
    this.refreshRate = RefreshRateMode.auto,
    this.loaded = false,
  });

  final PerformanceMode mode;
  final bool? blur;
  final bool? animations;
  final bool? fluid;
  final bool? progressiveBlur;
  final RefreshRateMode refreshRate;
  final bool loaded;

  bool get hasEffectOverrides =>
      blur != null ||
      animations != null ||
      fluid != null ||
      progressiveBlur != null;

  PerformancePrefs copyWith({
    PerformanceMode? mode,
    bool? blur,
    bool? animations,
    bool? fluid,
    bool? progressiveBlur,
    RefreshRateMode? refreshRate,
    bool? loaded,
    bool resetEffects = false,
  }) => PerformancePrefs(
    mode: mode ?? this.mode,
    blur: resetEffects ? null : blur ?? this.blur,
    animations: resetEffects ? null : animations ?? this.animations,
    fluid: resetEffects ? null : fluid ?? this.fluid,
    progressiveBlur: resetEffects ? null : progressiveBlur ?? this.progressiveBlur,
    refreshRate: refreshRate ?? this.refreshRate,
    loaded: loaded ?? this.loaded,
  );
}

class PerformanceDefaults {
  const PerformanceDefaults({
    required this.lightweight,
    required this.blur,
    required this.reduceMotion,
    required this.fluidMotion,
    required this.progressiveBlur,
  });

  factory PerformanceDefaults.resolve(
    PerformanceSnapshot snapshot,
    PerformancePrefs prefs,
  ) {
    final hotOrSave = snapshot.thermalLightweight || snapshot.powerSave;
    final light =
        hotOrSave ||
        switch (prefs.mode) {
          PerformanceMode.auto => snapshot.tier == DeviceTier.low,
          PerformanceMode.full => false,
          PerformanceMode.light => true,
        };
    final blur = prefs.blur ?? !light;
    final reduceMotion = !(prefs.animations ?? !light);
    return PerformanceDefaults(
      lightweight: light,
      blur: blur,
      reduceMotion: reduceMotion,
      fluidMotion: !reduceMotion && (prefs.fluid ?? !light),
      progressiveBlur:
          blur && !reduceMotion && (prefs.progressiveBlur ?? !light),
    );
  }

  final bool lightweight;
  final bool blur;
  final bool reduceMotion;
  final bool fluidMotion;
  final bool progressiveBlur;
}
