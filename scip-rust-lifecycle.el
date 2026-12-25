;;; scip-rust-lifecycle.el --- SCIP index lifecycle management -*- lexical-binding: t; -*-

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

;; M3 of the scip.el plan (see PLAN.md): staleness detection and
;; background regeneration for SCIP indexes (see scip-rust-index.el for
;; generation and parsing).
;;
;; SCIP indexers are not file-incremental: editing one file requires
;; re-running the indexer on the whole workspace.  This file implements
;; the baseline + staleness strategy from the plan:
;;
;; - A baseline index is generated explicitly with
;;   `scip-rust-generate-index' and loaded into memory when a Rust
;;   buffer is opened.
;; - Staleness is detected by a list of saved-but-unindexed files
;;   (`scip-rust--dirty-files', fed by `after-save-hook') and by
;;   comparing document modification times against the index file.
;; - Navigation keeps serving the (possibly stale) index; a " SCIP*"
;;   mode line indicator marks staleness via `scip-rust-index-stale-p'.
;; - After `scip-rust-reindex-idle-seconds' of inactivity the index is
;;   regenerated in the background; the old index stays active until
;;   the new one replaces it.
;;
;; Enable `scip-rust-lifecycle-mode' to activate all of the above.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'time-date)
(require 'scip-rust-index)

(defcustom scip-rust-reindex-idle-seconds 30
  "Seconds of inactivity before a stale index is regenerated."
  :type 'number
  :group 'scip-rust)

(defcustom scip-rust-auto-reindex t
  "Whether `scip-rust-lifecycle-mode' regenerates stale indexes."
  :type 'boolean
  :group 'scip-rust)

