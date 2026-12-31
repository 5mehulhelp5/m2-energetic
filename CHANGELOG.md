<!-- markdownlint-disable MD024 -->
# Changelog

## [1.2.1]

### Changed

- **Documented PDP speed improvement** — `README.md` now reports the achievable improvement as 150 ms+ (previously 130 ms+) for feature-rich Magento projects with extensive functionality on product pages.
- **Changelog lint directive** — `CHANGELOG.md` starts with `<!-- markdownlint-disable MD024 -->`, allowing repeated release headings.

### Full Changelog

[https://github.com/EnergeticSQL/m2-energetic/compare/1.2.0...1.2.1](https://github.com/EnergeticSQL/m2-energetic/compare/1.2.0...1.2.1)

## [1.2.0]

### Added

- **Native scheduler binary selection** — new `scheduler_binary` option in `var/energetic/scheduler/config.toml`, read by `SchedulerConfigProvider::getSchedulerBinary()`. `"native"` (default) selects the statically linked `m2energetic-scheduler-native-linux-amd64` / `-arm64` binary, `"go"` selects the existing Go binary; unknown values fall back to `"native"`.
- **Native scheduler binaries** — `bin/m2energetic-scheduler-native-linux-amd64` and `bin/m2energetic-scheduler-native-linux-arm64`, built statically so no runtime libraries are required on the host.
- **Scheduler config tests** — new `SchedulerConfigProviderBinaryTest` (default, explicit `go`, unknown value, case and whitespace normalization) and additional `SchedulerBinaryWrapperTest` cases covering the native platform mapping and the provider-based selection.

### Changed

- **Scheduler wrapper uses `SchedulerConfigProvider`** — `bin/m2energetic-scheduler` no longer duplicates the `config.toml` parsing; it resolves the selected binary through `SchedulerConfigProvider::getSchedulerBinary()`.
- **TOML parsing of the scheduler config** — `SchedulerConfigProvider` now reads only top-level keys and strips trailing `# comments` outside quoted values, matching the Go and C++ config readers.
- **Schedules regenerated** — all 80 schedule files under `_files/schedules/` were refreshed after the SQL fix below, including the new `attribute_id_*` input names.

### Fixed

- **Bundle product SQL segment inside `IF(...)` clause** — the bundle salable/required check now computes the condition in a derived table instead of placing a `%[...]` placeholder inside an `IF(...)` expression, which broke the segment-aware query planner.
- **Attribute list SQL templates** — `eav_attribute` lookups use explicit `attribute_code <> 'cost' AND attribute_code <> 'price'` conditions instead of `NOT ... IN (...)`, keeping the generated SQL compatible with the segment scanner.

### Full Changelog

[https://github.com/EnergeticSQL/m2-energetic/compare/1.0.1...1.2.0](https://github.com/EnergeticSQL/m2-energetic/compare/1.0.1...1.2.0)
