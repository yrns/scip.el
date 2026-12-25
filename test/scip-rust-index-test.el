;;; scip-rust-index-test.el --- Tests for scip-rust-index.el -*- lexical-binding: t; -*-

;; Run from the repository root:
;;   emacs --batch -L . -L test -l test/scip-rust-index-test.el

;;; Code:

(require 'ert)
(require 'scip-rust-test-helper)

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

(ert-run-tests-batch-and-exit)
;;; scip-rust-index-test.el ends here
