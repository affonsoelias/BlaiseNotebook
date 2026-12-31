# 🛠️ `bvnb` CLI Guide

**`bvnb`** is the official command-line tool for **BlaiseNotebook** (`bin/bvnb.pas`). It handles environment diagnostics, full frontend + server builds, local serving, release channel updates, rollback, and SHA-256 verified package/tool management.

---

## 📦 Installation & `PATH` Setup

### Option A: Prebuilt GitHub Releases (Standalone)

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/affonsoelias/BlaiseNotebook/main/scripts/install.ps1 | iex
```

**Linux / macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/affonsoelias/BlaiseNotebook/main/scripts/install.sh | bash
# Add --add-to-path to update your shell profile automatically
```

### Option B: Build from Source

```bash
git clone https://github.com/affonsoelias/BlaiseNotebook.git
cd BlaiseNotebook
```

- **Windows:** `.\build.ps1` (or `.\build.bat`)
- **Linux / macOS:** `chmod +x build.sh && ./build.sh`

Then add `bin/` to your user `PATH` (see [`GETTING_STARTED.md`](GETTING_STARTED.md#22-add-bvnb-to-your-system-path--refresh-the-terminal)).

---

## 🔍 Diagnostics, Version & Help

| Command | Description |
| :--- | :--- |
| `bvnb doctor` | Checks OS, release channel, Git (optional in standalone installs), FPC, BlaiseVue (`bv`, optional in standalone installs), optional DelSafe (`delsafec`), Python 3, `numpy`, `pandas`, `scikit-learn`, and compiled server binaries. |
| `bvnb --version` *(aliases: `-v`, `version`)* | Prints the CLI version from `VERSION` and the active release channel. |
| `bvnb help` | Prints the full command summary. |

---

## 🚀 Build, Run & Process Lifecycle

| Command | Description |
| :--- | :--- |
| `bvnb build` | Compiles the BlaiseVue frontend SPA (`bv run build`) and the native mORMot 2 server (`bv mormot build`). |
| `bvnb run [--port <port>]` | Starts the BlaiseNotebook server (auto-builds if missing) with smart port fallback, forwards `BLAISE_USER_CWD` so local `./packages/` and `./tools/` are discovered, and opens the browser. |
| `bvnb kill` | Terminates lingering server instances and frees locked ports. |
| `bvnb setup-python` | Installs or upgrades `numpy`, `pandas`, and `scikit-learn` in the detected Python 3 interpreter. |

---

## 🔀 Release Channels, Self-Update & Rollback

BlaiseNotebook follows a single-branch (`main`) + automated GitHub Releases model matching **DelSafe** and **BlaiseVue**. Channel preferences are stored in `~/.blaisenotebook/config.json`.

| Command | Description |
| :--- | :--- |
| `bvnb channel` | Shows the active channel (`stable` or `nightly`). |
| `bvnb channel <stable\|nightly>` | Switches between `stable` (SemVer tags `v*.*.*`) and `nightly` (weekly pre-releases from `main`). *(Legacy aliases `main` → `stable` and `develop`/`dev` → `nightly` are accepted.)* |
| `bvnb self-update` | Updates from GitHub Releases (standalone installs) or syncs against `origin/main` and rebuilds (Git clones). |
| `bvnb self-update --check` | Checks whether a newer release/commit is available without modifying files. |
| `bvnb self-update --binary` | Forces updating via prebuilt GitHub Release binaries. |
| `bvnb self-update --nightly` | Updates using the `nightly` pre-release channel. |
| `bvnb self-update --channel=<stable\|nightly>` | Temporarily targets the specified channel during update. |
| `bvnb self-update --from-source` | Syncs directly from `origin/main` and rebuilds `bvnb`, the frontend SPA, and the server. |
| `bvnb self-update --force` | Forces re-installation/rebuild even if versions match. |
| `bvnb rollback` | Restores the previous working `bvnb` binary from the persistent backup (handles Windows locked-binary swap safely). |

---

## 📦 Packages & Tools Ecosystem

`bvnb` integrates with the canonical ecosystem registry (`registry/index.json`) at `affonsoelias/blaiseNotebook-ecosystem`. Set `BLAISE_ECOSYSTEM_DIR` to point to a local clone of the ecosystem repository during offline or local development.

Every install verifies the canonical **SHA-256** checksum and records it in **`bvnb.lock`** (either `./bvnb.lock` in the active workspace, or `~/.blaisenotebook/bvnb.lock` when using `--global` / `-g`).

When launching via `bvnb run`, the CLI passes `BLAISE_USER_CWD` to the native server so packages/tools installed in the current project take highest precedence, followed by global installs in `~/.blaisenotebook/`. The server itself stores ephemeral compiled cells and session folders in a single unified `workspace/` directory (overridable via `BLAISE_WORKSPACE_DIR`).

### Packages (`bvnb pkg` | alias: `bvnb lib`)

| Command | Description |
| :--- | :--- |
| `bvnb pkg list` | Lists built-in (`frontend/server/packages/`), global (`~/.blaisenotebook/packages/`), and workspace (`./packages/`) packages. |
| `bvnb pkg search [query]` | Searches packages in `registry/index.json`. |
| `bvnb pkg info <name>` | Shows metadata, version, checksum, and Pascal entry unit. |
| `bvnb pkg install <name> [--global\|-g]` | Downloads/copies into `./packages/<name>/` (or `~/.blaisenotebook/packages/<name>/`), verifies SHA-256, and updates `bvnb.lock`. |
| `bvnb pkg audit [--global\|-g]` | Verifies installed packages against `bvnb.lock` SHA-256 checksums (exits non-zero on tamper/mismatch). |
| `bvnb pkg remove <name> [--global\|-g]` | Removes a package from `./packages/<name>/` (or `~/.blaisenotebook/packages/<name>/`). |
| `bvnb pkg create <name> [--co-official]` | Scaffolds a new package under `./packages/<name>/`. |

### Tools (`bvnb tools` | alias: `bvnb tool`)

| Command | Description |
| :--- | :--- |
| `bvnb tools list` | Lists built-in (`frontend/server/packages/tools/`), global (`~/.blaisenotebook/tools/`), and workspace (`./tools/`) tools. |
| `bvnb tools search [query]` | Searches tools in `registry/index.json`. |
| `bvnb tools info <name>` | Shows tool metadata, docs, and demo notebooks. |
| `bvnb tools run <name> [args...]` | Runs the tool's entry point (`run.py`, native binary, or manifest entry). |
| `bvnb tools install <name> [--global\|-g]` | Downloads/copies into `./tools/<name>/` (or `~/.blaisenotebook/tools/<name>/`), verifies SHA-256, and updates `bvnb.lock`. |
| `bvnb tools audit [--global\|-g]` | Verifies installed tools against `bvnb.lock` SHA-256 checksums (exits non-zero on tamper/mismatch). |
| `bvnb tools remove <name> [--global\|-g]` | Removes a tool from `./tools/<name>/` (or `~/.blaisenotebook/tools/<name>/`). |
| `bvnb tools create <name> [--official \| --co-official]` | Scaffolds a new tool with `tool.json`, `u<Name>.pas`, `run.py`, `doc/`, and `examples/demo.bynb`. |

For full details on package anatomy and creating libraries, see [`PACKAGES.md`](PACKAGES.md).
