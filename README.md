# WindowManager Build Scripts

Build and environment setup scripts for the windowsmanager project.

## Scripts

### `setup_env.sh` — Check & install build prerequisites

Checks the host for required build tools and system packages, then prompts to install any missing ones.

```bash
./setup_env.sh              # interactive: check + ask before install
./setup_env.sh --check      # check only, no install
./setup_env.sh --install    # check + install without prompting
```

Checks performed:
- **Phase 1** — Build toolchain: cmake, gcc, g++, pkg-config, make
- **Phase 2** — System packages (apt): libegl-dev, libcairo2-dev, libjpeg-turbo8-dev, libgles-dev
- **Phase 3** — Third-party SDK: wayland, weston, IVI artifacts in `sdk/thirdparty/weston`

### `build_cvios.sh` — Build & install windowsmanager

Compiles the windowsmanager project using the cvios SDK and third-party dependencies,
then **installs** the artifacts to `output/windowsmanager/`.

```bash
./build_cvios.sh                    # Debug build, install to output/windowsmanager/
./build_cvios.sh Release            # Release build
./build_cvios.sh Debug /tmp/mybuild # Custom build directory
```

Build output layout (`output/windowsmanager/`):
```
windowsmanager/
├── bin/          — executables (wm-daemon, wm-navibar, wm-ctl, ...)
├── lib/          — shared libraries (libwm_common.so, libwm_window.so, ...)
├── modules/      — weston modules (wm-transition.so)
├── scripts/      — run scripts + wm_env.sh
└── res/          — images (navibar icons, statusbar icons, ...)
```

Runtime setup: source `scripts/wm_env.sh` before running any binary:
```bash
cd output/windowsmanager
. scripts/wm_env.sh               # sets WAYLAND_DISPLAY + LD_LIBRARY_PATH
bin/wm-ctl apps                   # list registered apps
bin/wm-ctl focus 1200             # focus a surface
bin/wm-navibar                    # or: ./run_navibar.sh
```

Sets `PKG_CONFIG_PATH` to look in `sdk/thirdparty/weston` first, so wayland/weston/IVI
libraries and headers resolve from the bundled SDK rather than system paths.

## Repository layout

```
repo_test/
├── build/                       # this repository
│   ├── setup_env.sh
│   ├── build_cvios.sh
│   └── README.md
├── output/                      # build artifacts (auto-generated)
│   ├── wm-navibar
│   ├── wm-ctl
│   ├── wm-daemon
│   ├── libwm_common.so
│   ├── libwm_window.so
│   └── wm-transition.so
├── sdk/
│   ├── cvios/                   # cvi-lib-log, spdlog, etc.
│   └── thirdparty/weston/       # wayland, weston, IVI pre-built artifacts
└── src/windowsmanager/          # source code
```

## Usage on a fresh machine

```bash
repo sync
cd build
./setup_env.sh
./build_cvios.sh
```
