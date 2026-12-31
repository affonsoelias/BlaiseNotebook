# 🗺️ BlaiseNotebook - Product Roadmap & Implementation Plan

> **Strategic Evolutionary Roadmap for BlaiseNotebook**  
> *Compiled Object Pascal (Free Pascal + Synopse mORMot 2) + Python Data Science Ecosystem (persistent HTTP daemon) + Reactive Modern Frontend (BlaiseVue 4.0)*

---

## 🎯 Vision & Objectives

Transform **BlaiseNotebook** into a premier scientific computing and interactive notebook environment for Object Pascal developers, data scientists, and engineers. The plan is organized into progressive development milestones.

```mermaid
flowchart LR
    M1["Milestone 1<br/><b>Data Science API</b><br/><i>Completed</i>"] --> M2["Milestone 2<br/><b>Modular Packages</b><br/><i>Completed</i>"]
    M2 --> M3["Milestone 3<br/><b>Stateful Kernel</b><br/><i>Completed</i>"]
    M3 --> M4["Milestone 4<br/><b>Frontend UX</b><br/><i>Completed</i>"]
    M4 --> M5["Milestone 5<br/><b>Dashboard View</b><br/><i>Completed</i>"]
    M5 --> M6["Milestone 6<br/><b>Editor DX & TOC</b><br/><i>Completed</i>"]
    M6 --> M7["Milestone 7<br/><b>Widgets, 3D & Profiler</b><br/><i>Completed</i>"]
    M7 --> M8["Milestone 8<br/><b>Robustness & Export</b><br/><i>Completed</i>"]
```

---

## 📅 Milestones & Feature Breakdown

### Milestone 1: Pascal API Expansion for Data Science (`BlaiseDataScience.pas`) ✅ COMPLETED
> **Goal:** Empower Pascal programmers with complete tabular analytics, statistical visualizations, and machine learning models without writing raw Python scripts.

#### 1.1 New Native Scientific Charts (Chart.js via Pascal)
- [x] **`DF.PlotPie(Title, LabelCol, ValueCol)`**: Pie and doughnut charts with a modern palette and automatic percentages.
- [x] **`DF.PlotArea(Title, XCol, YCol)`**: Filled area chart with transparency and gradients.
- [x] **`DF.PlotHistogram(Title, Col, Bins)`**: Frequency distribution histogram with automatic bin calculation.
- [x] **`DF.PlotBoxPlot(Title, CategoryCol, ValueCol)`**: Boxplot for spread analysis and outlier detection.

#### 1.2 Fluent Data Manipulation (Pandas in Pascal)
- [x] **Expression Filtering**: `DF.Filter('RevenueK > 25.0 and Month in ["Jan", "Mar"]')`.
- [x] **Flexible Sorting**: `DF.SortBy('RevenueK', Ascending: Boolean)`.
- [x] **Dropping Columns / Nulls**: `DF.DropColumns(['ColA', 'ColB'])` and `DF.DropNA`.
- [x] **Grouping & Aggregation**: `DF.GroupBy('Category').Mean` and `DF.GroupBy('Category').Sum`.

#### 1.3 New Artificial Intelligence Models & Metrics
- [x] **`TPyLogisticRegression`**: Native binary and multiclass classification.
- [x] **`TPyDecisionTreeClassifier`**: Interpretable decision trees.
- [x] **Model Evaluation Metrics**:
  - `PyAccuracyScore(YTrue, YPred: TPySeries): Double`
  - `PyR2Score(YTrue, YPred: TPySeries): Double`
  - `PyConfusionMatrix(YTrue, YPred: TPySeries): TPyDataFrame` (renderable directly as a table).

---

### Milestone 2: Decoupled Modular Library Architecture (`frontend/server/packages/`) ✅ COMPLETED
> **Goal:** Fully decouple libraries from the native server (`server.exe`), modularizing each library (Pandas, Scikit-Learn, Math, etc.) into its own isolated folder under `packages/external/`, with dynamic auto-discovery in Free Pascal, native `uses` support in cells, and easy creation/distribution of new packages.

