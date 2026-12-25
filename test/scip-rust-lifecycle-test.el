;;; scip-rust-lifecycle-test.el --- Tests for scip-rust-lifecycle.el -*- lexical-binding: t; -*-

;; Run from the repository root:
;;   emacs --batch -L . -L test -l test/scip-rust-lifecycle-test.el

;;; Code:

(require 'ert)
(require 'scip-rust-test-helper)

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

(ert-run-tests-batch-and-exit)
;;; scip-rust-lifecycle-test.el ends here
