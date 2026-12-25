;;; scip-rust-benchmarks.el --- Performance benchmarks for scip.el -*- lexical-binding: t; -*-

;; Run from the repository root:
;;   emacs --batch -L . -L test -l test/scip-rust-benchmarks.el
;; To benchmark an existing SCIP JSON index instead of the synthetic one:
;;   SCIP_BENCH_INDEX=/path/to/index.json emacs --batch -L . -L test -l test/scip-rust-benchmarks.el
;;
;; Builds a synthetic medium-sized SCIP index and measures:
;; - JSON parsing (`scip-rust-parse-index-file')
;; - a serialized `prin1'/`read' cache round trip
;; - SQLite insert and point-query latency (Emacs 29+ built-in `sqlite')
;; - in-memory hash lookup latency for comparison

;;; Code:

(require 'scip-rust-index)
(require 'scip-rust-xref)
(require 'sqlite)

(defconst scip-rust-bench--file-count 150
  "Number of synthetic source files.")
(defconst scip-rust-bench--occurrences-per-file 60
  "Number of occurrences per synthetic file.")
(defconst scip-rust-bench--symbols-per-file 12
  "Number of symbol informations per synthetic file.")

(defun scip-rust-bench--make-json (root)
  "Generate a synthetic SCIP index JSON in ROOT and return its file path."
  (let (documents)
    (dotimes (i scip-rust-bench--file-count)
      (let (occurrences symbols)
        (dotimes (j scip-rust-bench--symbols-per-file)
          (let ((symbol (format "rust-analyzer cargo bench 0.1.0 lib/mod%03d/Type%02d#" i j)))
            (push (format "{\"symbol\":\"%s\",\"documentation\":[\"/// Doc %d %d.\"],\"kind\":49,\"display_name\":\"Type%02d\"}"
                          symbol i j j)
                  symbols)
            (dotimes (k 5)
              (push (format "{\"range\":[%d,%d,%d],\"symbol\":\"%s\",\"symbol_roles\":%d}"
                            (+ (* i 100) k) (* k 6) (+ (* k 6) 4) symbol
                            (if (= k 0) 1 0))
                    occurrences))))
        (push (format "{\"language\":\"rust\",\"relative_path\":\"src/mod%03d.rs\",\"occurrences\":[%s],\"symbols\":[%s],\"position_encoding\":1}"
                      i
                      (mapconcat #'identity (nreverse occurrences) ",")
                      (mapconcat #'identity (nreverse symbols) ","))
              documents)))
    (let ((json (format "{\"metadata\":{\"tool_info\":{\"name\":\"bench\",\"version\":\"1.0\"},\"project_root\":\"file://%s\",\"text_document_encoding\":1},\"documents\":[%s]}"
                        (directory-file-name root)
                        (mapconcat #'identity (nreverse documents) ",")))
          (file (expand-file-name ".scip/index.json" root)))
      (make-directory (file-name-directory file) t)
      (with-temp-file file
        (insert json))
      file)))

(defun scip-rust-bench--time (thunk &optional repeats)
  "Return the best wall-clock seconds of THUNK over REPEATS runs."
  (let ((repeats (or repeats 3))
        (best most-positive-fixnum))
    (dotimes (_ repeats)
      (let ((start (float-time)))
        (funcall thunk)
        (setq best (min best (- (float-time) start)))))
    best))

(defun scip-rust-bench--first-symbol (index)
  "Return a symbol from INDEX for query benchmarks."
  (catch 'symbol
    (maphash (lambda (_path document)
               (let ((occurrence (car (scip-document-occurrences document))))
                 (when occurrence
                   (throw 'symbol (scip-occurrence-symbol occurrence)))))
             (scip-index-documents index))
    nil))

(defun scip-rust-bench--hash-lookup (index symbol)
  "Simulate an in-memory symbol lookup in INDEX."
  (maphash (lambda (_path document)
             (gethash symbol (scip-document-symbols document)))
           (scip-index-documents index)))

(defun scip-rust-bench--top-symbol (index)
  "Return the symbol with the most occurrences in INDEX."
  (let ((counts (make-hash-table :test #'equal))
        (top nil)
        (top-count 0))
    (maphash (lambda (_path document)
               (dolist (occurrence (scip-document-occurrences document))
                 (let ((symbol (scip-occurrence-symbol occurrence)))
                   (when symbol
                     (let ((count (1+ (gethash symbol counts 0))))
                       (puthash symbol count counts)
                       (when (> count top-count)
                         (setq top symbol top-count count)))))))
             (scip-index-documents index))
    top))

(defun scip-rust-bench--sqlite-insert (db index)
  "Insert all rows of INDEX into DB."
  (sqlite-execute db "DELETE FROM documents")
  (sqlite-execute db "DELETE FROM occurrences")
  (sqlite-execute db "DELETE FROM symbols")
  (maphash
   (lambda (path document)
     (sqlite-execute db "INSERT INTO documents (path, language) VALUES (?, ?)"
                     (list path (scip-document-language document)))
     (dolist (occurrence (scip-document-occurrences document))
       (pcase-let ((`(,sl ,sc ,el ,ec) (scip-occurrence-range occurrence)))
         (sqlite-execute db "INSERT INTO occurrences (symbol, path, start_line, start_char, end_line, end_char, roles) VALUES (?, ?, ?, ?, ?, ?, ?)"
                         (list (scip-occurrence-symbol occurrence) path sl sc el ec
                               (scip-occurrence-symbol-roles occurrence)))))
     (maphash
      (lambda (symbol info)
        (sqlite-execute db "INSERT OR REPLACE INTO symbols (symbol, kind, documentation) VALUES (?, ?, ?)"
                        (list symbol (scip-symbol-information-kind info)
                              (scip-symbol-information-documentation info))))
      (scip-document-symbols document)))
   (scip-index-documents index)))