#### 2.1 Folder Structure & Granular Modular Separation
- [x] **`packages/core/`**: Minimal essential notebook core (`BlaiseOutput.pas`, I/O metadata, tables and charts).
- [x] **`packages/external/python_bridge/`**: Isolated communication bridge with the Python daemon (`BlaisePyKernel.pas`).
- [x] **`packages/external/pandas/`**: Official Pandas wrapper (`BlaisePandas.pas`, `requirements.txt`, `package.json`).
- [x] **`packages/external/sklearn/`**: Official Scikit-Learn wrapper (`BlaiseSklearn.pas`, `requirements.txt`, `package.json`).
- [x] **`packages/external/math/`**: Official native Pascal algebra and statistics package (`BlaiseMathKernel.pas`, `package.json`).
- [x] **`packages/external/datascience/`**: Backward-compatibility unit (`BlaiseDataScience.pas` aggregating `BlaisePandas` and `BlaiseSklearn`) ensuring no existing notebook breaks.

#### 2.2 Dynamic Auto-Discovery in `uCodeRunner.pas`
- [x] **Automatic Subfolder Discovery (`DiscoverPackageUnits`)**: Runtime scan of all subfolders in `packages/core/` and `packages/external/*`, adding paths to FPC `-Fu` without restarting the server.
- [x] **Smart Cell `uses` Parser**: Supports explicit `uses MyLib, BlaisePandas;` declarations in cells, preserving user imports and merging them with the minimal system core.
- [x] **Beginner-Friendly Compatibility Fallback**: Automatic injection of default libraries when a cell does not declare `uses`.

#### 2.3 `%pip install` Magic Command Directly in Cells
- [x] **Real-Time Execution & Streaming**: Intercepts `%pip install <package>` in `uCodeRunner` and dispatches it to the configured Python `pip`, streaming the output live to the cell console.

#### 2.4 Library Creation Documentation & Template
- [x] Documentation guide explaining how to create, package and distribute new libraries in `packages/external/`.
- [x] Ready-made starter template in `packages/external/_template/` with a Pascal Unit, `package.json`, `requirements.txt` and README.

---

### Milestone 3: Kernel Architecture & Performance (Pascal Backend) ✅ COMPLETED
> **Goal:** Deliver instant compilation, variable continuity across cells, and support for multi-output cells.

#### 3.1 Persistent Session Across Cells (Stateful Kernel)
- [x] **Shared Session Daemon**: Keeps the Python interpreter (`CPython 3.13`) and Pascal/Python variables running continuously alongside the server (`kernel/blaise_kernel_daemon.py`).
- [x] **Context Preservation**: Variables and DataFrames created in Cell 1 (e.g. `DF.SaveAs('sales_data')`) are immediately available in Cell 2 via `DF.Attach('sales_data')` without reloading.
- [x] **Session Reset**: The `Restart Kernel` command (toolbar button and WebSocket action `restart_kernel`) fully clears workspace memory and restarts the daemon state.

#### 3.2 Smart Compilation Cache (Zero-Delay Re-run)
- [x] **Cryptographic Code Hash**: Fast and precise SHA-1/SHA-256 signature in `uCodeRunner.pas`.
- [x] **Skip FPC Compilation (0ms Compilation)**: If the code is unchanged and the matching executable exists, execution is dispatched immediately without invoking the compiler (latency reduced from ~400ms to ~30ms).
- [x] **Automatic Cache Invalidation**: Automatic recompilation as soon as any character of the code changes or after a "Restart Kernel".

#### 3.3 Multiple Outputs in a Single Cell
- [x] **Payload Multiplexing**: A single execution emits multiple sequential charts and tables (`DF.ShowTable(...)`, `DF.PlotLine(...)`, `DF.PlotBar(...)`) via `@@BLAISE_PAYLOAD@@:` delimiters without overlap.
- [x] **Ordered Stacking**: Outputs are organized and stacked smoothly in the `BvOutput.bv` component, with uniform spacing and visual isolation of each card.

---

### Milestone 4: User Experience & Productivity (Frontend & UX) ✅ COMPLETED
> **Goal:** Provide a rich, professional, and accessible notebook editing experience.

