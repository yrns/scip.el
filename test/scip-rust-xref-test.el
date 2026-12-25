;;; scip-rust-xref-test.el --- Tests for scip-rust-xref.el -*- lexical-binding: t; -*-

;; Run from the repository root:
;;   emacs --batch -L . -L test -l test/scip-rust-xref-test.el

;;; Code:

(require 'ert)
(require 'scip-rust-test-helper)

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

(ert-run-tests-batch-and-exit)
;;; scip-rust-xref-test.el ends here
