# 📘 BlaiseNotebook User Guide & Documentation

Welcome to **BlaiseNotebook** — the friendly, interactive notebook for **Object Pascal**! If you've ever used Jupyter Notebook or Google Colab, you'll feel right at home. 

BlaiseNotebook lets you write code, explore data, draw beautiful charts, and train AI models — all in real time directly from your browser!

---

## 🌟 What Can You Do with BlaiseNotebook?

- ⚡ **Write & Run Pascal (and Optional DelSafe) in the Browser**: No complex IDE setup needed. Write Object Pascal or idiomatic inline-`let` DelSafe code in cells, press `Shift + Enter`, and see results instantly via the Free Pascal backend!
- 📊 **Pure Pascal Data Science**: Use powerful Python libraries like **Pandas** and **Scikit-Learn** using native Pascal classes (`TPyDataFrame`, `TPySeries`, `TPyRandomForestRegressor`) — **no Python knowledge required**!
- 📈 **Interactive Charts Under Your Code**: Hardware-accelerated Chart.js line graphs, bar charts, and scatter plots appear right below each code block.
- 📝 **Rich Documentation**: Mix code with beautiful Markdown notes, bullet lists, tables, and LaTeX math formulas.
- 🌓 **Day & Night Themes**: Toggle between a clean, bright Flatly theme and an eye-friendly Dark mode with a single click.
- 🎛️ **Interactive Widgets, Data Profiler & Exports**: Build inline sliders/filters (`Widget*`) without cache invalidation, inspect columns with one-click DataGrid Pro profiling, and export to PDF, Excel, Standalone HTML, `.pas`, or `.dels`.
- ⚡ **Telemetry, Instant Interrupt & Multi-Kernel Isolation**: Monitor live RAM/cache latency in the header, abort long loops in ~16 ms without losing Python state, and run isolated Python daemons per browser tab.
- 💾 **Easy Project Files**: Save and load your work as portable `.bynb` notebook files to share with colleagues or students.
- 📦 **Modular Extensibility**: Install packages with `%pip` or `bvnb pkg install [--global|-g]` (SHA-256 verified via `bvnb.lock`), consume libraries with `uses`/`import`, and drop new libraries into `./packages/` or `frontend/server/packages/external/` with instant discovery!

---

## 🧭 Documentation Map

### User Guide (`user-guide/`)

| Guide | Description |
| :--- | :--- |
| 🚀 **[Getting Started Guide](user-guide/GETTING_STARTED.md)** | Step-by-step beginner guide: installation, `bvnb run`, toolbar overview, and running your first cell. |
| 🧩 **[Pascal & DelSafe Cells Guide](user-guide/CELLS_PASCAL_DELSAFE.md)** | How to write Object Pascal and idiomatic inline-`let` DelSafe cells, custom `uses`, `%pip`, and polyglot state sharing. |
| 🛠️ **[`bvnb` CLI Guide](user-guide/CLI_GUIDE.md)** | Complete command reference for `doctor`, `build`, `run`, `kill`, `self-update`, `channel`, `rollback`, `pkg`, and `tools`. |
| 📊 **[Data Science & Machine Learning Guide](user-guide/SCIENTIFIC_COMPUTING.md)** | How to load datasets, compute statistics, plot charts, and train AI models using pure Pascal. |
| 📦 **[Modular Packages & Extensibility](user-guide/PACKAGES.md)** | `%pip`, dynamic `uses`, creating packages/tools, `registry/index.json`, SHA-256 verification, and `bvnb.lock`. |

### Reference (`reference/`)

| Guide | Description |
| :--- | :--- |
| 📖 **[API Reference & Cheat Sheet](reference/API_REFERENCE.md)** | Object Pascal classes, fluent Data Science snippets, and DelSafe `blaise_nb.dels` quick reference. |
| 💾 **[Notebook Format Guide](reference/NOTEBOOK_FORMAT.md)** | JSON specification for `.bynb` files (including `"language"` field for Pascal and DelSafe). |

### Technical (`technical/`)

| Guide | Description |
| :--- | :--- |
| 🏗️ **[System Architecture & Internals](technical/ARCHITECTURE.md)** | BlaiseVue frontend, mORMot 2 server, Python daemon, language-aware SHA-1 cache, DelSafe pipeline, and WebSocket protocol. |

### Learning Tracks & Examples

| Guide | Description |
| :--- | :--- |
| 🎓 **[Complete Learning Tracks (Course)](course/README.md)** | **Start here!** A comprehensive 4-track course from absolute beginner to Machine Learning & AI. |
| 🧪 **[Hands-On Notebooks (Examples 1 to 9 + DelSafe)](../examples/README.md)** | Pre-built interactive `.bynb` notebooks progressing from fundamentals to AI pipelines and polyglot Pascal + DelSafe workflows. |

---

## ⚡ Quick 30-Second Start

1. Start the BlaiseNotebook server:
   ```bash
   bvnb run
   ```
   *(Or inside `frontend/`: `bv mormot run`)*
2. Open your browser at **`http://localhost:8090/`**.
3. Click on any code cell and press **`Shift + Enter`** to run it!
4. Check the **[Examples Course](../examples/README.md)** to learn all features step by step!