#### 4.1 Autocompletion & Smart Syntax Highlighting
- [x] **Contextual Editor Suggestions**:
  - Object Pascal keywords: `begin`, `end`, `var`, `procedure`, `function`, `Format`, `Writeln`.
  - Fluent Data Science methods: `.AddColumn`, `.Column`, `.ShowTable`, `.PlotLine`, `.PlotBar`, `.ToCSV`, `.FromCSV`.
  - Trigger shortcut `Ctrl + Space` or typing the dot character (`.`).
- [x] **Enhanced Colorization**: Highlights strings, comments, keywords and scientific types (`TPyDataFrame`, `TPySeries`, `TVector`).

#### 4.2 Interactive Data Tables (DataGrid Pro)
- [x] **Column Sorting**: Click a column header to sort ascending/descending in the frontend.
- [x] **Quick Filter / Search**: Search bar to filter rows instantly in memory.
- [x] **Smart Pagination**: 10, 25, 50 or 100 rows per page with smooth navigation.
- [x] **Quick Export**: "Copy CSV" or "Download CSV" buttons directly in the generated table header.

---

### Milestone 5: Dashboard / Presentation Mode (Streamlit / Voila Style) ✅ COMPLETED
> **Goal:** Transform analytical notebooks into executive presentations and interactive dashboards with a single click.

#### 5.1 "Outputs Only" Mode (Dashboard View)
- [x] **Toolbar Toggle Button**: `📊 Dashboard View` button at the top of the screen and `Ctrl + Shift + D` shortcut.
- [x] **Code Hiding**: Hides code editors, line gutters and technical compilation indicators.
- [x] **Presentation Layout**:
  - Markdown/LaTeX text rendered as executive sections.
  - Full-width tables and charts or responsive side-by-side cards.
- [x] **Reading / Presentation Mode**: Ideal for sharing on meeting screens, executive presentations and print/PDF (`window.print()`).

---

### Milestone 6: Advanced Productivity & Editor Navigation (Frontend DX) ✅ COMPLETED
> **Goal:** Expand user productivity with intuitive notebook navigation, command history, and reusable snippet templates.

#### 6.1 Notebook-Level Action History & Undo/Redo ✅ COMPLETED
- [x] **Global Undo/Redo (`Ctrl+Z` / `Ctrl+Y`)**: Keeps a history of structural notebook actions (adding, deleting and reordering cells).
- [x] **Cell Trash (Quick Recovery)**: Restore accidentally deleted cells via the `Z` shortcut in command mode or the quick-restore banner.

#### 6.2 Cell Reordering via Drag & Drop ✅ COMPLETED
- [x] **Visual Drag Handle (`⠿`)**: Handle on the left side of each cell to drag and drop cells into the desired order.
- [x] **Visual Drop Feedback**: Animated indicator showing exactly where the cell will be dropped.

#### 6.3 Cross-Platform Portability (Windows/Linux) & Official CLI (`bvnb`) ✅ COMPLETED
- [x] **Removal of `Python4Lazarus` (`PythonEngine`) and Hardcoded Paths**: Eliminated hardcoded paths and the `Python4Lazarus` package dependency in `BlaisePyKernel.pas` and `uCodeRunner.pas`, keeping 100% of Python communication through the native HTTP JSON daemon (`TFPHttpClient`).
- [x] **Cross-Platform FPC & Python Auto-Discovery (Windows, Linux & macOS)**: Dynamic detection of `fpc` and `python3`/`python` via the system `PATH` and environment variables (`LOCALAPPDATA`, `/usr/bin`, `/usr/local/bin`), allowing anyone to clone and build without manual configuration.
- [x] **Official `bvnb` CLI — Diagnostics, Releases, Ecosystem & Updater (`bin/bvnb.pas`)**:
  - `bvnb doctor` & `bvnb --version`: Full tooling diagnostics (`Git`, `FPC`, `Lazarus`, `bv`, optional `delsafec`, `Python 3`, `numpy`, `pandas`, `scikit-learn`) with standalone release portability.
  - `bvnb self-update` & `bvnb channel [stable|nightly]`: Single-branch (`main`) GitHub Release updater (`stable` SemVer tags / weekly `nightly` pre-releases) plus `--from-source` sync and Windows-safe `bvnb rollback`.
  - `bvnb pkg` / `bvnb tools`: Canonical `registry/index.json` ecosystem integration with SHA-256 verification, `bvnb.lock` pinning, and `audit` commands.
  - `bvnb build`, `bvnb run`, `bvnb kill` and `bvnb setup-python`: Build, serving, port cleanup, and scientific Python setup commands.
