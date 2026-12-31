# 🏛️ Architecture & System Internals

This document details the architectural design, component interactions, and execution lifecycle of **BlaiseNotebook**.

---

## 🏗️ System Overview

BlaiseNotebook operates as a distributed computational environment comprising two primary tiers:
1. **Reactive Frontend Client:** A Single-Page Application (SPA) written in BlaiseVue and transpiled via `pas2js` into optimized JavaScript.
2. **Native Execution Backend:** A high-throughput, asynchronous native executable built with **Synopse mORMot 2**, **Free Pascal (FPC)**, and a **Persistent Python Daemon** (`CPython 3.13`).

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant UI as BvNotebook (Frontend)
    participant WS as mORMot 2 WebSocket Server
    participant Runner as uCodeRunner Sandbox
    participant Cache as SHA-1 Cache (lang + source)
    participant DelSafe as delsafec (Optional)
    participant FPC as Free Pascal Compiler (fpc.exe)
    participant Bin as Cell Binary (cell_<id>.exe)
    participant Daemon as Python Session Daemon (:9099)

    User->>UI: Press Shift + Enter / Click Run All
    UI->>UI: Set isRunning = true, status = 'running'
    UI->>WS: Send JSON: { action: "execute_cell", language: "pascal|delsafe", source: "..." }
    WS->>Runner: ExecuteCell(cellId, source, language)
    Runner->>Cache: Compute SHA-1(language + source)
    alt Cache Hit (Hash matches & binary exists)
        Cache-->>Runner: Reuse existing binary (0ms compile)
    else Cache Miss (Source or language modified, or first run)
        opt language == "delsafe"
            Runner->>DelSafe: Transpile cell (.dels + blaise_nb) -> .pas
            DelSafe-->>Runner: Generated Pascal source (or adjusted diagnostics)
        end
        Runner->>Runner: Generate Pascal source with dynamic packages
        Runner->>FPC: Compile cell_<id>.pas
        FPC-->>Runner: Compilation output (stderr/success)
    end

    Runner->>Bin: Execute compiled binary
    Bin->>Daemon: HTTP POST /exec or /eval (Stateful variables)
    Daemon-->>Bin: Result JSON
    Bin-->>Runner: Stream stdout & @@BLAISE_PAYLOAD@@ delimiters
    Runner-->>WS: Stream events (stdout, tables, charts)
    WS-->>UI: Events: 'stream' and 'display_data' (DataGrid Pro / Chart.js)
    Bin-->>Runner: Exit code 0
    Runner-->>WS: OnReply(cellId, 'success', count, timeMs)
    WS-->>UI: Event: 'execute_reply' (success)
    UI->>UI: Render outputs, update timer, process next queued cell
```

---

## 🎨 Frontend Component Hierarchy

The frontend follows BlaiseVue's Single File Component (`.bv`) architecture with **zero inline `asm`** in both `frontend/src/` and `BlaiseNotebook.pas`:

```text
frontend/
├── src/                       # 100% Pure Object Pascal (Zero asm)
│   ├── uAppVersion.pas        # App metadata (APP_NAME, APP_VERSION = '1.0.0')
│   ├── app.bv                 # Minimal shell: <app-header>, <router-view>, <app-footer> + routes:
│   ├── components/
│   │   ├── AppHeader.bv       # Top bar (menu button + native ThemeToggle)
│   │   ├── AppFooter.bv       # Fixed status bar (APP_VERSION + reactive $theme)
│   │   └── NotebookDrawer.bv  # Project & Kernel drawer (single runCommand handler)
│   └── views/
│       └── NotebookView.bv    # Primary '/' route (<notebook-drawer> + <bv-notebook>, mounted/unmounted)
└── lib/blaise-notebook/
    ├── BlaiseNotebook.pas     # 100% Pure Object Pascal bridge (command dispatch, menu handler, cell ops)
    ├── BvNotebook.bv          # Central Workspace, Execution Queue, Recipes, Telemetry & Dashboard View
    ├── BvCell.bv              # Individual Cell Card (Pascal / DelSafe / Markdown + Inline Widgets)
    ├── BvCodeEditor.bv        # Dual-Layer Syntax Highlighter & Autocomplete (Pascal + DelSafe)
    ├── BvMarkdown.bv          # Markdown Documenter with Math & Live Inline Editor
    └── BvOutput.bv            # Multi-Output Stacking, DataGrid Pro, Profiler, BlaiseReports & 3D/Geo hooks
