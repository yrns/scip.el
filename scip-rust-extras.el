;;; scip-rust-extras.el --- SCIP hover docs and implementations -*- lexical-binding: t; -*-

;; Copyright (C) 2026 yrns
;;
;; Author: yrns
;; Version: 0.1.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: languages, tools
;; Homepage: https://github.com/yrns/scip.el

;; This file is not part of GNU Emacs.
;;
;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; M4 of the scip.el plan (see PLAN.md): SCIP-only features beyond xref —
;; hover documentation (`scip-rust-describe-symbol') and trait
;; implementation discovery (`scip-rust-find-implementations'), enabled
;; in Rust buffers by `scip-rust-mode'.
;;
;; Notes on rust-analyzer output:
;; - Hover text comes from SymbolInformation.documentation (doc comments)
;;   and signature_documentation (type signatures).
;; - rust-analyzer currently leaves SymbolInformation.relationships
;;   empty, so implementation discovery also recognizes rust-analyzer's
;;   symbol encoding for impl blocks: trait impl members have symbols of
;;   the form "… impl#[Type][Trait]name()."  Relationships are used when
;;   present (other indexers), with the symbol encoding as fallback.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'xref)
(require 'scip-rust-index)
(require 'scip-rust-xref)

(defvar scip-rust-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-d") #'scip-rust-describe-symbol)
    (define-key map (kbd "C-c C-i") #'scip-rust-find-implementations)
    map)
  "Keymap for `scip-rust-mode'.")

;;;###autoload
(define-minor-mode scip-rust-mode
  "Minor mode for SCIP-based Rust documentation and implementation queries.
\\{scip-rust-mode-map}"
  :lighter " SCIP"
  :group 'scip-rust)

(defun scip-rust--symbol-information (index symbol)
  "Return the `scip-symbol-information' for SYMBOL in INDEX, or nil."
  (catch 'found
    (maphash (lambda (_path document)
               (let ((info (gethash symbol (scip-document-symbols document))))
                 (when info (throw 'found info))))
             (scip-index-documents index))
    nil))

;;;###autoload
(defun scip-rust-describe-symbol ()
  "Show SCIP documentation for the symbol at point in a help buffer.
Displays the symbol's kind, its signature (when the indexer provides
one) and its markdown documentation."
  (interactive)
  (let* ((identifier (xref-backend-identifier-at-point 'scip-rust))
         (symbol (and identifier (substring-no-properties identifier))))
    (unless symbol
      (user-error "No SCIP symbol at point"))
    (when-let ((index (scip-rust--current-index)))
      (if-let ((info (scip-rust--symbol-information index symbol)))
          (with-help-window (help-buffer)
            (princ symbol)
            (when-let ((kind (scip-rust-symbol-kind-name
                              (scip-symbol-information-kind info))))
              (princ (format "  ; %s" kind)))
            (terpri)
            (when-let ((signature (scip-symbol-information-signature info)))
              (terpri) (terpri)
              (princ signature))
            (terpri) (terpri)
            (princ (if (string-empty-p
                        (scip-symbol-information-documentation info))
                       "No documentation available."
                     (scip-symbol-information-documentation info))))
        (message "scip-rust: no symbol information for %s" symbol)))))

(defun scip-rust--symbol-name (symbol)
  "Return the short name of SCIP SYMBOL, or nil for local symbols."
  (unless (string-prefix-p "local" symbol)
    (let* ((descriptor (car (last (split-string symbol " "))))
           (name (if (string-match "/\\([^/]*\\)\\'" descriptor)
                     (match-string 1 descriptor)
                   descriptor)))
      (replace-regexp-in-string "[/#().!:]+\\'" "" name))))

(defun scip-rust--impl-type-name (symbol trait-name)
  "Return the implementing type name if SCIP SYMBOL belongs to an impl
block for TRAIT-NAME, else nil.
rust-analyzer encodes trait impl members as \"… impl#[Type][Trait]name().\"."
  (when (and trait-name
             (string-match (concat "impl#\\[\\([^]]*\\)\\]\\["
                                   (regexp-quote trait-name) "\\]")
                           symbol))
    (match-string 1 symbol)))

(defun scip-rust--implementors (index trait-symbol)
  "Return implementors of TRAIT-SYMBOL in INDEX as an alist (LABEL . SYMBOL).
LABEL is a short display name; SYMBOL is the symbol to jump to.
Uses SymbolInformation relationships when present, and falls back to
rust-analyzer's impl block symbol encoding."
  (let ((trait-name (scip-rust--symbol-name trait-symbol))
        (implementors (make-hash-table :test #'equal)))
    ;; Relationships path (indexers that emit them).
    (maphash (lambda (_path document)
               (maphash (lambda (symbol info)
                          (when (cl-find-if
                                 (lambda (relationship)
                                   (and (equal (plist-get relationship :symbol)
                                               trait-symbol)
                                        (plist-get relationship :is-implementation)))
                                 (scip-symbol-information-relationships info))
                            (let ((label (or (scip-symbol-information-display-name info)
                                             symbol)))
                              (unless (gethash label implementors)
                                (puthash label (cons label symbol) implementors)))))
                        (scip-document-symbols document)))
             (scip-index-documents index))
    ;; rust-analyzer impl block symbol encoding fallback.
    (when trait-name
      (maphash (lambda (_path document)
                 (dolist (occurrence (scip-document-occurrences document))
                   (let ((symbol (scip-occurrence-symbol occurrence)))
                     (when-let ((type-name (and symbol
                                                (scip-rust--impl-type-name
                                                 symbol trait-name))))
                       (unless (gethash type-name implementors)
                         (puthash type-name (cons type-name symbol) implementors))))))
               (scip-index-documents index)))
    (let (result)
      (maphash (lambda (_label entry) (push entry result)) implementors)
      (nreverse result))))

(defun scip-rust--jump-to-definition (index symbol)
  "Jump to the first definition of SYMBOL in INDEX."
  (if-let ((item (car (scip-rust--symbol-xref-items index symbol 'definition))))
      (let ((marker (xref-location-marker (xref-item-location item))))
        (switch-to-buffer (marker-buffer marker))
        (goto-char marker))
    (message "scip-rust: no definition found for %s" symbol)))

;;;###autoload
(defun scip-rust-find-implementations ()
  "Find types implementing the trait at point, using SCIP data.
Presents the implementing types as a completion list; selecting one
jumps to its definition."
  (interactive)
  (let* ((identifier (xref-backend-identifier-at-point 'scip-rust))
         (trait (and identifier (substring-no-properties identifier))))
    (unless trait
      (user-error "No SCIP symbol at point"))
    (when-let ((index (scip-rust--current-index)))
      (let ((implementors (scip-rust--implementors index trait)))
        (if (null implementors)
            (message "scip-rust: no implementations found for %s" trait)
          (let ((choice (completing-read "Implementing type: "
                                         (mapcar #'car implementors) nil t)))
            (when-let ((entry (assoc choice implementors)))
              (scip-rust--jump-to-definition index (cdr entry)))))))))

(provide 'scip-rust-extras)
;;; scip-rust-extras.el ends here