- [x] **Official Documentation Update (`README.md` and `docs/user-guide/GETTING_STARTED.md`)**: Step-by-step build guide for Windows and Linux and complete `bvnb` CLI command reference.

#### 6.4 Automatic Table of Contents (Outline / TOC) ✅ COMPLETED
- [x] **Collapsible Side Panel**: Side drawer that automatically extracts Markdown headings (`#`, `##`, `###`) from the notebook.
- [x] **Smooth Scroll Navigation**: Clicking an outline item smoothly scrolls the page to the corresponding cell.

#### 6.5 Snippets & Code Recipes Catalog ✅ COMPLETED
- [x] **Quick Template Insertion Menu**: Toolbar modal to insert ready-made recipes (e.g. *Load CSV & Summary*, *Train/Test Split with Random Forest*, *Histogram + BoxPlot*).

#### 6.6 Optional DelSafe Language Support (FPC Backend) ✅ COMPLETED
- [x] **Optional `delsafec` Auto-Discovery**: Detects `delsafec` via `BLAISE_DELSAFE_EXE`, system `PATH`, or sibling `../DelSafe/bin` in `uCodeRunner.pas` and reports it as optional in `bvnb doctor`.
- [x] **Core DelSafe Notebook Module (`packages/core/blaise_nb.dels`)**: Exposes core outputs (`ShowText`, `ShowTable`, `ShowChart`, `ShowChartWithOptions`), native stats/regression (`VecSum`, `VecMean`, `VecMin`, `VecMax`, `VecVariance`, `VecStdDev`, `VecRange`, `VecLinearRegression`, `VecSummaryTable`), zero-JSON charts/tables (`ShowPairsTable`, `PlotBar`, `PlotLine`, `PlotArea`, `PlotPie`, `PlotScatter`), and ergonomic `NbDataFrame` handles (`Df*`, `PyRun`, `PyEval`, `PyReset`) for the shared Python daemon.
- [x] **DelSafe → FPC Pipeline**: Transpiles `.dels` cells via `delsafec emit pascal --silent` (auto-wrapping idiomatic inline-`let` snippets and adjusting ANSI error line/gutter numbers) and reuses the existing FPC compiler, SHA-1 cache (keyed by language + source), and `@@BLAISE_PAYLOAD@@:` visualizer.
- [x] **Polyglot Frontend & `.bynb` Support**: Adds cell language selector (`Pascal` / `DelSafe` / `Markdown`), DelSafe syntax highlighting, formatter, autocomplete, toolbar button, DelSafe recipes, backward-compatible `"language"` field in `.bynb`, and `examples/demo_delsafe.bynb`.

---

### Milestone 7: Advanced Visualizations & Interactive Widgets (Data Science Pro) ✅ COMPLETED
> **Goal:** Enhance data exploration with automated data profiling, interactive visual controls, and 3D representations.

#### 7.1 Inline Interactive Widgets & Filters ✅ COMPLETED
- [x] **Reactive Visual Controls**: `WidgetSlider`, `WidgetIntSlider`, `WidgetCheckbox`, `WidgetSelect`, and `WidgetText` for both **Object Pascal** (`BlaiseOutput.pas`) and **DelSafe** (`blaise_nb.dels`), rendered inline in `BvCell.bv` and visible in Dashboard View (with Light/Dark mode, Auto-run toggle, and Reset).
- [x] **Zero-Recompilation Auto-Re-execution**: Widget values are passed at runtime via `BLAISE_PARAM_<KEY>` environment variables (`params` in WebSocket `execute_cell`) without altering the SHA-1 compilation cache — delivering ~31 ms re-execution on both Pascal and DelSafe binaries.