```

### 1. `app.bv`, Shell Components & `NotebookView.bv`
- `app.bv` is a minimal root shell using BlaiseVue's `<router-view></router-view>` (`'/' -> 'notebook-view-page'`), native `TBVTheme.Init('flatly')`, `provide:`, and `src/uAppVersion.pas` (resolved first via `-Fusrc` in `frontend/app.cfg`).
- `AppHeader.bv` toggles the project drawer via `TBVNotebookBridge.ToggleProjectMenu` and switches Light/Dark mode via `ThemeToggle`.
- `AppFooter.bv` displays `APP_VERSION` (`1.0.0`) and reactive theme status (`$theme.isDark`).
- `NotebookView.bv` hosts `<notebook-drawer>` and `<bv-notebook>`, registering the menu handler in `mounted:` and cleaning it up in `unmounted:`.
- `NotebookDrawer.bv` dispatches all project/kernel actions through a single `runCommand(const ACmd: string)` method calling `TBVNotebookBridge.DispatchCommand` (pure `TJSEvent.new`).

### 2. `BvNotebook.bv`
- **Reactive State:** Manages `cells: JSValue`, `isRunning: boolean`, `isDashboardMode: boolean`, `kernelStatus: string` (`'connected'`, `'busy'`, `'disconnected'`), and `executionCounter: integer`.
- **Dashboard Presentation Mode:** Toggling `isDashboardMode` applies the `.is-dashboard-mode` class, expanding the canvas, hiding technical code editors and gutters, and presenting clean Markdown reports with prominent DataGrid Pro tables and charts.
- **Sequential Execution Queue (`_runQueue`):** When "Run All" is clicked, cells are queued and executed one after another. `runNextQueuedCell()` is triggered upon receiving `execute_reply` for the prior cell.
- **WebSocket Protocol Client:** Connects to `ws://localhost:8090/ws`, handles reconnects, and streams cell events into component state.

### 3. `BvCell.bv`
- Encapsulates execution state: `idle`, `running`, `success`, `error`, `aborted`.
- Emits execution classes: `cell-is-code`, `cell-is-md`, `cell-has-outputs`, `cell-no-outputs`.
- Provides execution indicator gutter badges (`In [ 1 ]: ✓`, `⏳`, `In [ ! ]: ✗`, `In [ ⏹ ]:`).
- Displays execution duration badge (`⚡ 32 ms`).

### 4. `BvCodeEditor.bv`
- **Dual-Layer Real-Time Highlighting:** Background `<pre class="bv-highlight-layer">` synchronized with an editable transparent `<textarea class="bv-code-textarea">`.
- **Dual-Language Tokenizer (Object Pascal & DelSafe):** Highlights comments (`//`, `{}`, `(**)`), strings (`'...'` and `"..."`), numbers, Pascal keywords (`begin`, `end`, `procedure`, `function`), DelSafe keywords (`let`, `borrow`, `mut`, `match`, `record`), scientific types (`TPyDataFrame`, `TPySeries`, `TVector`, `LinearFit`, `NbDataFrame`), and operators (`:=`, `<=`, `>=`).
- **Contextual Autocomplete Popup:** Opens on `.` (filtering fluent methods) or `Ctrl + Space` (full catalog including `blaise_nb.dels` helpers). Supports arrow key navigation, `Enter`/`Tab` completion, and cursor positioning (`$0`).

