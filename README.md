# 📐 BlaiseNotebook

**BlaiseNotebook** is a pioneering, interactive web-based computational notebook environment for the **Object Pascal** ecosystem (similar to Jupyter Notebook and Google Colab), engineered specifically for **Data Science**, **Artificial Intelligence**, and **High-Performance Scientific Computing**.

By unifying the reactive Single File Component architecture of **BlaiseVue**, hardware-accelerated charting via **Chart.js (`<bv-chart>`)**, ultra-fast asynchronous execution through **Synopse mORMot 2**, native **Free Pascal** mathematical routines, and a 100% cross-platform, zero-dependency bridge to the Python scientific stack (`numpy`, `pandas`, `scikit-learn`), BlaiseNotebook brings modern exploratory data analysis to Object Pascal developers on **Windows, Linux, and macOS**.

<p align="center">
  <img src="docs/images/blaisenotebook_demo.gif" alt="BlaiseNotebook Interactive Demo" width="920" style="border-radius: 8px; box-shadow: 0 4px 12px rgba(0,0,0,0.15);" />
</p>

---

## ✨ Key Features & Capabilities

- 🔄 **Persistent Stateful Kernel (Shared Daemon)**: Variables and DataFrames created in Cell 1 (e.g. `DF := TPyDataFrame.Create('sales');`) remain live in memory and instantly accessible in subsequent cells without re-running. The session can be reset anytime with **`🔄 Restart Kernel`**.
- ⚡ **Zero-Delay Compilation Cache**: Fast SHA-1 cryptographic signature caching in `uCodeRunner.pas`. Cells with unchanged source skip FPC compilation entirely (0ms compile overhead), dropping execution latency to ~30ms (a 12x speedup).
- 🌍 **100% Cross-Platform & Portable (Windows / Linux)**: Zero hardcoded paths and zero external Lazarus IDE packages required (`Python4Lazarus` is no longer needed). Compiles out-of-the-box with standard **Free Pascal (FPC 3.2.2+)**.
- 🛡️ **Optional DelSafe Language Support (FPC Backend)**: Mix **Object Pascal** and memory-safe **DelSafe** code cells inside the same notebook. DelSafe cells are transpiled via `delsafec emit pascal` and executed through the exact same **Free Pascal** toolchain, SHA-1 cache, `@@BLAISE_PAYLOAD@@:` visualizations (`blaise_nb.dels`), and shared persistent Python daemon. 100% optional and auto-detected from `BLAISE_DELSAFE_EXE`, `PATH`, or a sibling `../DelSafe/bin` directory.
- 🛠️ **Official `bvnb` CLI (Diagnostics, Build & Git Auto-Updater)**: Built-in command-line tool inspired by BlaiseVue's `bv` CLI for environment diagnostics (`bvnb doctor`), one-command compilation (`bvnb build`), Python environment setup (`bvnb setup-python`), and Git channel updates (`bvnb self-update`, `bvnb channel`).
- 💡 **Smart Autocompletion & Real-Time Syntax Highlighting**: Dual-layer synchronized editor with syntax coloring for Pascal keywords, comments, strings, and scientific types. Press `Ctrl + Space` or type `.` after a variable to open interactive autocomplete suggestions.
- 🎛️ **Inline Interactive Widgets & Filters (M7.1)**: Add `WidgetSlider`, `WidgetIntSlider`, `WidgetCheckbox`, `WidgetSelect`, and `WidgetText` in both **Object Pascal** (`BlaiseOutput.pas`) and **DelSafe** (`blaise_nb.dels`). Controls stay visible in Dashboard View and inject `BLAISE_PARAM_<KEY>` values at runtime without invalidating the SHA-1 compilation cache (~31 ms re-runs).
- 📋 **Interactive DataGrid Pro & Automatic Data Profiler (M7.3 / M8.3)**: Render tabular datasets with column sorting, instant multi-column search, pagination (10, 25, 50, 100 rows), one-click **`📈 Profile`** panel (inferred types, missing counts, completeness %, quantiles & 8-bin histograms), and CSV, vector **PDF**, and **Excel** exports powered by BlaiseVue's built-in `BlaiseReports` engine.
- 📤 **Full Notebook Export Suite (M8.3)**: Export entire notebooks to **Standalone HTML** (theme toggle, charts, searchable tables), **PDF Report** (A4 print layout with captured Canvas charts), clean **`.pas`** scripts (merged `uses`), and **`.dels`** scripts.
- ⏹ **Non-Blocking Interrupt, Real-Time Telemetry & Multi-Kernel Isolation (M8.1 / M8.2 / M8.4)**: Execute cells on a dedicated worker thread with instant interruption (~16 ms) that preserves the Python daemon; monitor live RAM, active variables, DataFrames, uptime, and compile/cache latency in the header pill; and isolate each browser tab in its own `workspace/sessions/<id>/` directory and dedicated Python daemon port (`9100..9199`).
- 🌐 **3D WebGL & Geospatial Ecosystem Packages (M7.2)**: Lightweight lazy Plotly 3D and Leaflet map renderers in core, paired with `[Co-Official]` ecosystem packages `bvnb-plotly3d` and `bvnb-geo` (`bvnb pkg install [--global|-g]`).
- 🧩 **Pure Object Pascal Zero-`asm` BlaiseVue Architecture**: Minimal `app.bv` shell using `<router-view>`, dedicated `AppHeader.bv` / `AppFooter.bv` / `NotebookDrawer.bv` components, `views/NotebookView.bv` (`mounted:` + `unmounted:` lifecycle hooks), and a 100% pure-Pascal `BlaiseNotebook.pas` bridge — **zero inline `asm`** in `frontend/src/` or `BlaiseNotebook.pas`.
- 📊 **One-Click Dashboard View (Streamlit / Voila Style)**: Toggle between code development and an executive presentation layout with a single click on **`📊 Dashboard View`**. Technical code editors, gutters, and helper cells are cleanly hidden, highlighting only executive Markdown prose, interactive charts, and DataGrid Pro tables.
- ⠿ **Fluid Drag & Drop Cell Reordering**: Reorder Pascal code and Markdown cells smoothly via the `⠿` drag handle with live animated drop slots and full Undo (`Ctrl+Z`) support.
- 📦 **Modular Extensibility & In-Cell `%pip install`**: Extensible package system (`packages/core/` and `packages/external/`, powered by [blaiseNotebook-ecosystem](https://github.com/affonsoelias/blaiseNotebook-ecosystem)) with dynamic discovery and instant pip package installation directly inside code cells.
- 📈 **Hardware-Accelerated Reactive Plots**: Generate Line, Bar, Scatter, and Pie charts directly from Pascal methods (`DF.PlotLine`, `DF.PlotBar`, `DF.PlotScatter`, `DF.PlotPie`) with sequential multi-output stacking.

---

## 📖 Official Documentation

Comprehensive technical guides and references are available in the [`docs/`](docs/README.md) directory:

- 🚀 **[Getting Started & Installation](docs/user-guide/GETTING_STARTED.md):** Cross-platform compilation (Windows & Linux), `PATH` setup, `bvnb` quick start, and interface overview.
- 🧩 **[Writing Object Pascal & DelSafe Cells](docs/user-guide/CELLS_PASCAL_DELSAFE.md):** Snippet styles, inline-`let` DelSafe, custom `uses`, `%pip`, and polyglot state sharing.
- 🛠️ **[`bvnb` CLI Guide](docs/user-guide/CLI_GUIDE.md):** Full reference for `doctor`, `build`, `run`, `kill`, `self-update`, `channel`, `rollback`, `pkg`, `tools`, and `audit`.
- 🔬 **[Scientific Computing & Machine Learning](docs/user-guide/SCIENTIFIC_COMPUTING.md):** `TVector`, linear regression, Python bridge, and Chart.js plotting.
- 📦 **[Modular Packages & Extensibility](docs/user-guide/PACKAGES.md):** `packages/core/`, `packages/external/`, `registry/index.json`, SHA-256 verification, and `bvnb.lock`.
- 📄 **[Notebook File Format Specification (.bynb)](docs/reference/NOTEBOOK_FORMAT.md):** JSON schema, cell state, `"language"` field, and output formats.
- 📚 **[Pascal Units & DelSafe API Reference](docs/reference/API_REFERENCE.md):** Method signatures, fluent API, and `blaise_nb.dels` DelSafe quick reference.
- 🏛️ **[System Architecture & Internals](docs/technical/ARCHITECTURE.md):** Frontend components, WebSocket protocol, persistent daemon, SHA-1 cache, and DelSafe pipeline.

---

## 🏛️ System Architecture

```text
┌────────────────────────────────────────────────────────────────────────┐
│                   BlaiseVue Frontend (Zero-asm SPA)                    │
│   app.bv (<app-header> • <router-view> • <app-footer>)                 │
│   NotebookView.bv (<notebook-drawer> • <bv-notebook>)                  │
│   <bv-cell> • <bv-code-editor> • <bv-output> (Widgets, Profiler, 3D)   │
│   Reactive Chart.js (<bv-chart>) • BlaiseReports (PDF / Excel)         │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ Bidirectional WebSocket (/ws)
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│          Streamlined Synopse mORMot 2 Server (ServerApp.pas)           │
│   TKernelSessionManager (Per-Tab Sessions & Ports 9099 / 9100..9199)   │
│   Non-Blocking Thread Exec + Instant Interrupt • /pkg-assets/ Route    │
│   SHA-1 Cache • BLAISE_USER_CWD / ~/.blaisenotebook / Unified workspace│
└───────────────────┬────────────────────────────────┬───────────────────┘
                    │                                │
                    ▼                                ▼
┌──────────────────────────────────────┐  ┌──────────────────────────────┐
│   Native Pascal & DelSafe Engine     │  │  Isolated Python Daemons     │
│   Math, Vectors, Linear Regression,  │  │  (127.0.0.1:9099, 9100..9199)│
│   Matrix Operations, NumPascal       │  │  pandas, numpy, scikit-learn │
│   Optional DelSafe -> FPC (blaise_nb)│  │  /stats Telemetry & State    │
└──────────────────────────────────────┘  └──────────────────────────────┘
```

---

## 🚀 Quick Start & Compilation (Windows & Linux)

### 1. Prerequisites
- **[Free Pascal Compiler (FPC) 3.2.2+](https://www.freepascal.org/)** (or [Lazarus IDE](https://www.lazarus-ide.org/) — **no external packages like `Python4Lazarus` are required!**)
- **[Python 3.9+](https://www.python.org/)** (with `numpy`, `pandas`, `scikit-learn`)
- **[BlaiseVue CLI (`bv`)](https://github.com/affonsoelias/BlaiseVue)** in your `PATH` (or cloned in a sibling `../BlaiseVue` folder)
- **Git** (for `bvnb self-update` and channel management)
- **[DelSafe Compiler (`delsafec`)](https://github.com/affonsoelias/delsafe)** *(Optional)* — Auto-detected from `BLAISE_DELSAFE_EXE`, `PATH`, or a sibling `../DelSafe/bin` directory to enable `🛡️ DelSafe Code` cells via the Free Pascal backend.

### Quick Install (Prebuilt GitHub Releases)

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/affonsoelias/BlaiseNotebook/main/scripts/install.ps1 | iex
```

**Linux / macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/affonsoelias/BlaiseNotebook/main/scripts/install.sh | bash
# Add --add-to-path to update your shell profile automatically
```

### 2. Cloning from Source (Optional)

If you prefer building from source, clone the repository (`main` is the single integration branch):

```bash
git clone https://github.com/affonsoelias/BlaiseNotebook.git
cd BlaiseNotebook
```

### 3. Compiling the Official `bvnb` CLI

**On Windows (PowerShell / CMD):**
```powershell
.\build.ps1
# or: .\build.bat
```

**On Linux / macOS (Terminal):**
```bash
chmod +x build.sh && ./build.sh
```

### 4. Adding `bvnb` to your System `PATH` & Refreshing the Terminal

To run `bvnb` globally from any folder on your computer without typing `./bin/bvnb`, add the `bin/` folder to your user `PATH` and reload your terminal environment:

**On Windows (PowerShell — Run inside the `BlaiseNotebook` folder):**
```powershell
# 1. Permanently add the bin\ folder to your Windows User PATH:
$BinPath = (Resolve-Path ".\bin").Path
$UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($UserPath -notlike "*$BinPath*") {
    [Environment]::SetEnvironmentVariable("Path", "$UserPath;$BinPath", "User")
    Write-Host "Added $BinPath to User PATH!" -ForegroundColor Green
}

# 2. Refresh the current terminal session immediately (no need to close the window):
$env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
```

**On Linux / macOS (Bash / Zsh — Run inside the `BlaiseNotebook` folder):**
```bash
# 1. Permanently add the bin/ folder to your ~/.bashrc (or ~/.zshrc):
echo "export PATH=\"\$PATH:$(pwd)/bin\"" >> ~/.bashrc

# 2. Refresh the current terminal session immediately:
source ~/.bashrc
```

### 5. Diagnosing, Building & Running with `bvnb`

Once `bvnb` is in your `PATH`, you can run these commands from any directory:

```bash
# 1. Check your environment (FPC, Python 3, NumPy, Pandas, Scikit-Learn, BlaiseVue)
bvnb doctor

# 2. (Optional) Automatically install numpy, pandas, and scikit-learn if missing
bvnb setup-python

# 3. Compile the Frontend SPA and Native mORMot 2 Server
bvnb build

# 4. Launch the BlaiseNotebook server on http://localhost:8090/
bvnb run
```

---

## 🛠️ Official CLI Reference (`bvnb`)

Inspired by BlaiseVue's `bv` CLI, `bvnb` provides complete lifecycle management, environment diagnostics, and Git auto-updates:

| Command | Description |
| :--- | :--- |
| **`bvnb doctor`** | Runs a complete diagnostic check of your OS, Git, Free Pascal (`fpc`), BlaiseVue (`bv`), optional DelSafe (`delsafec`), Python 3 interpreter, scientific libraries (`numpy`, `pandas`, `scikit-learn`), and server binaries. |
| **`bvnb --version`** | Prints the `bvnb` CLI version and active release channel (`stable` or `nightly`). |
| **`bvnb build`** | Compiles the reactive frontend SPA (`bv run build`) and the native mORMot 2 server (`bv mormot build`). |
| **`bvnb run`** | Starts the native BlaiseNotebook server on `http://localhost:8090/`, forwards `BLAISE_USER_CWD` for local `./packages/` & `./tools/` discovery, and auto-builds if missing. |
| **`bvnb kill`** | Terminates lingering server instances and frees locked ports. |
| **`bvnb setup-python`** | Automatically installs or upgrades `numpy`, `pandas`, and `scikit-learn` in the detected Python 3 interpreter. |
| **`bvnb pkg install <name> [--global\|-g]`** | Installs a SHA-256 verified package into `./packages/` (or `~/.blaisenotebook/packages/`) and records it in `bvnb.lock`. |
| **`bvnb pkg audit [--global\|-g]`** | Verifies installed packages against canonical SHA-256 digests in `bvnb.lock`. |
| **`bvnb tools <list\|search\|install\|run\|audit>`** | Manages and executes SHA-256 verified auxiliary developer tools (`./tools/` or `~/.blaisenotebook/tools/`). |
| **`bvnb self-update`** | Updates from the latest GitHub Release (standalone installs) or syncs against `origin/main` and rebuilds (Git clones). |
| **`bvnb self-update --check`** | Checks if new updates are available without modifying local files. |
| **`bvnb self-update --nightly`** | Uses the weekly `nightly` pre-release channel built from `main`. |
| **`bvnb self-update --from-source`** | Syncs directly against `origin/main` and rebuilds `bvnb`, the frontend SPA, and the server. |
| **`bvnb rollback`** | Restores the previous working `bvnb` binary from backup. |
| **`bvnb channel`** | Displays the active release channel (`stable` vs. `nightly`) stored in `~/.blaisenotebook/config.json`. |
| **`bvnb channel <stable\|nightly>`** | Switches between `stable` (SemVer GitHub Releases `v*.*.*`) and `nightly` (weekly pre-releases from `main`). |

---

## 🔀 Branching, Channels & Release Model

BlaiseNotebook follows the same streamlined single-branch workflow as **DelSafe** and **BlaiseVue**:

- **Primary Branch (`main`)**: Single integration branch carrying active development (no separate long-lived `develop` branch).
- **`stable` Channel (`bvnb channel stable` / `bvnb self-update`)**: Pulls the latest official GitHub Release built automatically from SemVer tags (`v*.*.*`).
- **`nightly` Channel (`bvnb channel nightly` / `bvnb self-update --nightly`)**: Pulls the weekly pre-release built every Sunday from `main` via [`.github/workflows/release.yml`](.github/workflows/release.yml).
- **Source Sync (`bvnb self-update --from-source`)**: Syncs directly against `origin/main` and rebuilds locally.

---

## 🗺️ Product Roadmap

For the completed milestones and upcoming phases, see [ROADMAP.md](ROADMAP.md).

---

## 🌐 Ecosystem & Companion Repositories

- 📦 **[BlaiseNotebook Ecosystem (`affonsoelias/blaiseNotebook-ecosystem`)](https://github.com/affonsoelias/blaiseNotebook-ecosystem)** — Official community registry, external scientific packages, and developer tools for BlaiseNotebook (`bvnb pkg` / `bvnb tools`).
- 🛡️ **[DelSafe (`affonsoelias/delsafe`)](https://github.com/affonsoelias/delsafe)** — Optional memory-safe systems language with Pascal readability and native Free Pascal backend support inside BlaiseNotebook cells.
- 🛡️ **[BlaiseVue (`affonsoelias/BlaiseVue`)](https://github.com/affonsoelias/BlaiseVue)** — The universal Object Pascal reactive framework powering BlaiseNotebook's frontend.

---

## 🧪 Demo Project (`demo.bynb`)

A complete scientific demo project is provided in the repository:
- **Root file**: [`demo.bynb`](demo.bynb)
- **Examples folder**: [`examples/demo_datascience.bynb`](examples/demo_datascience.bynb)
- **Polyglot DelSafe + Pascal demo**: [`examples/demo_delsafe.bynb`](examples/demo_delsafe.bynb) (demonstrates native DelSafe charts/tables and sharing Pandas DataFrames with Pascal cells via the persistent Python daemon)

Load this file anytime using the **📂 Open** button on the toolbar or simply launch the notebook (which preloads it automatically).

---

## 📜 Licensing Agreement

BlaiseNotebook strictly follows the official licensing model of the **Lazarus IDE**, **Free Pascal**, and **BlaiseVue**:

- **Core Framework, Components & Scientific Runtime**:
  Licensed under the **Modified GNU LGPL v2.1 with Static Linking Exception**.  
  *This permits developers, scientists, and commercial entities to build proprietary applications, algorithms, and data pipelines without being required to release their proprietary source code.*

- **Kernel Binaries, CLI Tools & Server Executables**:
  Licensed under the **GNU General Public License v2 (GNU GPL v2)**.

For full legal terms, refer to the [LICENSE](LICENSE) file.
