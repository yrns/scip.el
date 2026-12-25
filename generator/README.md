# scip-gen

External SCIP → SQLite generator for scip.el. Reads a SCIP protobuf index
directly (no JSON intermediate) and precomputes everything the Emacs xref
backend needs into a queryable SQLite database.

## Usage

```shell
cargo build --release
./target/release/scip-gen <index.scip> --output <index.sqlite>
```

The input is any SCIP index (e.g. produced by `rust-analyzer scip . --output
index.scip`). Source files are read from disk using the index's `project_root`
unless the document carries inline `text`.

## Schema

- `metadata(key, value)` — `project_root`, tool name/version, generator id.
- `documents(path, language)` — one row per indexed document.
- `items(symbol, roles, file, line, start_char, end_char, summary, match_length)`
  — one row per occurrence, with the source text and match length precomputed.
  `line` is 1-based; `start_char`/`end_char` are 0-based character columns
  (SCIP byte/code-unit offsets are converted using the document's
  `position_encoding`: UTF-8, UTF-16, or UTF-32).
- `symbols(symbol, display_name, kind, documentation, signature, enclosing_symbol)`
  — symbol metadata for hover/ apropos.
- `relationships(symbol, target, is_reference, is_implementation, is_type_definition, is_definition)`
  — symbol relationships (empty for rust-analyzer output, which relies on
  symbol-name encoding instead).

Indexes on `items(symbol)`, `items(file)`, `relationships(target)`, and
`relationships(symbol)` are created after bulk insertion.

## Design notes

- Parses the SCIP protobuf directly with the `scip` crate; no JSON conversion
  step and no protobuf decoding in Emacs Lisp.
- Each document is processed independently (`convert::process_document`), so
  generation parallelizes trivially with worker threads if needed.
- All rows are inserted in a single transaction with prepared statements.
- Occurrence summaries and match lengths are computed here, not in Emacs:
  constructing xref items in Elisp was the dominant cost of the previous
  in-Elisp pipeline (~6.7s of a 6.9s references query on the Rust standard
  library index).

## Performance

Measured on the Rust standard library index (rust-analyzer 1.100.1 over
`library/`: 67 MB .scip, 1104 documents, 510,787 occurrences):

- Generation: ~3.5 s single-threaded (release build).
- Resulting database: ~153 MB.
- Point queries: references for a macro with 11,089 call sites in ~43 ms;
  definitions in ~7 ms; symbol lookup in <1 ms.