#### 7.2 3D Charts & Geospatial Maps ✅ COMPLETED
> **Architecture:** Heavy WebGL/mapping assets (Plotly / Leaflet) are **not** bundled into the core `BlaiseNotebook` repository. They live in **`BlaiseNotebook-ecosystem`** as optional `[Co-Official]` packages (`bvnb-plotly3d`, `bvnb-geo`) installed on demand via `bvnb pkg install` (SHA-256 verified + `bvnb.lock`), with a lightweight lazy renderer & `/pkg-assets/<pkg>/<file>` route inside `BlaiseNotebook`.
- [x] **3D Surfaces & Scatter (`bvnb-plotly3d`)**: `BlaisePlotly3D.pas` + `blaise_plotly3d.dels` (`ShowPlotly3D`, `ShowScatter3D`, `ShowLine3D`, `ShowSurface3D`) rendered via lazy Plotly hook in `BvOutput.bv`.
- [x] **Interactive Geospatial Maps (`bvnb-geo`)**: `BlaiseGeo.pas` + `blaise_geo.dels` (`ShowGeoPoints`, `ShowGeoHeatmap`, `ShowGeoClusters`) rendered via lazy Leaflet hook in `BvOutput.bv`.

#### 7.3 Automatic Data Profiler for DataFrames ✅ COMPLETED
- [x] **One-Click Exploratory Summary**: `📈 Profile` button in the DataGrid Pro header showing inferred column types (`Numeric`, `Text`, `Boolean`, `Mixed`, `Empty`), missing/null counts, completeness %, unique counts, summary statistics (`Min`, `Mean`, `Median`, `Max`, `Std`), 8-bin numeric distribution histograms, and top categorical value bars.

---

### Milestone 8: Kernel Robustness, Monitoring & Production Export ✅ COMPLETED
> **Goal:** Deliver bulletproof execution control, real-time resource telemetry, and production-ready export targets.

#### 8.1 Safe Execution Interruption (Interrupt Kernel) ✅ COMPLETED
- [x] **"Stop Execution" Button (Interrupt)**: Non-blocking worker-thread execution (`TExecuteCellThread`) with thread-safe process termination (`TCriticalSection`) across execution, `fpc` compilation, and `delsafec` transpilation — aborts infinite loops in milliseconds without killing the Python daemon or losing in-memory variables.

#### 8.2 Real-Time Resource Monitor (Telemetry) ✅ COMPLETED
- [x] **Header Usage Indicator**: `/stats` endpoint on `blaise_kernel_daemon.py` (cross-platform RSS memory, uptime, active user variables & DataFrames), `kernel_stats` WebSocket event with FPC/DelSafe compile latency & cache-hit status, and compact telemetry pill in the notebook header.

#### 8.3 Self-Contained Production Export ✅ COMPLETED
- [x] **Native Vector PDF & Excel Table Export (`.pdf` / `.xlsx`)**: DataGrid Pro `📄 PDF` and `📊 Excel` buttons powered by BlaiseVue's built-in `BlaiseReports` engine (`ReportExportPDF` / `ReportExportExcel`) with automatic A4 Portrait/Landscape layout.
- [x] **Full-Notebook PDF Report (`.pdf`)**: Menu action rendering Markdown, tables, and live Chart.js canvas snapshots directly to A4 print-to-PDF via an isolated frame.
- [x] **Standalone HTML Export (`.html`)**: Single self-contained report with Light/Dark theme toggle, Print/PDF stylesheet, rendered Markdown, collapsible source code, searchable/sortable vanilla-JS tables, and live Chart.js charts with automatic offline inline PNG fallback.
- [x] **Executable Script Export (`.pas` / `.dels`)**: Improved Pascal export (merges explicit `uses` clauses and cleanly skips DelSafe cells) plus dedicated `.dels` module export (`exportDelSafeCode`).

