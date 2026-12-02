#pragma once
#include "GardenSafety.h"

namespace garden {
// A single versioned NVS blob keeps both intervals consistent across a reset.
struct StoredIntervals {
  uint32_t version;
  IrrigationSettings values;
};

template<typename Storage>
bool loadIntervals(Storage& storage, IrrigationSettings& settings) {
  if (!storage.isKey("intervals")) {
    return settings.valid();
  }
  struct LegacyIntervals { uint32_t version, minutes, seconds; };
  if (storage.getBytesLength("intervals") == sizeof(LegacyIntervals)) {
    LegacyIntervals legacy{};
    if (storage.getBytes("intervals", &legacy, sizeof(legacy)) != sizeof(legacy) ||
        legacy.version != 1) return false;
    settings.automaticMinutes = legacy.minutes;
    settings.manualCooldownSeconds = legacy.seconds;
    return settings.valid();
  }
  StoredIntervals stored{};
  if (storage.getBytesLength("intervals") != sizeof(stored) ||
      storage.getBytes("intervals", &stored, sizeof(stored)) != sizeof(stored) ||
      stored.version != 2 || !stored.values.valid()) return false;
  settings = stored.values;
  return true;
}

template<typename Storage>
bool saveIntervals(Storage& storage, const IrrigationSettings& values) {
  if (!values.valid()) return false;
  const StoredIntervals stored{2, values};
  return storage.putBytes("intervals", &stored, sizeof(stored)) == sizeof(stored);
}
}  // namespace garden
