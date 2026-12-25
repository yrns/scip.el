# SCIP Backend for Emacs `xref` — Implementation Plan

A detailed, phased implementation plan for building an SCIP (Semantic Code Intelligence Protocol) backend for Emacs `xref`, with Rust as the first supported language. The plan is designed to give you compiler-grade navigation that understands Rust traits, provides hover documentation, and supports incremental indexing—capabilities that `ctags` and `etags` fundamentally lack.

---

## 1. Architecture Overview

The system consists of four layers:

1. **Indexer Orchestration (Emacs Lisp):** Locates `rust-analyzer`, triggers `scip` generation, watches for changes, and manages the index lifecycle.
2. **Index Storage & Query Engine (Emacs Lisp):** Parses the binary SCIP protobuf output into an in-memory data structure optimized for fast lookup by symbol, file, and position. A persistent cache (e.g., a serialized hash table or SQLite via Emacs 29+'s built-in `sqlite` library) can accelerate startup.
3. **Xref Backend (Emacs Lisp):** Implements the `xref` generic functions (`xref-backend-definitions`, `xref-backend-references`, etc.) to serve navigation queries from the SCIP index.
4. **Extended Feature Layer (Emacs Lisp):** Adds commands for SCIP-only capabilities such as hover documentation, trait implementation discovery, and symbol kind filtering.

The backend is registered via `xref-backend-functions`, so `xref-find-definitions` and `xref-find-references` automatically route through SCIP when a Rust project with an index is active.

---

## 2. Phase 1: Foundation — Rust SCIP Index Generation

### 2.1. Command-Line Integration

Rust-analyzer ships a built-in `scip` subcommand that emits a protobuf index for an entire Cargo workspace. The invocation form is:

```shell
rust-analyzer scip . --output index.scip
```

The command must be run from the Cargo workspace root. For workspace members, it should be run per package if the workspace has multiple crates.

**Emacs Lisp functions to implement:**

- `scip-rust-generate-index (&optional directory)`: Runs `rust-analyzer scip` asynchronously via `make-process` or `call-process-shell-command`, capturing stdout/stderr into a log buffer. It should detect the workspace root by searching upward for `Cargo.toml` (using `locate-dominating-file`).
- `scip-rust--workspace-root`: Returns the Cargo workspace root for the current buffer.
- `scip-rust--rust-analyzer-executable`: Locates `rust-analyzer` on `exec-path` or via a customizable variable.

**Important:** SCIP generation is expensive because it performs a full-project analysis. Generation should therefore be **explicit or debounced**, not triggered on every buffer save.

### 2.2. Parsing the Protobuf Index

`rust-analyzer` emits binary protobuf (unless a JSON variant is explicitly requested). Emacs Lisp has no built-in protobuf parser. Two viable strategies exist:

- **Option A (Recommended for initial implementation):** Use the `scip` CLI tool (from the `scip-code/scip` project) to convert the binary index to JSON, then parse the JSON with Emacs's built-in `json-parse-buffer`. This keeps the Emacs Lisp layer simple and avoids implementing a protobuf decoder.
- **Option B:** Write a minimal protobuf wire-format decoder in Emacs Lisp for the specific SCIP schema fields you need (`Index`, `Document`, `Occurrence`, `SymbolInformation`). This is feasible because protobuf wire format is simple, but it is more work and more error-prone.

For the first iteration, **Option A** is strongly recommended. The conversion step can be cached: once the JSON representation exists, all subsequent Emacs operations work on JSON.

### 2.3. Core Data Model (Emacs Lisp)

Define `cl-defstruct` types that mirror the SCIP schema:

```elisp
(cl-defstruct scip-index
  metadata        ; project_root, tool_info, etc.
  documents)      ; hash-table: relative_path -> scip-document

(cl-defstruct scip-document
  relative-path
  language
  occurrences     ; vector of scip-occurrence
  symbols)        ; hash-table: symbol-string -> scip-symbol-information

(cl-defstruct scip-occurrence
  range           ; (start-line start-char end-line end-char)
  symbol          ; string
  symbol-roles)   ; bitmask: definition, reference, etc.

(cl-defstruct scip-symbol-information
  symbol
  documentation   ; string (hover text)
  kind            ; e.g., Trait, TraitMethod, Function, Struct
  relationships)  ; implementation relationships, etc.
```

The `symbols` hash table inside each document allows O(1) lookup of symbol metadata by the symbol string carried in an occurrence.

### 2.4. Persistent Storage (SQLite, Emacs 29+)

Emacs 29+ ships a built-in SQLite Lisp interface (`sqlite.el` with native
functions; guard with `sqlite-available-p` for builds without SQLite
support).  If index loading or memory usage becomes a problem (see the M5
benchmarks), the index can be kept in SQLite instead of re-parsed JSON on
every start: tables for documents, occurrences and symbols, indexed by
symbol and by file/range, repopulated on each regeneration.  Adopting
SQLite raises the minimum Emacs version to 29; the JSON + in-memory design
remains the default until then.

---

## 3. Phase 2: Xref Backend Implementation

### 3.1. Backend Registration

Define a backend symbol, e.g., `scip-rust`, and register it via `xref-backend-functions`:

```elisp
(defun scip-rust-xref-backend ()
  "Return the SCIP Rust xref backend when an index is available."
  (when (and (derived-mode-p 'rust-mode 'rust-ts-mode)
             (scip-rust-index-available-p))
    'scip-rust))

(add-hook 'xref-backend-functions #'scip-rust-xref-backend)
```

### 3.2. Required Xref Methods

The `xref` infrastructure dispatches on the backend symbol via `cl-defmethod`. The following methods are essential:

**`xref-backend-identifier-at-point`**

Returns the SCIP symbol string for the identifier at point. This is the most critical method: it must resolve the current position to a symbol using the index.

Algorithm:
1. Get the current buffer's file path (relative to the index's `project_root`).
2. Look up the document in `scip-index-documents`.
3. Find the occurrence whose range contains the current line/column.
4. Return the occurrence's `symbol` string as the identifier.

