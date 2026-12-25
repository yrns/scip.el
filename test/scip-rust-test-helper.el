;;; scip-rust-test-helper.el --- Shared helpers for the ERT suites -*- lexical-binding: t; -*-

;; Shared setup for the scip.el test suites.  Tests create temporary
;; workspaces from the embedded fixtures (see scip-rust-test-fixtures.el)
;; and stub the external `rust-analyzer' and `scip' programs, so the
;; suites only need Emacs — no Rust toolchain or scip CLI installation.
;;
;; Run the suites from the repository root, for example:
;;   emacs --batch -L . -L test -l test/scip-rust-index-test.el

;;; Code:

(require 'ert)
(require 'scip-rust-index)
(require 'scip-rust-xref)
(require 'scip-rust-lifecycle)
(require 'scip-rust-test-fixtures)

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

(provide 'scip-rust-test-helper)
;;; scip-rust-test-helper.el ends here