(defcustom scip-rust-stale-check-interval 10
  "Seconds between staleness revalidation for the mode line indicator."
  :type 'number
  :group 'scip-rust)

(defvar scip-rust--dirty-files nil
  "Absolute file names saved since the index was generated.")

(defvar scip-rust--stale-state (make-hash-table :test #'equal)
  "Hash table mapping workspace roots to (STALE . TIME).
STALE is non-nil when the index is known to be outdated; TIME is when
the state was last computed.")

(defvar scip-rust--reindex-timers (make-hash-table :test #'equal)
  "Hash table mapping workspace roots to pending regeneration timers.")

(defun scip-rust--dirty-files-for-root (root)
  "Return the dirty files inside workspace ROOT."
  (cl-remove-if-not (lambda (file) (string-prefix-p root file))
                    scip-rust--dirty-files))

(defun scip-rust--ensure-index (root)
  "Return the cached index for ROOT, loading it from disk if needed."
  (or (gethash root scip-rust--indices)
      (when (file-readable-p (scip-rust--index-file root t))
        (let ((index (scip-rust-parse-index-file (scip-rust--index-file root t))))
          (puthash root index scip-rust--indices)
          index))))

(defun scip-rust--mtime-outdated-p (index root)
  "Non-nil when a document of INDEX is newer than the index on disk.
A missing document file also counts as outdated."
  (let ((project-root (or (plist-get (scip-index-metadata index) :project-root)
                          root))
        (index-time (file-attribute-modification-time
                     (file-attributes (scip-rust--index-file root t))))
        (outdated nil))
    (maphash (lambda (relative-path _document)
               (let ((file (expand-file-name relative-path project-root)))
                 (when (or (not (file-exists-p file))
                           (time-less-p index-time
                                        (file-attribute-modification-time
                                         (file-attributes file))))
                   (setq outdated t))))
             (scip-index-documents index))
    outdated))

(defun scip-rust-index-stale-p (&optional directory)
  "Non-nil when the SCIP index for DIRECTORY's workspace is outdated.
DIRECTORY defaults to the Cargo workspace root of `default-directory'.
The index is stale when Rust files were saved since it was generated
(see `scip-rust--dirty-files') or when any indexed document is newer
than the index file on disk.  The result is cached in
`scip-rust--stale-state' for the mode line indicator."
  (when-let ((root (or directory (scip-rust--workspace-root))))
    (let* ((root (file-name-as-directory (expand-file-name root)))
           (stale (or (scip-rust--dirty-files-for-root root)
                      (when-let ((index (scip-rust--ensure-index root)))
                        (scip-rust--mtime-outdated-p index root)))))
      (puthash root (cons (and stale t) (current-time)) scip-rust--stale-state)
      stale)))

(defun scip-rust--schedule-regenerate (root)
  "Schedule background regeneration of the index for ROOT."
  (when scip-rust-auto-reindex
    (when-let ((timer (gethash root scip-rust--reindex-timers)))
      (cancel-timer timer))
    (puthash root (run-with-timer scip-rust-reindex-idle-seconds nil
                                  #'scip-rust--regenerate root)
             scip-rust--reindex-timers)))

(defun scip-rust--regenerate (root)
  "Regenerate the index for ROOT if it is still stale."
  (remhash root scip-rust--reindex-timers)
  (let ((generate (get-process "scip-rust-generate-index"))
        (convert (get-process "scip-rust-convert")))
    (when (and (scip-rust-index-stale-p root)
               (not (and generate (process-live-p generate)))
               (not (and convert (process-live-p convert))))
      (scip-rust-generate-index root))))

(defun scip-rust--after-generate (root)
  "Reload the index of ROOT after generation and clear staleness."
  (when (file-readable-p (scip-rust--index-file root t))
    (scip-rust-load-index root))
  (setq scip-rust--dirty-files
        (cl-remove-if (lambda (file) (string-prefix-p root file))
                      scip-rust--dirty-files))
  (remhash root scip-rust--stale-state)
  (when-let ((timer (gethash root scip-rust--reindex-timers)))
    (cancel-timer timer)
    (remhash root scip-rust--reindex-timers)))

(defun scip-rust--after-save ()
  "Record the current buffer's file as dirty when its index exists."
  (when (and (buffer-file-name)
             (derived-mode-p 'rust-mode 'rust-ts-mode))
    (when-let ((root (scip-rust--workspace-root)))
      (let ((root (file-name-as-directory (expand-file-name root))))
        (when (or (gethash root scip-rust--indices)
                  (file-readable-p (scip-rust--index-file root t)))
          (let ((file (file-truename (buffer-file-name))))
            (unless (member file scip-rust--dirty-files)
              (push file scip-rust--dirty-files)))
          (puthash root (cons t (current-time)) scip-rust--stale-state)
          (scip-rust--schedule-regenerate root))))))

(defun scip-rust--load-index-for-buffer ()
  "Load the workspace index when visiting a Rust buffer with one."
  (when (buffer-file-name)
    (when-let ((root (scip-rust--workspace-root)))
      (let ((root (file-name-as-directory (expand-file-name root))))
        (when (or (gethash root scip-rust--indices)
                  (file-readable-p (scip-rust--index-file root t)))
          (scip-rust--ensure-index root))))))

(defun scip-rust--modeline-stale ()
  "Mode line element showing \" SCIP*\" while the index is stale."
  (when (derived-mode-p 'rust-mode 'rust-ts-mode)
    (when-let ((root (scip-rust--workspace-root)))
      (let* ((root (file-name-as-directory (expand-file-name root)))
             (entry (gethash root scip-rust--stale-state)))
        (if (or (null entry)
                (time-less-p (time-add (cdr entry) scip-rust-stale-check-interval)
                              (current-time)))
            (and (scip-rust-index-stale-p root) " SCIP*")
          (and (car entry) " SCIP*"))))))

;;;###autoload
(define-minor-mode scip-rust-lifecycle-mode
    "Global minor mode managing the SCIP index lifecycle for Rust buffers.
When enabled:
- opening a Rust buffer loads its workspace index into memory,
- saving a Rust file marks the index stale and shows \" SCIP*\" in the
  mode line,
- after `scip-rust-reindex-idle-seconds' of inactivity the index is
  regenerated in the background (when `scip-rust-auto-reindex'), and
  the fresh index replaces the old one on completion."
    :global t
    :group 'scip-rust
    (if scip-rust-lifecycle-mode
        (progn
          (add-hook 'after-save-hook #'scip-rust--after-save)
          (add-hook 'scip-rust-after-generate-index-hook #'scip-rust--after-generate)
          (add-hook 'rust-mode-hook #'scip-rust--load-index-for-buffer)
          (add-hook 'rust-ts-mode-hook #'scip-rust--load-index-for-buffer)
          (add-hook 'mode-line-misc-info #'scip-rust--modeline-stale))
      (remove-hook 'after-save-hook #'scip-rust--after-save)
      (remove-hook 'scip-rust-after-generate-index-hook #'scip-rust--after-generate)
      (remove-hook 'rust-mode-hook #'scip-rust--load-index-for-buffer)
      (remove-hook 'rust-ts-mode-hook #'scip-rust--load-index-for-buffer)
      (remove-hook 'mode-line-misc-info #'scip-rust--modeline-stale)))

(provide 'scip-rust-lifecycle)
;;; scip-rust-lifecycle.el ends here