The returned identifier can carry text properties (e.g., the occurrence range) so that subsequent methods can disambiguate references to the same symbol at different locations.

**`xref-backend-definitions`**

Given an identifier (symbol string), return a list of `xref-item` objects.

Algorithm:
1. Retrieve the `scip-symbol-information` for the symbol from the index.
2. Find all occurrences across all documents where `symbol` matches and `symbol-roles` includes the **definition** bit.
3. For each definition occurrence, construct an `xref-item` using `xref-make` and `xref-make-file-location` (with the file path resolved from `project_root` + `relative_path`, and the line/column from the range).

**`xref-backend-references`**

Return all occurrences of the symbol that have the **reference** role. Exclude the definition occurrence itself (or include it based on user preference). Each reference is converted to an `xref-item` with a match span if `xref-match-length` is applicable.

**`xref-backend-apropos`**

Search the symbol table for symbols whose name matches a regexp. SCIP symbol strings encode the fully qualified name (e.g., `rust-analyzer cargo my_crate 0.1.0 Trait#method`), so a simple regexp match against the symbol string works. Return `xref-item` objects pointing to definition locations.

### 3.3. Handling Rust Traits

SCIP explicitly models Rust traits via symbol kinds such as **Trait** and **TraitMethod**. The xref backend does not need special handling for *finding* trait definitions—the symbol kind is metadata. However, for trait **implementation** relationships, SCIP records `relationships` on symbol information, which can be used in extended features (Phase 4).

---

## 4. Phase 3: Index Lifecycle & Incremental Updates

SCIP indexers are **not file-incremental**: modifying one file requires re-running the indexer on the entire project. Full re-indexing after every edit is impractical. The implementation should therefore adopt a **baseline + staleness** strategy:

### 4.1. Baseline Index

Generate a full SCIP index once (explicitly, via `scip-rust-generate-index`). Store it on disk (e.g., `.scip/rust.scip` or a serialized Elisp cache). Load it into memory when a Rust buffer is opened.

### 4.2. Staleness Detection

Maintain a list of **modified-but-unindexed** files. Two mechanisms can detect staleness:

- **File modification time comparison:** Compare each document's `mtime` against the index generation timestamp. If any Rust file is newer, mark the index as stale.
- **`after-save-hook` in Rust buffers:** Append the buffer's file path to a `scip-rust--dirty-files` list. This is lightweight and precise.

### 4.3. Incremental Refresh Strategy

When the index is stale, the backend has two options:

1. **Serve stale index with a warning:** Navigation still works for unmodified symbols; definitions/references in modified files may be slightly out of date. This is the pragmatic default during active editing.
2. **Debounced background regeneration:** After a configurable idle period (e.g., 30 seconds of no Rust edits), launch `rust-analyzer scip` in the background and replace the in-memory index upon completion. The old index remains active until the new one is ready, so navigation is never blocked.