### 5. `BvMarkdown.bv`
- Client-side Markdown parser supporting `#`, `##`, `###`, blockquotes (`>`), bullet lists (`-`), bold/italic (`**`, `*`), code blocks (```` ````), and KaTeX-style math delimiters (`$$...$$`, `$...$`).
- Double-click toggles inline editor mode; `Ctrl + Enter` commits and renders HTML. In Dashboard View, displays seamlessly as executive report sections without borders.

### 6. `BvOutput.bv`
- **Multi-Output Multiplexing & Stacking:** Sequentially stacks multiple outputs (stdout, tables, and multiple Chart.js cards) from a single cell run without overlapping.
- **Interactive DataGrid Pro (`out.type === 'table'`):**
  - Numeric and alphabetical column sorting (`▲`, `▼`, `⇅`).
  - Fast in-memory multi-column live search (`🔍 Search...`).
  - Pagination controls (10, 25, 50, 100 rows per page with `⏮`, `◀`, `▶`, `⏭`).
  - One-click RFC 4180 CSV export ("📋 Copy CSV" to clipboard and "💾 Download CSV").
- **Reactive Visualization (`out.type === 'chart'`):** Interactive hardware-accelerated canvas charts via `<bv-chart>` powered by Chart.js (Line, Bar, Scatter, Pie).

---

## ⚙️ Backend Server & Execution Sandbox

The server tier is located in `frontend/server/` and compiled natively into `frontend/server/bin/server.exe`.

### 1. Streamlined Synopse mORMot 2 Native Server (`ServerApp.pas`)
- Dedicated to BlaiseNotebook (all unused template CRUD boilerplate removed).
- Uses `TWebSocketServer` to bind to port `8090` (with automatic fallback), serving `GET /api/status` (`"service":"BlaiseNotebook"`), `GET /pkg-assets/<pkg>/<file>` (path-traversal protected), static SPA assets from `frontend/dist/`, and WebSocket `/ws` (`TNotebookWebSocketProtocol`).

### 2. Stateful Python Session Daemon (`kernel/blaise_kernel_daemon.py`)
- Persistent Python 3.13 process running on `http://127.0.0.1:9099`.
- Maintains the global namespace and live memory for Pandas DataFrames, Series, and Scikit-Learn models across sequential cell runs.
- Automatically started on server launch and reset upon a `restart_kernel` WebSocket request.

### 3. Zero-Delay Compilation Cache (`uCodeRunner.pas`)
- Uses native Free Pascal SHA-1 cryptographic hashing over the normalized **`language` + `source`** pair to fingerprint every cell.
- If the hash matches and the compiled `cell_<id>.exe` binary exists, compilation (and DelSafe transpilation) is skipped entirely (0ms overhead), reducing execution latency from ~400ms to ~30ms (12x speedup).
- Invalidation triggers automatically upon any source/language change or kernel restart.

### 4. Optional DelSafe Transpilation Pipeline (`delsafec emit pascal`)
- When a cell has `"language": "delsafe"`, `uCodeRunner.pas` auto-detects `delsafec` (`BLAISE_DELSAFE_EXE`, `PATH`, or sibling `../DelSafe/bin`).
- Short snippets are automatically wrapped in a DelSafe module importing `blaise_nb.dels` (`frontend/server/packages/core/blaise_nb.dels`), which bridges to `BlaisePyKernel` via `@cfg(target = "pascal") import pascal`.
- Diagnostics emitted by `delsafec` have their line numbers and snippet gutters adjusted (`AdjustDelSafeErrorLines`, ANSI-aware) so errors point directly to the user's cell line numbers.

