# 💾 Notebook File Format (.bynb)

BlaiseNotebook stores your work in a clean, human-readable format with the extension **`.bynb`** (*BlaiseVue Notebook*).

---

## 📄 What is a `.bynb` File?

A `.bynb` file is a standard JSON file that saves:
1. **Metadata**: The title, author, and runtime configuration of your notebook.
2. **Cells**: The code and Markdown notes you've written.
3. **Outputs**: Text outputs (`stdout`), error messages (`stderr`), and interactive visual payloads (Chart.js graphs and data tables).

Because it is standard JSON, you can easily:
- Store notebooks in **Git** repositories.
- Share them via email, Slack, or GitHub.
- Open them on any machine running BlaiseNotebook.

---

## 🗂️ How to Save and Open Notebooks

### Saving Your Work:
1. Click the **📁 Project** button in the top toolbar to open the sidebar.
2. Click **💾 Export Notebook (.bynb)**.
3. Your browser will download the `.bynb` file directly to your computer.

### Opening an Existing Notebook:
1. Click the **📁 Project** button.
2. Click **📂 Open Project (.bynb)** and choose the file from your computer.
3. All your cells, code, notes, and previous charts will load instantly!

---

## 🔍 Structure of a Notebook File

For developers and technical users, here is what a `.bynb` looks like inside:

```json
{
  "metadata": {
    "name": "my_analysis",
    "framework": "BlaiseVue",
    "engine": "Synopse mORMot 2 + Free Pascal + Python",
    "version": "1.0.0"
  },
  "cells": [
    {
      "id": "cell_1",
      "type": "markdown",
      "source": "# My First Analysis\nThis is a note."
    },
    {
      "id": "cell_2",
      "type": "code",
      "language": "pascal",
      "source": "Writeln('Hello World');",
      "execution_count": 1,
      "status": "success",
      "outputs": [
        {
          "type": "stream",
          "stream": "stdout",
          "text": "Hello World\n"
        }
      ]
    },
    {
      "id": "cell_3",
      "type": "code",
      "language": "delsafe",
      "source": "PrintLn(\"Hello from DelSafe!\");",
      "execution_count": 2,
      "status": "success",
      "outputs": [
        {
          "type": "stream",
          "stream": "stdout",
          "text": "Hello from DelSafe!\n"
        }
      ]
    }
  ]
}
```

### Cell Fields Reference

| Field | Required | Description |
| :--- | :--- | :--- |
| **`id`** | Yes | Unique cell identifier within the notebook. |
| **`type`** | Yes | `"code"` or `"markdown"`. |
| **`language`** | No | Used on `"type": "code"` cells: `"pascal"` (**default** when omitted, ensuring 100% backward compatibility with existing `.bynb` files) or `"delsafe"` (transpiled to Free Pascal via optional `delsafec emit pascal`, with automatic `blaise_nb` import for snippet cells). |
| **`source`** | Yes | Raw source text (Object Pascal, DelSafe, or Markdown). |
| **`execution_count`** | No | Sequential execution counter shown in `In [N]:`. |
| **`status`** | No | Current execution state (`"idle"`, `"running"`, `"success"`, `"error"`, `"aborted"`). |
| **`outputs`** | No | Array of captured `stream` (`stdout`/`stderr`) and rich visual payloads (`table`, `chart`). |
