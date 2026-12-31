# 🧩 Writing Code in Cells: Object Pascal vs. DelSafe

BlaiseNotebook lets you mix **Object Pascal** and optional **DelSafe** code cells inside the same `.bynb` notebook. Both compile and execute through the **same Free Pascal (`fpc`) compiler**, language-aware SHA-1 compilation cache, `@@BLAISE_PAYLOAD@@:` visualization protocol, and persistent Python daemon (`localhost:9099`).

---

## 🎯 Choosing a Cell Type & Using Recipes

Use the top toolbar, bottom insert buttons, or each cell's language selector to choose between:

- **`⚡ Pascal Code`** (`"language": "pascal"`, default) — Native Object Pascal cells with direct access to `BlaiseMathKernel`, `BlaisePandas`, `BlaiseSklearn`, and `BlaisePyKernel`.
- **`🛡️ DelSafe Code`** (`"language": "delsafe"`, optional) — Memory-safe DelSafe cells transpiled to Free Pascal via `delsafec emit pascal` with automatic `blaise_nb.dels` notebook helpers.
- **`📝 Markdown`** (`"type": "markdown"`) — Formatted prose, tables, code blocks, and LaTeX/KaTeX equations.
- **`📚 Recipes`** — Opens the built-in catalog of ready-made code snippets (Data Science, Machine Learning, Charts, and DelSafe recipes), defined inside `initSnippetsCatalog` in [`frontend/lib/blaise-notebook/BvNotebook.bv`](../../frontend/lib/blaise-notebook/BvNotebook.bv).

---

## ⚡ Object Pascal Cells (`code:pascal`)

The kernel (`frontend/server/uCodeRunner.pas`) wraps Object Pascal snippets automatically according to the code you write:

### 1. Direct Statements (Short Snippet)
No `begin ... end` wrapper is needed for simple statements:

```pascal
Writeln('Hello from BlaiseNotebook!');
PyRun('import numpy as np; total = float(np.arange(10).sum())');
Writeln('Sum from Python: ', PyEval('str(total)'));
```

### 2. Variable Declarations Block
When declaring local variables, use `var ... begin ... end;` (or end with `end.`):

```pascal
var
  DF: TPyDataFrame;
begin
  DF := TPyDataFrame.Create('sales');
  DF.AddColumn('Month', ['Jan', 'Feb', 'Mar']);
  DF.AddColumn('Revenue', [12000, 18500, 24000]);
  DF.ShowTable('Q1 Revenue', 10);
end;
```

### 3. Automatic vs. Explicit `uses`
- **No `uses` clause (default):** The kernel automatically imports:
  `SysUtils, Math, Classes, BlaiseOutput, BlaiseMathKernel, BlaisePyKernel, BlaiseDataScience, BlaisePandas, BlaiseSklearn`.
- **Explicit `uses` clause at the top of the cell:** The kernel keeps `SysUtils, Math, Classes, BlaiseOutput` and appends the units you list:
  ```pascal
  uses BlaisePandas, BlaiseSklearn;
  ```

### 4. Full Standalone Program
Start a cell with `program MyProgram;` to take full control over `{$mode ...}`, directives, and `uses`.

### 5. Magic `%pip` / `!pip` Cells
Install Python packages directly inside any code cell with real-time console output:

```text
%pip install scipy
```

---

## 🛡️ DelSafe Cells (`code:delsafe`, Optional FPC Backend)

DelSafe support is **100% optional** and activates automatically whenever `delsafec` is discovered from:
1. the `BLAISE_DELSAFE_EXE` environment variable,
2. your system `PATH`, or
3. a sibling `../DelSafe/bin` directory.

### 1. Idiomatic Snippet Style (Recommended)
Write inline `let` (immutable) or `var` (mutable) declarations and function calls directly — **no `module`, `program Main;`, or `var ... begin ... end;` wrapper is required**. The kernel automatically wraps the cell and imports `blaise_nb`:

```delsafe
let xs := VecRange(6, 1.0, 1.0);
let ys: array of Float64 := [12.0, 17.5, 24.2, 29.8, 35.1, 41.6];
let fit := VecLinearRegression(borrow xs, borrow ys);

PrintLn("Slope: %.3f | Intercept: %.3f | R^2: %.4f", fit.slope, fit.intercept, fit.r2);
VecSummaryTable("Y Distribution Summary", borrow ys);
PlotScatter("X vs Y Observations (DelSafe)", "Observed", borrow xs, borrow ys);
```

Another example using `ShowPairsTable` and `PlotBar`:

```delsafe
let labels: array of String := ["Q1", "Q2", "Q3", "Q4", "Q5"];
let scores: array of Float64 := [18.5, 24.0, 31.2, 27.8, 39.5];

PrintLn("Total: %.2f | Mean: %.2f | StdDev: %.2f", VecSum(borrow scores), VecMean(borrow scores), VecStdDev(borrow scores));
ShowPairsTable("Quarterly Throughput (DelSafe)", "Period", "Score", borrow labels, borrow scores);
PlotBar("Throughput by Period (DelSafe)", "Score", borrow labels, borrow scores);
```

> **💡 Tip on dynamic array literals:** In DelSafe, fixed-size arrays and dynamic arrays (`array of T`) are distinct types. When binding an array literal to pass by `borrow` into `Vec*`, `ShowPairsTable`, or `Plot*` helpers, annotate its type explicitly (e.g., `let ys: array of Float64 := [...]` or `let labels: array of String := [...]`).

### 2. Cells with Custom `type`, `function`, or `procedure`
When defining custom types or helper routines in a cell, include `program Main; begin ... end.` (the kernel still auto-imports `blaise_nb`).

### 3. Full Standalone DelSafe Module
Start the first non-comment line with `module my_cell;` and end with `end my_cell.`. In full modules, import `blaise_nb;` explicitly if you call notebook helpers.

---

## 🔄 Polyglot State Sharing (Pascal ↔ DelSafe)

Object Pascal and DelSafe cells share the exact same persistent Python daemon (`localhost:9099`). A Pandas DataFrame created in Pascal is immediately available in DelSafe via `DfAttach`:

```pascal
// Cell 1 — Object Pascal producer
var
  DF: TPyDataFrame;
begin
  DF := TPyDataFrame.Create('shared_metrics');
  DF.AddColumn('Month', ['Jan', 'Feb', 'Mar', 'Apr']);
  DF.AddColumn('RevenueK', [42.0, 48.5, 55.2, 61.8]);
  Writeln('Created shared_metrics!');
end;
```

```delsafe
// Cell 2 — DelSafe consumer
let df := DfAttach("shared_metrics");
PrintLn("Rows: %d | Mean RevenueK: %.2f", DfRowCount(borrow df), DfColMean(borrow df, "RevenueK"));
DfShowTable(borrow df, "shared_metrics (Viewed from DelSafe)", 10);
DfPlotLine(borrow df, "Month", "RevenueK", "Monthly Revenue Trend (DelSafe -> Chart.js)");
```

---

## 📚 Next Steps

- Run the complete polyglot notebook: [`examples/demo_delsafe.bynb`](../../examples/demo_delsafe.bynb)
- Browse all Object Pascal and DelSafe (`blaise_nb.dels`) helpers: [`API_REFERENCE.md`](../reference/API_REFERENCE.md)
- Manage packages and tools: [`PACKAGES.md`](PACKAGES.md)
