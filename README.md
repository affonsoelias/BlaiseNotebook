<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/blaisenotebook-logo-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/blaisenotebook-logo-light.png" />
    <img src="docs/images/blaisenotebook-logo-dark.png" alt="BlaiseNotebook" width="460" />
  </picture>
</p>

<p align="center">
  <strong>Interactive Computational Notebook for Object Pascal &amp; DelSafe</strong><br />
  Data Science, AI, and Scientific Computing powered by BlaiseVue, Free Pascal, Synopse mORMot 2, and Python.
</p>

<p align="center">
  <a href="https://github.com/affonsoelias/BlaiseNotebook/releases/latest"><img src="https://img.shields.io/github/v/release/affonsoelias/BlaiseNotebook?color=10b981&label=release" alt="Latest Release" /></a>
  <a href="https://github.com/affonsoelias/BlaiseNotebook/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/affonsoelias/BlaiseNotebook/ci.yml?branch=main&label=CI" alt="CI Status" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-LGPL--2.1%20%2F%20GPL--2.0-blue" alt="License" /></a>
  <img src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20macOS-slate" alt="Platforms" />
</p>

<p align="center">
  <img src="docs/images/blaisenotebook_demo.gif" alt="BlaiseNotebook Interactive Demo" width="900" />
</p>

---

## 🎯 What You Can Do

- **Write & run Object Pascal and DelSafe cells** interactively with syntax highlighting, autocomplete, and fast SHA-1 compilation caching.
- **Keep state across cells** using the persistent Python daemon (`TPyDataFrame`, `NbDataFrame`, Scikit-Learn models, and in-cell `%pip install`), with isolated sessions per browser tab.
- **Visualize and explore data** with Chart.js plots, **DataGrid Pro** (search, sort, pagination, automatic data profiler), inline interactive widgets, and **Dashboard View**.
- **Interrupt long executions safely** and monitor live kernel memory, variables, and compile latency right in the header.
- **Export your work** to **HTML**, **PDF**, **Excel**, **CSV**, **`.pas`**, and **`.dels`**.
- **Extend with packages & tools** from [`blaiseNotebook-ecosystem`](https://github.com/affonsoelias/blaiseNotebook-ecosystem) (including 3D charts and geospatial maps) using `bvnb pkg` / `bvnb tools` with SHA-256 verification.

---

## ✅ Requirements

| Requirement | Needed for | Notes |
| :--- | :--- | :--- |
| **[Free Pascal (FPC) 3.2.2+](https://www.freepascal.org/)** or **[Lazarus IDE](https://www.lazarus-ide.org/)** | Required | Compiles the server, CLI, and notebook cells. No extra Lazarus packages (like `Python4Lazarus`) needed. |
| **[Python 3.9+](https://www.python.org/)** | Required for Data Science / AI | Uses `numpy`, `pandas`, and `scikit-learn`. Install automatically with `bvnb setup-python`. |
| **[BlaiseVue (`bv`)](https://github.com/affonsoelias/BlaiseVue)** | Building from source | Required to compile the frontend SPA and mORMot 2 server. |
| **[DelSafe (`delsafec`)](https://github.com/affonsoelias/delsafe)** | Optional | Enables DelSafe cells via the Free Pascal backend. Auto-detected via `BLAISE_DELSAFE_EXE`, `PATH`, or `../DelSafe/bin`. |
| **Git** | Optional | Needed to clone from source or use `bvnb self-update`. |

---

## 🚀 Installation

### Option 1: Quick Install (Prebuilt Release)

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/affonsoelias/BlaiseNotebook/main/scripts/install.ps1 | iex
```

**Linux / macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/affonsoelias/BlaiseNotebook/main/scripts/install.sh | bash
```

### Option 2: Build from Source

```bash
git clone https://github.com/affonsoelias/BlaiseNotebook.git
cd BlaiseNotebook
```

- **Windows:** `.\build.ps1` (or `.\build.bat`)
- **Linux / macOS:** `chmod +x build.sh && ./build.sh`

Add the `bin/` folder to your `PATH` so you can run `bvnb` from anywhere (see detailed steps in [`GETTING_STARTED.md`](docs/user-guide/GETTING_STARTED.md)).

---

## ▶️ First Run

```bash
bvnb doctor          # Check FPC, Python, BlaiseVue, and optional DelSafe
bvnb setup-python    # Install/upgrade numpy, pandas, and scikit-learn
bvnb build           # Build frontend SPA and native server (source installs)
bvnb run             # Start BlaiseNotebook at http://localhost:8090/
```

---

## 📖 Documentation & Examples

- **Documentation Hub:** [`docs/README.md`](docs/README.md)
  - [Getting Started](docs/user-guide/GETTING_STARTED.md) · [Pascal & DelSafe Cells](docs/user-guide/CELLS_PASCAL_DELSAFE.md) · [`bvnb` CLI Guide](docs/user-guide/CLI_GUIDE.md) · [Packages](docs/user-guide/PACKAGES.md)
  - [API Reference](docs/reference/API_REFERENCE.md) · [Notebook Format (`.bynb`)](docs/reference/NOTEBOOK_FORMAT.md) · [Architecture](docs/technical/ARCHITECTURE.md)
- **Examples:** [`demo.bynb`](demo.bynb) · [`examples/`](examples/README.md) (`demo_datascience.bynb`, `demo_delsafe.bynb`)
- **Project History:** [`CHANGELOG.md`](CHANGELOG.md) · [`ROADMAP.md`](ROADMAP.md)
- **Ecosystem:** [`blaiseNotebook-ecosystem`](https://github.com/affonsoelias/blaiseNotebook-ecosystem) · [`DelSafe`](https://github.com/affonsoelias/delsafe) · [`BlaiseVue`](https://github.com/affonsoelias/BlaiseVue)

---

## 📜 License

- **Core framework, components & runtime:** Modified GNU LGPL v2.1 with Static Linking Exception.
- **Kernel binaries, CLI & server executables:** GNU GPL v2.

See [`LICENSE`](LICENSE) for full details.
