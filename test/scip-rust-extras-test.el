;;; scip-rust-extras-test.el --- Tests for scip-rust-extras.el -*- lexical-binding: t; -*-

;; Run from the repository root:
;;   emacs --batch -L . -L test -l test/scip-rust-extras-test.el
;;
;; Self-contained: creates its own temporary workspace from the embedded
;; fixtures and needs only Emacs.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'scip-rust-extras)
(require 'scip-rust-extras-fixtures)

;; Stub `rust-mode' so `derived-mode-p' matches in tests.
(unless (fboundp 'rust-mode)
  (define-derived-mode rust-mode fundamental-mode "Rust"))

(defvar verify-visited-file-modtime)
(declare-function rust-mode nil "rust-mode")

(defconst scip-rust-extras-test--trait "rust-analyzer cargo demo 0.1.0 lib/Trait#")
(defconst scip-rust-extras-test--mystruct "rust-analyzer cargo demo 0.1.0 lib/MyStruct#")

(defun scip-rust-extras-test--write (file contents)
  (make-directory (file-name-directory file) t)
  (with-temp-file file
    (insert contents)))

(defun scip-rust-extras-test--make-workspace ()
  "Create a temporary workspace with the extras fixture index."
  (let ((root (file-name-as-directory (make-temp-file "scip-rust-extras-test-" t))))
    (scip-rust-extras-test--write (expand-file-name "Cargo.toml" root)
                                  scip-rust-extras-test--cargo-toml)
    (scip-rust-extras-test--write (expand-file-name "src/lib.rs" root)
                                  scip-rust-extras-test--rust-source)
    (scip-rust-extras-test--write
     (expand-file-name ".scip/index.json" root)
     (replace-regexp-in-string (regexp-quote "file:///tmp/xrefws")
                               (concat "file://" (directory-file-name root))
                               scip-rust-extras-test--index-json t t))
    root))

(defun scip-rust-extras-test--delete (root)
  (when (file-directory-p root)
    (delete-directory root t)))

(defun scip-rust-extras-test--goto (root line column)
  (find-file (expand-file-name "src/lib.rs" root))
  (rust-mode)
  (goto-char (point-min))
  (forward-line line)
  (forward-char column))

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
      (scip-rust-extras-test--delete root))))

(ert-deftest scip-rust-extras-test-describe-symbol ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-extras-test--goto root 0 12) ; inside "Trait" definition
          (scip-rust-describe-symbol)
          (with-current-buffer (help-buffer)
            (let ((text (buffer-string)))
              (should (string-match-p "A demo trait\\." text))
              (should (string-match-p "pub trait Trait" text))
              (should (string-match-p "; Trait" text)))))
      (when (get-buffer "*Help*")
        (kill-buffer "*Help*"))
      (scip-rust-extras-test--delete root))))

(ert-deftest scip-rust-extras-test-describe-symbol-no-symbol ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-extras-test--goto root 2 0) ; "}" -- no occurrence
          (should-error (scip-rust-describe-symbol) :type 'user-error))
      (scip-rust-extras-test--delete root))))

(ert-deftest scip-rust-extras-test-find-implementations ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-extras-test--goto root 0 12) ; on the Trait definition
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
      (scip-rust-extras-test--delete root))))

(ert-deftest scip-rust-extras-test-find-implementations-none ()
  (let ((root (scip-rust-extras-test--make-workspace)))
    (unwind-protect
        (progn
          (scip-rust-extras-test--goto root 3 13) ; on MyStruct, not a trait
          ;; No implementors: reports instead of signalling an error.
          (should (progn (scip-rust-find-implementations) t)))
      (scip-rust-extras-test--delete root))))

(ert-run-tests-batch-and-exit)
;;; scip-rust-extras-test.el ends here