A `scip-rust-index-stale-p` predicate can surface a modeline indicator (e.g., `SCIP*`) when the index is outdated.

---

## 5. Phase 4: Extended Features Beyond Xref

SCIP provides data that `xref` does not natively expose. Implement these as additional interactive commands:

### 5.1. Hover Documentation

SCIP `SymbolInformation` includes a `documentation` field containing markdown-formatted hover text (type signatures, doc comments).

**Command:** `scip-rust-describe-symbol` (bound to a key like `C-c C-d`).

Implementation: Resolve the symbol at point via `xref-backend-identifier-at-point`, look up its `scip-symbol-information`, and display `documentation` in a `*Help*`-like buffer or via `eldoc`. For Rust, this includes the full trait signature and method documentation.

### 5.2. Trait Implementation Discovery

SCIP symbol information includes `relationships` that encode implementation relationships (e.g., “Trait X is implemented by Struct Y”). A command `scip-rust-find-implementations` can:

1. Identify the trait symbol at point.
2. Search all symbol information for relationships pointing to that trait.
3. Present the implementing types as an `xref` result list or a completion buffer.

### 5.3. Symbol Kind Filtering

SCIP records fine-grained symbol kinds (Function, Struct, Trait, TraitMethod, Macro, etc.). A command `scip-rust-find-symbols-by-kind` can prompt for a kind and list all matching symbols in the project, using completion with annotations.

### 5.4. Diagnostics (Future)

SCIP `Diagnostic` messages attach compiler errors/warnings to documents. A future extension can surface these via Flycheck or a dedicated diagnostics buffer, though this is out of scope for the initial navigation-focused implementation.

---

## 6. Testing & Validation Strategy

### 6.1. Unit Tests (ERT)

- **Parser tests:** Feed sample SCIP JSON into the parser and assert that `scip-index`, `scip-document`, and `scip-occurrence` structures are populated correctly.
- **Range lookup tests:** Given a mock index and a buffer position, assert that `xref-backend-identifier-at-point` returns the correct symbol.
- **Trait symbol tests:** Verify that symbols with kind `Trait` and `TraitMethod` are parsed and retrieved correctly.

### 6.2. Integration Tests

Create a small Cargo workspace with:

- A trait definition and a struct implementing it.
- Functions that call trait methods.
- Doc comments on items.

Then assert that:

- `xref-find-definitions` on a trait method call jumps to the trait definition (not the impl, unless the user requests implementations).
- `xref-find-references` on a trait method returns all call sites.
- `scip-rust-describe-symbol` displays the doc comment and signature.

### 6.3. Performance Benchmarks

Measure index load time and query latency on a medium-sized Rust project (e.g., 100+ files). If in-memory parsing of JSON is too slow, consider caching the parsed index as a serialized Emacs Lisp data structure (`prin1`/`read`) for near-instant loading.

---

## 7. Deliverables & Milestones

| Milestone | Deliverable | Key Emacs Lisp files |
|---|---|---|
| **M1** | `rust-analyzer scip` invocation + JSON conversion + basic parser | `scip-rust-index.el` |
| **M2** | Xref backend with `identifier-at-point`, `definitions`, `references` | `scip-rust-xref.el` |
| **M3** | Staleness detection + background regeneration | `scip-rust-lifecycle.el` |
| **M4** | Hover documentation + trait implementation discovery | `scip-rust-extras.el` |
| **M5** | ERT test suite + performance tuning | `test/scip-rust-tests.el` |

The package should expose a single entry point (`scip-rust-mode` or a global minor mode) that activates the backend and lifecycle management for Rust buffers.

---

## 8. Key Risks & Mitigations

| Risk | Mitigation |
|---|---|
| **Protobuf decoding in Elisp is complex** | Use the `scip` CLI to convert to JSON; only implement protobuf decoding if the CLI is unavailable. |
| **Full re-indexing is slow** | Use the baseline + staleness strategy; never block navigation on regeneration; regenerate asynchronously. |
| **Index size for large projects** | Store a serialized cache; consider lazy loading of per-document data if memory is a concern. |
| **`rust-analyzer scip` requires a successful `cargo check`** | Document that the project must be in a compilable state for accurate indexing; surface cargo errors in the generation log. |
| **Xref identifier ambiguity** | Use text properties on the identifier string to carry the occurrence range, allowing `xref-backend-definitions` to disambiguate when multiple symbols share a name. |

This plan yields a working SCIP-backed `xref` backend for Rust within the first three milestones, with the extended SCIP features following once the core navigation is stable.
