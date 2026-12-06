# E0840 — `ILCE-7C` 2.03 & `ILCE-7M3` 4.04 `LVM2` `FilmSimulations.mod`, `cc_buf_idx_pa`, & `MovieNR.mod` Packages

- **Date:** 2026-12-06
- **Scope:** Wire `a7c_203` `cc_buf_idx_pa`, rebuild `mods/ilce_7c_203/FilmSimulations.mod` and `mods/ilce_7m3/FilmSimulations.mod` with full `LVM2` (`pp_*` + `cc_out*`), add `mods/movie_nr/build_macos.sh`, package `MovieNR.mod` for `ilce_7c_203` and `ilce_7m3`, and wire into CI and Mod Manager.

## Verified Additions

- **`a7c_203` `cc_buf_idx_pa = 0x0454EA77`:**
  - Decoded from `av-cam.bin` (`0c77df57...`) double-buffer getter `0x63b13fdc` (`stride = 0x1280`, `buf0 = 0x64457B5C`, `cc_out0_idx_pa - buf0 = 0x344`, `idx_va = 0x6454EA77`).
  - Confirmed live in `-M sony-a7c` `liro_pp_off.bin[0x0454EA77] == 1`.
  - Wired into [a7c_203.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7c_203.toml), [bionz-preset/src/lib.rs](../../apps/isp-studio/crates/bionz-preset/src/lib.rs), [bionz-target/src/lib.rs](../../apps/isp-studio/crates/bionz-target/src/lib.rs), and [tests/test_target_profiles.py](../../tests/test_target_profiles.py).
- **Rebuilt `LVM2` `FilmSimulations.mod` packages (13 looks, `movie_pp8_embedded: true`):**
  - `mods/ilce_7c_203/FilmSimulations.mod`: `93,196 B`, SHA-256 `575d922ac97165622ad61d8986e9fe86a744b0f27325956e024a731bf203bacf`.
  - `mods/ilce_7m3/FilmSimulations.mod`: `93,196 B`, SHA-256 `3bd90ac0e48663bb661ab122e028866cbd4669a05e3066020da60cb363a3792b`.
  - Extended `TestShippedFullFrameFilmSimulations` in [mods/film_sims/live_picker/test_mod_v2_unicorn.py](../../mods/film_sims/live_picker/test_mod_v2_unicorn.py) to verify `STD` (`pp_mode=0`) -> `PP8` (`pp_mode=1, pp_color=11, pp_gamma=12`) auto-detection, live `cc_out` Copy-1 (`idx_pa + 0x50`) & Copy-2 writes, `u16` EC sentinel preservation (`a7m3_404`), and `OFF` stock restore (`62/62 PASS`).
- **`MovieNR.mod` macOS build & Mod Manager / CI integration:**
  - Added [mods/movie_nr/build_macos.sh](../../mods/movie_nr/build_macos.sh) (zero NEON, `-mfpu=none`) and packaged `mods/ilce_7c_203/MovieNR.mod` (`5,184 B`, SHA-256 `59ed9ac8a538f5a49205089821b7519110ee953f9dfc4004b309fc2481d6de2d`) and `mods/ilce_7m3/MovieNR.mod` (`5,184 B`, SHA-256 `a7e9ed5b1c4a404c078149e93b839b16c1f91f3588e3b00df5ec4fe514bb989f`).
  - Wired `movie_nr` into `BUILTIN_RUNTIME_MODS_ILCE7C_203` & `BUILTIN_RUNTIME_MODS_ILCE7M3` in [catalog.py](../../src/a6400/mod_manager/catalog.py), [test_mod_manager.py](../../tests/test_mod_manager.py), and `movie_nr` + `liveview_quality` (`a7c_203`, `a7m3_404`) into [.github/workflows/ci.yml](../../.github/workflows/ci.yml).

## Verification

- `cargo test --workspace --manifest-path apps/isp-studio/Cargo.toml --exclude bionz-gpu -- --skip chart_develops_identically_on_gpu_and_cpu --skip render_worker_keeps_only_the_newest_request` -> PASS.
- `./venv/bin/python -m unittest mods.film_sims.live_picker.test_mod_v2_unicorn tests.test_target_profiles tests.test_mod_manager tests.test_repository_layout -q` -> PASS.
- `./venv/bin/python -m tools.research.knowledge_map check` & `./venv/bin/python -m tools.research.ci_check --summary` -> `6/6 PASS`.
