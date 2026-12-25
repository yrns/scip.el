;;; scip-rust-tests.el --- ERT test suite for scip.el -*- lexical-binding: t; -*-

;; Consolidated ERT test suite for scip.el (M1-M4).  Self-contained: tests
;; create temporary workspaces from the embedded fixtures and stub the
;; external `rust-analyzer' and `scip' programs, so only Emacs is needed.
;;
;; Run from the repository root:
;;   emacs --batch -L . -L test -l test/scip-rust-tests.el

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'scip-rust-index)
(require 'scip-rust-xref)
(require 'scip-rust-lifecycle)
(require 'scip-rust-extras)

;; ----- Fixtures (M1/M2) -----

(defconst scip-rust-test--m1-index-json
  "{\"metadata\":{\"tool_info\":{\"name\":\"rust-analyzer\",\"version\":\"1.0.0\",\"arguments\":[\"scip .\"]},\"project_root\":\"file:///tmp/demo\",\"text_document_encoding\":1},\"documents\":[{\"language\":\"rust\",\"relative_path\":\"src/lib.rs\",\"occurrences\":[{\"range\":[0,4,9],\"TypedRange\":null,\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"symbol_roles\":1,\"TypedEnclosingRange\":null},{\"TypedRange\":{\"SingleLineRange\":{\"start_character\":4,\"end_character\":9}},\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#method().\",\"symbol_roles\":8,\"TypedEnclosingRange\":null},{\"range\":[1,0,3,5],\"TypedRange\":null,\"symbol\":\"local 0\",\"enclosing_range\":[1,0,3,9],\"TypedEnclosingRange\":null}],\"symbols\":[{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"documentation\":[\"/// A demo trait.\",\"```rust\\ntrait Trait;\\n```\"],\"relationships\":[{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"is_implementation\":true}],\"kind\":53,\"display_name\":\"Trait\"}],\"position_encoding\":1}],\"external_symbols\":[{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"documentation\":[\"/// A demo trait.\",\"```rust\\ntrait Trait;\\n```\"],\"relationships\":[{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"is_implementation\":true}],\"kind\":53,\"display_name\":\"Trait\"}]}")

(defconst scip-rust-test--xref-index-json
  "{\"metadata\":{\"tool_info\":{\"name\":\"rust-analyzer\",\"version\":\"1.0.0\"},\"project_root\":\"file:///tmp/xrefws\",\"text_document_encoding\":1},\"documents\":[{\"language\":\"rust\",\"relative_path\":\"src/lib.rs\",\"occurrences\":[{\"range\":[0,10,15],\"TypedRange\":null,\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"symbol_roles\":1,\"TypedEnclosingRange\":null},{\"range\":[1,7,13],\"TypedRange\":null,\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#method().\",\"symbol_roles\":1,\"TypedEnclosingRange\":null},{\"range\":[4,12,17],\"TypedRange\":null,\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"TypedEnclosingRange\":null},{\"range\":[5,6,12],\"TypedRange\":null,\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#method().\",\"TypedEnclosingRange\":null},{\"range\":[7,13,18],\"TypedRange\":null,\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"TypedEnclosingRange\":null}],\"symbols\":[{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"documentation\":[\"/// A demo trait.\"],\"kind\":53,\"display_name\":\"Trait\"},{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#method().\",\"documentation\":[\"/// A demo method.\"],\"kind\":70,\"display_name\":\"method\"}],\"position_encoding\":1}]}")

(defconst scip-rust-test--rust-source
  "pub trait Trait {
    fn method(&self) {}
}
fn main() {
    let t = Trait;
    t.method();
}
    let é = Trait;
")

(defconst scip-rust-test--cargo-toml
  "[package]
name = \"demo\"
version = \"0.1.0\"
")


;; ----- Fixtures (M4) -----

(defconst scip-rust-extras-test--index-json
  "{\"metadata\":{\"tool_info\":{\"name\":\"rust-analyzer\",\"version\":\"1.0.0\"},\"project_root\":\"file:///tmp/xrefws\",\"text_document_encoding\":1},\"documents\":[{\"language\":\"rust\",\"relative_path\":\"src/lib.rs\",\"occurrences\":[{\"range\":[0,10,15],\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"symbol_roles\":1},{\"range\":[3,11,19],\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/MyStruct#\",\"symbol_roles\":1},{\"range\":[5,7,13],\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/impl#[MyStruct][Trait]method().\",\"symbol_roles\":1},{\"range\":[9,7,13],\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/impl#[MyOther][Trait]method().\",\"symbol_roles\":1}],\"symbols\":[{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"documentation\":[\"/// A demo trait.\"],\"kind\":53,\"display_name\":\"Trait\",\"signature_documentation\":{\"language\":\"rust\",\"text\":\"pub trait Trait\"}},{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/MyStruct#\",\"documentation\":[\"/// A struct implementing Trait.\"],\"kind\":49,\"display_name\":\"MyStruct\",\"relationships\":[{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/Trait#\",\"is_implementation\":true}]},{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/impl#[MyStruct][Trait]method().\",\"documentation\":[\"/// Impl method.\"],\"kind\":70,\"display_name\":\"method\",\"signature_documentation\":{\"language\":\"rust\",\"text\":\"fn method(&self)\"}},{\"symbol\":\"rust-analyzer cargo demo 0.1.0 lib/impl#[MyOther][Trait]method().\",\"documentation\":[\"/// Other impl method.\"],\"kind\":70,\"display_name\":\"method\"}],\"position_encoding\":1}]}")

(defconst scip-rust-extras-test--rust-source
  "pub trait Trait {
    fn method(&self) {}
}
pub struct MyStruct;
impl Trait for MyStruct {
    fn method(&self) {}
}
pub struct MyOther;
impl Trait for MyOther {
    fn method(&self) {}
}
")

(defconst scip-rust-extras-test--cargo-toml
  "[package]
name = \"demo\"
version = \"0.1.0\"
")



;; ----- Shared helpers -----

(defvar verify-visited-file-modtime)
(declare-function rust-mode nil "rust-mode")

;; Stub `rust-mode' so `derived-mode-p' matches in tests.
(unless (fboundp 'rust-mode)
  (define-derived-mode rust-mode fundamental-mode "Rust"))

(defun scip-rust-test--write (file contents)
  "Write CONTENTS to FILE, creating parent directories."
  (make-directory (file-name-directory file) t)
  (with-temp-file file
    (insert contents)))

(defun scip-rust-test--make-workspace (&optional with-index)
  "Create a temporary workspace and return its root directory.
WITH-INDEX selects fixture index data: `m1' for the M1 fixture index,
`xref' for the xref fixture index (both with the project root pointing
at the new workspace), nil for no index.  The workspace contains a
Cargo.toml and src/lib.rs."
  (let ((root (file-name-as-directory (make-temp-file "scip-rust-test-" t))))
    (scip-rust-test--write (expand-file-name "Cargo.toml" root)
                           scip-rust-test--cargo-toml)
    (scip-rust-test--write (expand-file-name "src/lib.rs" root)
                           scip-rust-test--rust-source)
    (when with-index
      (let ((json (if (eq with-index 'm1)
                      scip-rust-test--m1-index-json
                    scip-rust-test--xref-index-json)))
        (dolist (placeholder '("file:///tmp/demo" "file:///tmp/xrefws"))
          (setq json (replace-regexp-in-string (regexp-quote placeholder)
                                               (concat "file://" (directory-file-name root))
                                               json t t)))
        (scip-rust-test--write (expand-file-name ".scip/index.json" root) json)
        ;; Output printed by the stub `scip' in the generation tests.
        (scip-rust-test--write (expand-file-name ".scip/stub-index.json" root) json)))
    root))

(defun scip-rust-test--delete-directory (directory)
  "Recursively delete DIRECTORY if it exists."
  (when (file-directory-p directory)
    (delete-directory directory t)))

(defun scip-rust-test--stub-tools (root)
  "Create stub `rust-analyzer' and `scip' executables for workspace ROOT.
The stub rust-analyzer writes an empty file to `--output'; the stub scip
prints ROOT/.scip/stub-index.json.  Returns the bin directory to prepend
to `exec-path'."
  (let ((bin (file-name-as-directory (make-temp-file "scip-rust-test-bin" t))))
    (scip-rust-test--write
     (expand-file-name "rust-analyzer" bin)
     (concat "#!/bin/sh\n"
             "out=\"\"\n"
             "while [ $# -gt 0 ]; do\n"
             "  if [ \"$1\" = \"--output\" ]; then out=\"$2\"; shift 2; else shift; fi\n"
             "done\n"
             ": > \"$out\"\n"))
    (scip-rust-test--write
     (expand-file-name "scip" bin)
     (concat "#!/bin/sh\ncat \""
             (expand-file-name ".scip/stub-index.json" root) "\"\n"))
    (dolist (name '("rust-analyzer" "scip"))
      (set-file-modes (expand-file-name name bin) #o755))
    bin))

(defun scip-rust-test--goto (root line column)
  "Visit ROOT/src/lib.rs in `rust-mode' and move to LINE and COLUMN (zero-based)."
  (find-file (expand-file-name "src/lib.rs" root))
  (rust-mode)
  (goto-char (point-min))
  (forward-line line)
  (forward-char column))

(defun scip-rust-test--save ()
  "Save the current buffer without modtime verification prompts."
  (let ((verify-visited-file-modtime nil))
    (save-buffer)))

(defun scip-rust-test--wait-idle (root &optional timeout)
  "Wait until no regeneration timer or process remains for ROOT."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (< (float-time) deadline)
                (or (gethash root scip-rust--reindex-timers)
                    (let ((p (get-process "scip-rust-generate-index")))
                      (and p (process-live-p p)))
                    (let ((p (get-process "scip-rust-convert")))
                      (and p (process-live-p p)))))
      (accept-process-output nil 0.1))))



;; ----- Tests: index (M1) -----

(defconst scip-rust-test--m1-json-file
  (let ((file (make-temp-file "scip-rust-test-" nil ".json")))
    (with-temp-file file
      (insert scip-rust-test--m1-index-json))
    file)
  "Temporary file holding the M1 fixture index JSON.")

(ert-deftest scip-rust-test-parse-index ()
  (let* ((index (scip-rust-parse-index-file scip-rust-test--m1-json-file))
         (metadata (scip-index-metadata index))
         (documents (scip-index-documents index)))
    (should (equal (plist-get metadata :project-root) "/tmp/demo"))
    (should (equal (plist-get metadata :tool-name) "rust-analyzer"))
    (should (equal (plist-get metadata :tool-version) "1.0.0"))
    (should (equal (plist-get metadata :text-document-encoding) 1))
    (should (= (hash-table-count documents) 1))
    (let ((doc (gethash "src/lib.rs" documents)))
      (should doc)
      (should (equal (scip-document-language doc) "rust"))
      (should (= (length (scip-document-occurrences doc)) 3))
      (should (= (hash-table-count (scip-document-symbols doc)) 1)))))

(ert-deftest scip-rust-test-occurrences ()
  (let* ((index (scip-rust-parse-index-file scip-rust-test--m1-json-file))
         (doc (gethash "src/lib.rs" (scip-index-documents index)))
         (occs (scip-document-occurrences doc)))
    ;; Deprecated packed range, 3 elements, Definition role.
    (let ((occ (nth 0 occs)))
      (should (equal (scip-occurrence-range occ) '(0 4 0 9)))
      (should (equal (scip-occurrence-symbol occ)
                     "rust-analyzer cargo demo 0.1.0 lib/Trait#"))
      (should (= (scip-occurrence-symbol-roles occ) 1))
      (should (scip-rust-occurrence-definition-p occ)))
    ;; Typed single-line range (line 0 omitted from JSON), ReadAccess role.
    (let ((occ (nth 1 occs)))
      (should (equal (scip-occurrence-range occ) '(0 4 0 9)))
      (should (= (scip-occurrence-symbol-roles occ) 8))
      (should-not (scip-rust-occurrence-definition-p occ)))
    ;; Deprecated packed range, 4 elements.
    (let ((occ (nth 2 occs)))
      (should (equal (scip-occurrence-range occ) '(1 0 3 5)))
      (should (equal (scip-occurrence-symbol occ) "local 0")))))

(ert-deftest scip-rust-test-symbol-information ()
  (let* ((index (scip-rust-parse-index-file scip-rust-test--m1-json-file))
         (doc (gethash "src/lib.rs" (scip-index-documents index)))
         (info (gethash "rust-analyzer cargo demo 0.1.0 lib/Trait#"
                        (scip-document-symbols doc))))
    (should info)
    (should (string-match-p "A demo trait\\."
                            (scip-symbol-information-documentation info)))
    (should (string-match-p "```rust" (scip-symbol-information-documentation info)))
    (should (= (scip-symbol-information-kind info) 53))
    (should (equal (scip-rust-symbol-kind-name 53) "Trait"))
    (should (equal (scip-rust-symbol-kind-name 70) "TraitMethod"))
    (should (equal (scip-rust-symbol-kind-name 17) "Function"))
    (should-not (scip-rust-symbol-kind-name 999))
    (let ((relations (scip-symbol-information-relationships info)))
      (should (= (length relations) 1))
      (should (equal (plist-get (nth 0 relations) :symbol)
                     "rust-analyzer cargo demo 0.1.0 lib/Trait#"))
      (should (plist-get (nth 0 relations) :is-implementation))
      (should-not (plist-get (nth 0 relations) :is-reference)))))

(ert-deftest scip-rust-test-workspace-root ()
  (let ((root (scip-rust-test--make-workspace))
        (no-project (file-name-as-directory (make-temp-file "scip-rust-test-" t))))
    (unwind-protect
        (progn
          (should (equal (file-truename
                          (scip-rust--workspace-root (expand-file-name ".scip" root)))
                         (file-truename root)))
          (should-not (scip-rust--workspace-root no-project)))
      (scip-rust-test--delete-directory root)
      (scip-rust-test--delete-directory no-project))))

(ert-deftest scip-rust-test-load-index ()
  (let ((root (scip-rust-test--make-workspace 'm1)))
    (unwind-protect
        (let ((index (scip-rust-load-index root)))
          (should (scip-index-p index))
          (should (equal (gethash root scip-rust--indices) index))
          (should (= (hash-table-count (scip-index-documents index)) 1)))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-generate-index-e2e ()
  (let* ((root (scip-rust-test--make-workspace 'm1))
         (bin (scip-rust-test--stub-tools root))
         (exec-path (cons bin exec-path))
         (json-file (expand-file-name ".scip/index.json" root))
         (hook-root nil)
         (scip-rust-after-generate-index-hook
          (list (lambda (root) (setq hook-root root)))))
    (unwind-protect
        (progn
          (delete-file json-file)
          (scip-rust-generate-index root)
          (let ((process (get-process "scip-rust-generate-index")))
            (should process)
            (while (process-live-p process)
              (accept-process-output process 0.1)))
          (let ((process (get-process "scip-rust-convert")))
            (should process)
            (while (process-live-p process)
              (accept-process-output process 0.1)))
          (should (file-exists-p json-file))
          (should (equal hook-root root))
          ;; The generated JSON must parse into a working index.
          (let ((index (scip-rust-parse-index-file json-file)))
            (should (= (hash-table-count (scip-index-documents index)) 1))))
      (scip-rust-test--delete-directory root)
      (scip-rust-test--delete-directory bin))))


;; ----- Tests: xref backend (M2) -----

(defconst scip-rust-test--trait "rust-analyzer cargo demo 0.1.0 lib/Trait#")
(defconst scip-rust-test--method "rust-analyzer cargo demo 0.1.0 lib/Trait#method().")

(ert-deftest scip-rust-test-position-in-range-p ()
  ;; Single-line range (0 10 0 15), half-open.
  (should (scip-rust--position-in-range-p 0 10 '(0 10 0 15)))
  (should (scip-rust--position-in-range-p 0 14 '(0 10 0 15)))
  (should-not (scip-rust--position-in-range-p 0 15 '(0 10 0 15)))
  (should-not (scip-rust--position-in-range-p 0 9 '(0 10 0 15)))
  (should-not (scip-rust--position-in-range-p 1 12 '(0 10 0 15)))
  ;; Multi-line range (1 7 3 5).
  (should (scip-rust--position-in-range-p 1 7 '(1 7 3 5)))
  (should (scip-rust--position-in-range-p 2 0 '(1 7 3 5)))
  (should (scip-rust--position-in-range-p 3 4 '(1 7 3 5)))
  (should-not (scip-rust--position-in-range-p 3 5 '(1 7 3 5)))
  (should-not (scip-rust--position-in-range-p 1 6 '(1 7 3 5)))
  (should-not (scip-rust--position-in-range-p 0 0 '(1 7 3 5)))
  (should-not (scip-rust--position-in-range-p 4 0 '(1 7 3 5))))

(ert-deftest scip-rust-test-identifier-at-point ()
  (let ((root (scip-rust-test--make-workspace 'xref)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12) ; inside "Trait" definition (cols 10-14)
          (let ((id (xref-backend-identifier-at-point 'scip-rust)))
            (should (equal id scip-rust-test--trait))
            (should (get-text-property 0 'scip-rust-occurrence id)))
          (scip-rust-test--goto root 5 8) ; inside "method" call (cols 6-11)
          (should (equal (xref-backend-identifier-at-point 'scip-rust)
                         scip-rust-test--method))
          (scip-rust-test--goto root 0 0) ; "pub" -- no occurrence
          (should-not (xref-backend-identifier-at-point 'scip-rust))
          (scip-rust-test--goto root 2 0) ; "}" -- no occurrence
          (should-not (xref-backend-identifier-at-point 'scip-rust)))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-definitions ()
  (let ((root (scip-rust-test--make-workspace 'xref)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12)
          (let ((items (xref-backend-definitions 'scip-rust scip-rust-test--trait)))
            (should (= (length items) 1))
            (let* ((item (nth 0 items))
                   (loc (xref-item-location item)))
              (should (equal (xref-file-location-file loc)
                             (expand-file-name "src/lib.rs" root)))
              (should (= (xref-file-location-line loc) 1))
              (should (= (xref-file-location-column loc) 10))
              (should (equal (xref-item-summary item) "Trait"))
              (should-not (xref-match-length item))))
          (let ((items (xref-backend-definitions 'scip-rust scip-rust-test--method)))
            (should (= (length items) 1))
            (let* ((item (nth 0 items))
                   (loc (xref-item-location item)))
              (should (= (xref-file-location-line loc) 2))
              (should (= (xref-file-location-column loc) 7))
              (should (equal (xref-item-summary item) "method")))))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-references ()
  (let ((root (scip-rust-test--make-workspace 'xref)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12)
          (let ((items (xref-backend-references 'scip-rust scip-rust-test--trait)))
            ;; References on lines 5 and 8 (1-based); the definition is excluded.
            (should (= (length items) 2))
            (let* ((item (nth 0 items))
                   (loc (xref-item-location item)))
              (should (= (xref-file-location-line loc) 5))
              (should (= (xref-file-location-column loc) 12))
              (should (equal (xref-item-summary item) "Trait"))
              (should (equal (xref-match-length item) 5)))
            ;; Line 8 contains a multibyte char before the symbol: SCIP byte
            ;; column 13 must become character column 12.
            (let* ((item (nth 1 items))
                   (loc (xref-item-location item)))
              (should (= (xref-file-location-line loc) 8))
              (should (= (xref-file-location-column loc) 12))
              (should (equal (xref-item-summary item) "Trait"))
              (should (equal (xref-match-length item) 5))))
          (let ((items (xref-backend-references 'scip-rust scip-rust-test--method)))
            (should (= (length items) 1))
            (let* ((item (nth 0 items))
                   (loc (xref-item-location item)))
              (should (= (xref-file-location-line loc) 6))
              (should (= (xref-file-location-column loc) 6))
              (should (equal (xref-item-summary item) "method"))
              (should (equal (xref-match-length item) 6)))))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-references-include-definitions ()
  (let ((root (scip-rust-test--make-workspace 'xref))
        (scip-rust-xref-references-include-definitions t))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12)
          (should (= (length (xref-backend-references 'scip-rust scip-rust-test--trait)) 3)))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-apropos ()
  (let ((root (scip-rust-test--make-workspace 'xref)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12)
          (let ((items (xref-backend-apropos 'scip-rust "Trait")))
            (should (= (length items) 2))
            (should (= (xref-file-location-line (xref-item-location (nth 0 items))) 1))
            (should (= (xref-file-location-line (xref-item-location (nth 1 items))) 2)))
          (let ((items (xref-backend-apropos 'scip-rust "method")))
            (should (= (length items) 1))
            (should (equal (xref-item-summary (nth 0 items)) "method"))))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-backend-registration ()
  (let ((root (scip-rust-test--make-workspace 'xref))
        (no-index-root (scip-rust-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12)
          (should (eq (scip-rust-xref-backend) 'scip-rust))
          (should (eq (xref-find-backend) 'scip-rust))
          ;; A workspace without an index does not activate the backend.
          (with-temp-buffer
            (setq default-directory no-index-root)
            (rust-mode)
            (should-not (scip-rust-index-available-p))
            (should-not (scip-rust-xref-backend))))
      (scip-rust-test--delete-directory root)
      (scip-rust-test--delete-directory no-index-root))))


;; ----- Tests: lifecycle (M3) -----

(ert-deftest scip-rust-test-dirty-stale-modeline ()
  (let ((root (scip-rust-test--make-workspace 'xref))
        (scip-rust-lifecycle-mode nil)
        (scip-rust--dirty-files nil)
        (scip-rust-auto-reindex nil))
    (scip-rust-lifecycle-mode 1)
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 0)
          ;; Opening a Rust buffer loads the index (rust-mode-hook).
          (should (gethash root scip-rust--indices))
          (goto-char (point-max))
          (insert "\n// edit\n")
          (scip-rust-test--save)
          (should (member (file-truename (expand-file-name "src/lib.rs" root))
                          scip-rust--dirty-files))
          (should (scip-rust-index-stale-p root))
          (should (equal (scip-rust--modeline-stale) " SCIP*")))
      (scip-rust-lifecycle-mode -1)
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-mtime-staleness ()
  (let* ((root (scip-rust-test--make-workspace 'xref))
         (scip-rust--dirty-files nil)
         (file (expand-file-name "src/lib.rs" root))
         (original-time (file-attribute-modification-time (file-attributes file))))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 0)
          (scip-rust--ensure-index root)
          ;; Document older than the index file: fresh.
          (set-file-times file (time-subtract (current-time) 3600))
          (should-not (scip-rust-index-stale-p root))
          ;; Document newer than the index file: stale.
          (set-file-times file (time-add (current-time) 3600))
          (should (scip-rust-index-stale-p root)))
      (set-file-times file original-time)
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-no-index-noop ()
  (let ((root (scip-rust-test--make-workspace))
        (scip-rust-lifecycle-mode nil)
        (scip-rust--dirty-files nil)
        (scip-rust-auto-reindex nil))
    (scip-rust-lifecycle-mode 1)
    (unwind-protect
        (progn
          (find-file (expand-file-name "src/lib.rs" root))
          (rust-mode)
          (goto-char (point-max))
          (insert "fn main() {}\n")
          (scip-rust-test--save)
          ;; No index in this workspace: saves are ignored.
          (should-not scip-rust--dirty-files)
          (should-not (scip-rust-index-stale-p root)))
      (scip-rust-lifecycle-mode -1)
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-test-regeneration-e2e ()
  (let* ((root (scip-rust-test--make-workspace 'xref))
         (bin (scip-rust-test--stub-tools root))
         (exec-path (cons bin exec-path))
         (scip-rust-lifecycle-mode nil)
         (scip-rust--dirty-files nil)
         (scip-rust-reindex-idle-seconds 0.2)
         (scip-rust-auto-reindex t))
    (scip-rust-lifecycle-mode 1)
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 0)
          (goto-char (point-max))
          (insert "\n// another edit\n")
          (scip-rust-test--save)
          (should (scip-rust-index-stale-p root))
          (should (gethash root scip-rust--reindex-timers))
          (scip-rust-test--wait-idle root)
          ;; Generation completed: dirty files cleared, index reloaded,
          ;; and the freshly generated index is newer than the save.
          (should-not (scip-rust--dirty-files-for-root root))
          (should-not (scip-rust-index-stale-p root))
          (should (gethash root scip-rust--indices)))
      (scip-rust-lifecycle-mode -1)
      (scip-rust-test--delete-directory root)
      (scip-rust-test--delete-directory bin))))


;; ----- Tests: extras (M4) -----

(defconst scip-rust-extras-test--trait "rust-analyzer cargo demo 0.1.0 lib/Trait#")
(defconst scip-rust-extras-test--mystruct "rust-analyzer cargo demo 0.1.0 lib/MyStruct#")

(defun scip-rust-extras-test--make-workspace ()
  "Create a temporary workspace with the extras fixture index."
  (let ((root (file-name-as-directory (make-temp-file "scip-rust-extras-test-" t))))
    (scip-rust-test--write (expand-file-name "Cargo.toml" root)
                                  scip-rust-extras-test--cargo-toml)
    (scip-rust-test--write (expand-file-name "src/lib.rs" root)
                                  scip-rust-extras-test--rust-source)
    (scip-rust-test--write
     (expand-file-name ".scip/index.json" root)
     (replace-regexp-in-string (regexp-quote "file:///tmp/xrefws")
                               (concat "file://" (directory-file-name root))
                               scip-rust-extras-test--index-json t t))
    root))

(ert-deftest scip-rust-extras-test-parse-symbol-information ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (let* ((index (scip-rust-load-index root))
               (doc (gethash "src/lib.rs" (scip-index-documents index)))
               (trait (gethash scip-rust-extras-test--trait
                               (scip-document-symbols doc))))
          (should (equal (scip-symbol-information-display-name trait) "Trait"))
          (should (equal (scip-symbol-information-signature trait) "pub trait Trait"))
          (should (= (scip-symbol-information-kind trait) 53))
          (should (string-match-p "A demo trait\\."
                                  (scip-symbol-information-documentation trait))))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-extras-test-describe-symbol ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12) ; inside "Trait" definition
          (scip-rust-describe-symbol)
          (with-current-buffer (help-buffer)
            (let ((text (buffer-string)))
              (should (string-match-p "A demo trait\\." text))
              (should (string-match-p "pub trait Trait" text))
              (should (string-match-p "; Trait" text)))))
      (when (get-buffer "*Help*")
        (kill-buffer "*Help*"))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-extras-test-describe-symbol-no-symbol ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 2 0) ; "}" -- no occurrence
          (should-error (scip-rust-describe-symbol) :type 'user-error))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-extras-test-find-implementations ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 0 12) ; on the Trait definition
          (let (candidates)
            (cl-letf (((symbol-function 'completing-read)
                       (lambda (_prompt collection &rest _args)
                         (setq candidates collection)
                         "MyStruct")))
              (scip-rust-find-implementations))
            ;; MyStruct via relationships, MyOther via the impl symbol encoding.
            (should (member "MyStruct" candidates))
            (should (member "MyOther" candidates))
            ;; Selecting MyStruct jumps to its definition (line 4, 1-based).
            (should (equal (buffer-file-name)
                           (expand-file-name "src/lib.rs" root)))
            (should (= (line-number-at-pos) 4))
            (should (looking-at "MyStruct"))))
      (scip-rust-test--delete-directory root))))

(ert-deftest scip-rust-extras-test-find-implementations-none ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-test--goto root 3 13) ; on MyStruct, not a trait
          ;; No implementors: reports instead of signalling an error.
          (should (progn (scip-rust-find-implementations) t)))
      (scip-rust-test--delete-directory root))))


(ert-run-tests-batch-and-exit)
;;; scip-rust-tests.el ends here