### 5. Dynamic Package Discovery & Unified Workspace (`uCodeRunner.pas`)
- Resolves a single deterministic runtime workspace via `ResolveDefaultWorkspaceDir` (`BLAISE_WORKSPACE_DIR` env var, or `../workspace` when executed from `bin/` — no duplicate `bin/workspace/`).
- `DiscoverPackageDirs` scans paths in strict precedence order:
  1. Active user project (`BLAISE_USER_CWD/packages/`, `BLAISE_USER_CWD/tools/`, forwarded by `bvnb run`)
  2. Global user installs (`~/.blaisenotebook/packages/`, `~/.blaisenotebook/tools/`, via `--global` / `-g`)
  3. Unified server `workspace/`
  4. Built-in official `frontend/server/packages/` (`core/`, `tools/`, `external/`)
- Automatically injects `-Fu` (for `fpc`) and `-I` (for `delsafec`) search paths and handles `%pip install` magic commands inside code cells.

### 6. Multi-Kernel / Per-Workspace Isolation (`TKernelSessionManager`)
- Each browser tab generates or restores a `session_id` in `sessionStorage`.
- On WebSocket connect, the client sends `{"action":"attach_session","session_id":"..."}` and `TKernelSessionManager` (`NotebookKernel.pas`) assigns an isolated `workspace/sessions/<session_id>/` directory and a dedicated Python daemon port (`9100..9199`; `'default'` keeps `9099`).
- `uCodeRunner.pas` always injects `BLAISE_PY_DAEMON_URL=http://127.0.0.1:<port>` into every executed Pascal/DelSafe binary and stops all daemons cleanly on `close_session` or server shutdown.
- `ServerApp.pas` also exposes a traversal-safe read-only `/pkg-assets/<pkg>/<file>` route for optional offline bundles installed by `[Co-Official]` ecosystem packages (`bvnb-plotly3d`, `bvnb-geo`).

### 7. `bvnb` CLI Orchestration (`bin/bvnb.pas`)
- Manages environment diagnostics (`bvnb doctor`), builds (`bvnb build`), server lifecycle (`bvnb run`, `bvnb kill`), single-branch GitHub Release updates (`bvnb self-update`, `bvnb channel`, `bvnb rollback`), and canonical SHA-256 verified package/tool installs via `registry/index.json` and `bvnb.lock` (`bvnb pkg`, `bvnb tools`). See [`CLI_GUIDE.md`](../user-guide/CLI_GUIDE.md).

---

## 📡 WebSocket Protocol Reference

All communication over `ws://localhost:8090/ws` uses JSON envelopes:

### Client -> Server

#### `execute_cell`
```json
{
  "action": "execute_cell",
  "cell_id": "cell_abc123",
  "execution_count": 1,
  "language": "pascal",
  "source": "uses BlaiseDataScience;\nvar DF: TPyDataFrame;\nbegin\n  DF := TPyDataFrame.Create('vendas');\n  DF.ShowTable('Vendas', 10);\nend."
}
```
*(`"language"` is optional and defaults to `"pascal"`; set `"delsafe"` for DelSafe cells.)*

#### `restart_kernel`
```json
{
  "action": "restart_kernel"
}
```

#### `interrupt_cell`
```json
{
  "action": "interrupt_cell",
  "cell_id": "cell_abc123"
}
```

#### `interrupt_all`
```json
{
  "action": "interrupt_all"
}
```

### Server -> Client

#### `stream`
```json
{
  "event": "stream",
  "cell_id": "cell_abc123",
  "stream_type": "stdout",
  "text": "Compiled in 0 ms (Cache hit). Running...\n"
}
```

#### `display_data`
```json
{
  "event": "display_data",
  "cell_id": "cell_abc123",
  "payload": {
    "type": "table",
    "title": "Vendas",
    "columns": ["Produto", "Preco"],
    "rows": [["Teclado", 250.0], ["Mouse", 85.0]]
  }
}
```

#### `execute_reply`
```json
{
  "event": "execute_reply",
  "cell_id": "cell_abc123",
  "status": "success",
  "execution_count": 1,
  "execution_time_ms": 31
}
```

#### `restart_reply`
```json
{
  "event": "restart_reply",
  "status": "restarted"
}
```

#### `kernel_info`
```json
{
  "event": "kernel_info",
  "delsafe_available": true
}
```