#### 8.4 Multiple Kernels / Per-Workspace Isolation ✅ COMPLETED
- [x] **Isolated Sessions per Tab/Workspace**: `TKernelSessionManager` in `NotebookKernel.pas` allocates isolated `workspace/sessions/<session_id>/` directories and dedicated Python daemon ports (`9100..9199`) per browser tab (`sessionStorage`), injecting `BLAISE_PY_DAEMON_URL` into every Pascal/DelSafe binary and terminating all daemons cleanly on `close_session` or server shutdown.

---

## 🛠️ Technical Architecture & Technologies Involved

| Component | Technology | Role |
|---|---|---|
| **Server / Kernel** | Free Pascal Compiler (FPC 3.2.2) + Synopse mORMot 2 | AOT compilation, asynchronous WebSocket server and process manager |
| **Optional Language Frontend** | DelSafe (`delsafec emit pascal` -> FPC) + `blaise_nb.dels` | Optional memory-safe code cells transpiled to Free Pascal, sharing the SHA-1 cache and Python daemon |
| **Package Manager** | Modular package system (`packages/core/` and `packages/external/`) | Library decoupling, dynamic unit and wrapper auto-discovery |
| **Data & AI Bridge** | Persistent Python daemon (HTTP JSON) + CPython 3.13 + Pandas + Scikit-Learn | Optimized Data Science and Machine Learning execution |
| **Reactive Frontend** | BlaiseVue 4.0 SPA (Pascal-to-JS transpiler) | Virtual DOM, proxy-based reactivity, Single-File Components (`.bv`) |
| **Visualization** | Chart.js 4.x + Canvas 2D / WebGL | Hardware-accelerated responsive scientific charts |
| **File Format** | `.bynb` (JSON Schema) | Full compatibility and persistence of metadata, code and outputs |

---

## 📌 Updated Execution Order

1. **Phase 1 (Scientific Foundation - COMPLETED)**: Milestone 1 (New charts, fluent methods and models in `BlaiseDataScience.pas`).
2. **Phase 2 (Modular Architecture - COMPLETED)**: Milestone 2 (Decoupling into `packages/core/` and `packages/external/`, modularization of Pandas, Sklearn, Math, dynamic `uses` support and `%pip`).
3. **Phase 3 (Speed & Continuity - COMPLETED)**: Milestone 3 (Compilation cache, multiple outputs and persistent session).
4. **Phase 4 (Advanced Interface - COMPLETED)**: Milestone 4 (Pascal autocompletion and DataGrid Pro with pagination/sorting).
5. **Phase 5 (Final Presentation - COMPLETED)**: Milestone 5 (Executive Dashboard View).
6. **Phase 6 (Productivity, Portability & `bvnb` CLI - COMPLETED)**: Milestone 6 (Global Undo/Redo, cell Drag & Drop, Windows/Linux portability + `bvnb` Auto-Updater CLI, Outline/TOC and snippets catalog).
7. **Phase 7 — Priority 1 (COMPLETED)**: Automatic Data Profiler in DataGrid Pro (**7.3**), Safe Non-Blocking Execution Interrupt (**8.1**), Real-Time Resource Monitor / Telemetry (**8.2**), and Native PDF/Excel + Standalone `.html` + `.pas` / `.dels` Export (**8.3**).
8. **Phase 8 — Priority 2 (COMPLETED)**: Inline Interactive Widgets (**7.1** — `WidgetSlider`, `WidgetIntSlider`, `WidgetCheckbox`, `WidgetSelect`, `WidgetText` via `BLAISE_PARAM_*` env injection with ~31 ms 0ms-cache re-execution).
9. **Phase 9 — Priority 3 (COMPLETED)**: 3D Charts & Geospatial Maps (**7.2** — optional `[Co-Official]` packages `bvnb-plotly3d` & `bvnb-geo` in `BlaiseNotebook-ecosystem` + lazy renderer hooks & `/pkg-assets/` route) and Multi-Kernel / Per-Workspace Isolation (**8.4** — `TKernelSessionManager` with isolated workspaces & dedicated daemon ports).

---

*Document generated and maintained by the BlaiseNotebook engineering team.*