(defun scip-rust-bench--sqlite (index db-file)
  "Populate SQLite DB-FILE from INDEX and return query timings."
  (let ((db (sqlite-open db-file)))
    (sqlite-execute db "CREATE TABLE documents (path TEXT PRIMARY KEY, language TEXT)")
    (sqlite-execute db "CREATE TABLE occurrences (symbol TEXT, path TEXT, start_line INTEGER, start_char INTEGER, end_line INTEGER, end_char INTEGER, roles INTEGER)")
    (sqlite-execute db "CREATE INDEX occurrences_symbol ON occurrences (symbol)")
    (sqlite-execute db "CREATE TABLE symbols (symbol TEXT PRIMARY KEY, kind INTEGER, documentation TEXT)")
    (let ((insert-time (scip-rust-bench--time
                        (lambda ()
                          (sqlite-execute db "BEGIN")
                          (scip-rust-bench--sqlite-insert db index)
                          (sqlite-execute db "COMMIT"))
                        1))
          (symbol (scip-rust-bench--first-symbol index)))
      (let ((query-time (scip-rust-bench--time
                         (lambda ()
                           (dotimes (_ 200)
                             (sqlite-select db "SELECT path, start_line, start_char FROM occurrences WHERE symbol = ? AND roles = 1" (list symbol))))
                         1))
            (hash-time (scip-rust-bench--time
                        (lambda ()
                          (dotimes (_ 200)
                            (scip-rust-bench--hash-lookup index symbol)))
                        1)))
        (sqlite-close db)
        (list :insert insert-time :query query-time :hash hash-time :symbol symbol)))))

(let* ((root (file-name-as-directory (make-temp-file "scip-rust-bench-" t)))
       (json-file (or (getenv "SCIP_BENCH_INDEX")
                      (scip-rust-bench--make-json root)))
       (json-size (float (nth 7 (file-attributes json-file)))))
  (make-directory (expand-file-name ".scip" root) t)
  (if (getenv "SCIP_BENCH_INDEX")
      (message "Benchmark index: %s (%.1f MB)" json-file (/ json-size 1000000.0))
    (message "Synthetic index: %d files, %d occurrences, %d symbols, %.1f MB JSON"
             scip-rust-bench--file-count
             (* scip-rust-bench--file-count scip-rust-bench--occurrences-per-file)
             (* scip-rust-bench--file-count scip-rust-bench--symbols-per-file)
             (/ json-size 1000000.0)))
  (scip-rust-parse-index-file json-file) ; warm up
  (let* ((json-time (scip-rust-bench--time (lambda () (scip-rust-parse-index-file json-file))))
         (index (scip-rust-parse-index-file json-file))
         (cache-file (expand-file-name ".scip/index.elisp" root))
         (write-time (scip-rust-bench--time
                      (lambda ()
                        (with-temp-file cache-file
                          (prin1 index (current-buffer))))
                      1))
         (read-time (scip-rust-bench--time
                     (lambda ()
                       (with-temp-buffer
                         (insert-file-contents cache-file)
                         (goto-char (point-min))
                         (read (current-buffer))))
                     1)))
    (message "JSON parse:  %8.3f s" json-time)
    (message "Cache write: %8.3f s (once per regeneration)" write-time)
    (message "Cache read:  %8.3f s" read-time)
    (let ((read-back (with-temp-buffer
                       (insert-file-contents cache-file)
                       (goto-char (point-min))
                       (read (current-buffer)))))
      (message "Cache round trip: %S"
               (and (scip-index-p read-back)
                    (= (hash-table-count (scip-index-documents read-back))
                       (hash-table-count (scip-index-documents index))))))
    (let* ((db-file (expand-file-name ".scip/index.sqlite" root))
           (result (scip-rust-bench--sqlite index db-file)))
      (message "SQLite insert: %8.3f s" (plist-get result :insert))
      (message "SQLite query: %8.4f s / 200 lookups" (plist-get result :query))
      (message "Hash lookup:  %8.4f s / 200 lookups" (plist-get result :hash)))
    (let* ((top (scip-rust-bench--top-symbol index))
           (query-time (scip-rust-bench--time
                        (lambda ()
                          (scip-rust--symbol-xref-items index top 'reference))
                        1)))
      (message "Backend references query for %S: %.2f s" top query-time)))
  (delete-directory root t))

;;; scip-rust-benchmarks.el ends here
