;;; scip-rust-index.el --- Generate and parse SCIP indexes for Rust -*- lexical-binding: t; -*-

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

;; M1 of the scip.el plan (see PLAN.md): generate a SCIP index for a
;; Cargo workspace with rust-analyzer, convert it to JSON with the scip
;; CLI, and parse the JSON into in-memory data structures.
;;
;; Two external programs must be available on `exec-path':
;;
;; - rust-analyzer, for `rust-analyzer scip <dir> --output <file>'.
;; - scip (https://github.com/scip-code/scip), for
;;   `scip print --json <file>'.
;;
;; The JSON produced by `scip print --json' uses the proto field names
;; (snake_case); see `scip-rust-parse-index-file' for the supported
;; schema.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'url-util)

(defgroup scip-rust nil
  "SCIP-based code intelligence for Emacs."
  :group 'tools)

(defcustom scip-rust-rust-analyzer-program "rust-analyzer"
  "Name of the rust-analyzer executable used to generate SCIP indexes."
  :type 'string
  :group 'scip-rust)

(defcustom scip-rust-scip-program "scip"
  "Name of the scip CLI executable used to convert indexes to JSON."
  :type 'string
  :group 'scip-rust)

(defcustom scip-rust-index-directory ".scip"
  "Directory inside the workspace root holding generated index files."
  :type 'string
  :group 'scip-rust)

(defvar scip-rust-after-generate-index-hook nil
  "Hook run after a SCIP index has been generated and written to disk.
Each function is called with one argument: the workspace root
directory.")

(cl-defstruct scip-index
  "A parsed SCIP index.
METADATA is a plist with keys :project-root, :tool-name,
:tool-version and :text-document-encoding.  DOCUMENTS is a hash table
mapping relative paths to `scip-document' objects."
  metadata
  documents)

(cl-defstruct scip-document
  "A SCIP document (one source file).
RELATIVE-PATH and LANGUAGE are strings.  OCCURRENCES is a list of
`scip-occurrence' objects.  SYMBOLS is a hash table mapping symbol
strings to `scip-symbol-information' objects."
  relative-path
  language
  occurrences
  symbols)

(cl-defstruct scip-occurrence
  "A SCIP occurrence.
RANGE is (START-LINE START-CHAR END-LINE END-CHAR), all zero-based.
SYMBOL is the SCIP symbol string.  SYMBOL-ROLES is a bitset of
`scip-rust--role-*' constants."
  range
  symbol
  symbol-roles)

(cl-defstruct scip-symbol-information
  "SCIP metadata for one symbol.
SYMBOL is the symbol string.  DOCUMENTATION is the markdown documentation
as a single string.  KIND is a SCIP symbol kind number (see
`scip-rust-symbol-kind-name').  RELATIONSHIPS is a list of plists with
keys :symbol, :is-reference, :is-implementation, :is-type-definition and
:is-definition.  DISPLAY-NAME is the short display name, SIGNATURE the
type signature text (when the indexer provides one) and ENCLOSING-SYMBOL
the symbol of the enclosing scope."
  symbol
  documentation
  kind
  relationships
  display-name
  signature
  enclosing-symbol)

(defconst scip-rust--role-definition #x1
  "Symbol role bit: the symbol is defined at this occurrence.")
(defconst scip-rust--role-import #x2
  "Symbol role bit: the symbol is imported at this occurrence.")
(defconst scip-rust--role-write-access #x4
  "Symbol role bit: the symbol is written at this occurrence.")
(defconst scip-rust--role-read-access #x8
  "Symbol role bit: the symbol is read at this occurrence.")
(defconst scip-rust--role-generated #x10
  "Symbol role bit: the occurrence is in generated code.")
(defconst scip-rust--role-test #x20
  "Symbol role bit: the occurrence is in test code.")
(defconst scip-rust--role-forward-definition #x40
  "Symbol role bit: the occurrence is a forward declaration.")

(defconst scip-rust--symbol-kind-names
  '((0 . "UnspecifiedKind")
    (1 . "Array")
    (2 . "Assertion")
    (3 . "AssociatedType")
    (4 . "Attribute")
    (5 . "Axiom")
    (6 . "Boolean")
    (7 . "Class")
    (8 . "Constant")
    (9 . "Constructor")
    (10 . "DataFamily")
    (11 . "Enum")
    (12 . "EnumMember")
    (13 . "Event")
    (14 . "Fact")
    (15 . "Field")
    (16 . "File")
    (17 . "Function")
    (18 . "Getter")
    (19 . "Grammar")
    (20 . "Instance")
    (21 . "Interface")
    (22 . "Key")
    (23 . "Lang")
    (24 . "Lemma")
    (25 . "Macro")
    (26 . "Method")
    (27 . "MethodReceiver")
    (28 . "Message")
    (29 . "Module")
    (30 . "Namespace")
    (31 . "Null")
    (32 . "Number")
    (33 . "Object")
    (34 . "Operator")
    (35 . "Package")
    (36 . "PackageObject")
    (37 . "Parameter")
    (38 . "ParameterLabel")
    (39 . "Pattern")
    (40 . "Predicate")
    (41 . "Property")
    (42 . "Protocol")
    (43 . "Quasiquoter")
    (44 . "SelfParameter")
    (45 . "Setter")
    (46 . "Signature")
    (47 . "Subscript")
    (48 . "String")
    (49 . "Struct")
    (50 . "Tactic")
    (51 . "Theorem")
    (52 . "ThisParameter")
    (53 . "Trait")
    (54 . "Type")
    (55 . "TypeAlias")
    (56 . "TypeClass")
    (57 . "TypeFamily")
    (58 . "TypeParameter")
    (59 . "Union")
    (60 . "Value")
    (61 . "Variable")
    (62 . "Contract")
    (63 . "Error")
    (64 . "Library")
    (65 . "Modifier")
    (66 . "AbstractMethod")
    (67 . "MethodSpecification")
    (68 . "ProtocolMethod")
    (69 . "PureVirtualMethod")
    (70 . "TraitMethod")
    (71 . "TypeClassMethod")
    (72 . "Accessor")
    (73 . "Delegate")
    (74 . "MethodAlias")
    (75 . "SingletonClass")
    (76 . "SingletonMethod")
    (77 . "StaticDataMember")
    (78 . "StaticEvent")
    (79 . "StaticField")
    (80 . "StaticMethod")
    (81 . "StaticProperty")
    (82 . "StaticVariable")
    (84 . "Extension")
    (85 . "Mixin")
    (86 . "Concept"))
  "Alist mapping SCIP symbol kind numbers to their names.")

(defun scip-rust-symbol-kind-name (kind)
  "Return the SCIP name of symbol kind KIND, or nil if unknown."
  (alist-get kind scip-rust--symbol-kind-names))

(defun scip-rust-occurrence-definition-p (occurrence)
  "Non-nil when OCCURRENCE marks a symbol definition."
  (/= (logand (scip-occurrence-symbol-roles occurrence)
              scip-rust--role-definition)
      0))

(defun scip-rust--workspace-root (&optional directory)
  "Return the root of the Cargo workspace containing DIRECTORY.
DIRECTORY defaults to `default-directory'.  Return nil when no
Cargo.toml exists in DIRECTORY or any of its parent directories."
  (locate-dominating-file (or directory default-directory) "Cargo.toml"))

(defun scip-rust--rust-analyzer-executable ()
  "Return the rust-analyzer executable, or signal an error."
  (or (executable-find scip-rust-rust-analyzer-program)
      (user-error "rust-analyzer not found on `exec-path' (set `scip-rust-rust-analyzer-program')")))

(defun scip-rust--scip-executable ()
  "Return the scip CLI executable, or signal an error."
  (or (executable-find scip-rust-scip-program)
      (user-error "scip CLI not found on `exec-path' (set `scip-rust-scip-program')")))

(defun scip-rust--index-file (root &optional json)
  "Return the SCIP index file path for workspace ROOT.
When JSON is non-nil, return the converted JSON file path instead."
  (expand-file-name (if json "index.json" "index.scip")
                    (expand-file-name scip-rust-index-directory root)))

(defun scip-rust--log-buffer ()
  "Return the SCIP generation log buffer."
  (get-buffer-create "*scip-rust-index*"))

;;;###autoload
(defun scip-rust-generate-index (&optional directory)
  "Generate a SCIP index for the Rust workspace containing DIRECTORY.
DIRECTORY defaults to the Cargo workspace root of `default-directory'.

The command runs asynchronously: first `rust-analyzer scip' writes the
binary index, then `scip print --json' converts it to JSON next to it.
Progress is shown in the `*scip-rust-index*' buffer.  When conversion
finishes, `scip-rust-after-generate-index-hook' runs with the workspace
root as its only argument."
  (interactive)
  (let* ((root (or directory (scip-rust--workspace-root)
                   (user-error "No Cargo.toml found for %s" default-directory)))
         (root (file-name-as-directory (expand-file-name root)))
         (rust-analyzer (scip-rust--rust-analyzer-executable))
         (index-file (scip-rust--index-file root)))
    (make-directory (file-name-directory index-file) t)
    (with-current-buffer (scip-rust--log-buffer)
      (erase-buffer)
      (insert (format "Generating SCIP index for %s\n" root)))
    (let ((process (make-process :name "scip-rust-generate-index"
                                 :buffer (scip-rust--log-buffer)
                                 :command (list rust-analyzer "scip" root
                                                "--output" index-file)
                                 :sentinel #'scip-rust--generate-sentinel
                                 :noquery t)))
      (process-put process 'scip-root root)
      process)))

(defun scip-rust--generate-sentinel (process event)
  "Sentinel for the `rust-analyzer scip' PROCESS.  EVENT is the status event."
  (when (memq (process-status process) '(exit signal))
    (let ((root (process-get process 'scip-root))
          (log (process-buffer process)))
      (with-current-buffer log
        (goto-char (point-max))
        (insert (format "\nrust-analyzer exited: %s" (string-trim event))))
      (if (zerop (process-exit-status process))
          (scip-rust--start-conversion root process)
        (with-current-buffer log
          (insert "\nSCIP index generation failed.\n"))))))

(defun scip-rust--start-conversion (root generate-process)
  "Convert the index of workspace ROOT to JSON with the scip CLI.
GENERATE-PROCESS is the finished `rust-analyzer scip' process."
  (let* ((index-file (scip-rust--index-file root))
         (scip (scip-rust--scip-executable))
         (process (make-process :name "scip-rust-convert"
                                :buffer (generate-new-buffer " *scip-rust-convert*")
                                :command (list scip "print" "--json" index-file)
                                :sentinel #'scip-rust--convert-sentinel
                                :noquery t)))
    (process-put process 'scip-root root)
    (process-put process 'scip-json-file (scip-rust--index-file root t))
    (process-put process 'scip-log-buffer (process-buffer generate-process))
    process))

(defun scip-rust--convert-sentinel (process event)
  "Sentinel for the `scip print --json' PROCESS.  EVENT is the status event."
  (when (memq (process-status process) '(exit signal))
    (let ((root (process-get process 'scip-root))
          (json-file (process-get process 'scip-json-file))
          (log (process-get process 'scip-log-buffer))
          (buffer (process-buffer process))
          (success (zerop (process-exit-status process))))
      (unwind-protect
          (if success
              (with-current-buffer buffer
                (write-region (point-min) (point-max) json-file nil 'silent))
            (when (buffer-live-p log)
              (with-current-buffer log
                (goto-char (point-max))
                (insert (format "\nscip print failed: %s\n%s\n"
                                (string-trim event)
                                (with-current-buffer buffer
                                  (buffer-string)))))))
        (kill-buffer buffer))
      (when success
        (when (buffer-live-p log)
          (with-current-buffer log
            (goto-char (point-max))
            (insert (format "Wrote %s\n" json-file))))
        (message "scip-rust: index for %s written to %s" root json-file)
        (run-hook-with-args 'scip-rust-after-generate-index-hook root)))))

(defun scip-rust--project-root-path (project-root)
  "Convert the SCIP PROJECT-ROOT URI to a local directory path."
  (if (and project-root (string-prefix-p "file://" project-root))
      (url-unhex-string (substring project-root (length "file://")))
    project-root))

(defun scip-rust--typed-range-to-list (typed)
  "Convert a JSON TypedRange value TYPED to a range list."
  (cond
   ((alist-get 'SingleLineRange typed)
    (let ((range (alist-get 'SingleLineRange typed)))
      (let ((line (or (alist-get 'line range) 0)))
        (list line
              (or (alist-get 'start_character range) 0)
              line
              (or (alist-get 'end_character range) 0)))))
   ((alist-get 'MultiLineRange typed)
    (let ((range (alist-get 'MultiLineRange typed)))
      (list (or (alist-get 'start_line range) 0)
            (or (alist-get 'start_character range) 0)
            (or (alist-get 'end_line range) 0)
            (or (alist-get 'end_character range) 0))))
   (t nil)))

(defun scip-rust--occurrence-range (object)
  "Return the range of occurrence JSON OBJECT.
The result is (START-LINE START-CHAR END-LINE END-CHAR).  Prefers the
typed range when present, falling back to the deprecated packed
`range' field (three or four elements)."
  (or (scip-rust--typed-range-to-list (alist-get 'TypedRange object))
      (let ((range (alist-get 'range object)))
        (pcase (length range)
          (3 (list (nth 0 range) (nth 1 range) (nth 0 range) (nth 2 range)))
          (4 range)
          (_ nil)))))

(defun scip-rust--parse-occurrence (object)
  "Parse occurrence JSON OBJECT into a `scip-occurrence'."
  (make-scip-occurrence
   :range (scip-rust--occurrence-range object)
   :symbol (alist-get 'symbol object)
   :symbol-roles (or (alist-get 'symbol_roles object) 0)))

(defun scip-rust--parse-documentation (documentation)
  "Render SCIP DOCUMENTATION as a single string.
DOCUMENTATION is a list of markdown strings; older indexes wrap each
entry in an object with a `text' field, which is accepted too."
  (mapconcat (lambda (entry)
               (if (stringp entry)
                   entry
                 (or (alist-get 'text entry) "")))
             documentation
             "\n\n"))

(defun scip-rust--parse-relationship (object)
  "Parse relationship JSON OBJECT into a plist."
  (list :symbol (alist-get 'symbol object)
        :is-reference (and (alist-get 'is_reference object) t)
        :is-implementation (and (alist-get 'is_implementation object) t)
        :is-type-definition (and (alist-get 'is_type_definition object) t)
        :is-definition (and (alist-get 'is_definition object) t)))

(defun scip-rust--parse-symbol-information (object)
  "Parse symbol information JSON OBJECT into a `scip-symbol-information'."
  (make-scip-symbol-information
   :symbol (alist-get 'symbol object)
   :documentation (scip-rust--parse-documentation (alist-get 'documentation object))
   :kind (or (alist-get 'kind object) 0)
   :relationships (mapcar #'scip-rust--parse-relationship
                          (alist-get 'relationships object))
   :display-name (alist-get 'display_name object)
   :signature (alist-get 'text (alist-get 'signature_documentation object))
   :enclosing-symbol (alist-get 'enclosing_symbol object)))

(defun scip-rust--parse-document (object)
  "Parse document JSON OBJECT into a `scip-document'."
  (let ((document (make-scip-document
                   :relative-path (alist-get 'relative_path object)
                   :language (alist-get 'language object)
                   :occurrences (mapcar #'scip-rust--parse-occurrence
                                        (alist-get 'occurrences object))
                   :symbols (make-hash-table :test #'equal))))
    (dolist (symbol (alist-get 'symbols object))
      (let ((info (scip-rust--parse-symbol-information symbol)))
        (puthash (scip-symbol-information-symbol info) info
                 (scip-document-symbols document))))
    document))

(defun scip-rust--parse-index (object)
  "Parse index JSON OBJECT into a `scip-index'."
  (let* ((metadata (alist-get 'metadata object))
         (tool-info (alist-get 'tool_info metadata))
         (documents (make-hash-table :test #'equal)))
    (dolist (doc (alist-get 'documents object))
      (let ((document (scip-rust--parse-document doc)))
        (puthash (scip-document-relative-path document) document documents)))
    (make-scip-index
     :metadata (list :project-root (scip-rust--project-root-path
                                    (alist-get 'project_root metadata))
                     :tool-name (alist-get 'name tool-info)
                     :tool-version (alist-get 'version tool-info)
                     :text-document-encoding (alist-get 'text_document_encoding metadata))
     :documents documents)))

(defun scip-rust-parse-index-file (json-file)
  "Parse the SCIP JSON index at JSON-FILE and return a `scip-index'."
  (with-temp-buffer
    (insert-file-contents json-file)
    (goto-char (point-min))
    (scip-rust--parse-index
     (json-parse-buffer :object-type 'alist :array-type 'list
                        :null-object nil :false-object nil))))

(defvar scip-rust--indices (make-hash-table :test #'equal)
  "Hash table mapping workspace roots to loaded `scip-index' objects.")

;;;###autoload
(defun scip-rust-load-index (&optional directory)
  "Load the SCIP index for the workspace containing DIRECTORY.
DIRECTORY defaults to `default-directory'.  The index must have been
generated with `scip-rust-generate-index'.  The parsed index is cached
in `scip-rust--indices' and also returned."
  (interactive)
  (let* ((root (or directory (scip-rust--workspace-root)
                   (user-error "No Cargo.toml found for %s" default-directory)))
         (root (file-name-as-directory (expand-file-name root)))
         (json-file (scip-rust--index-file root t)))
    (unless (file-readable-p json-file)
      (user-error "No SCIP index at %s; run `scip-rust-generate-index' first" json-file))
    (let ((index (scip-rust-parse-index-file json-file)))
      (puthash root index scip-rust--indices)
      (message "scip-rust: loaded %s (%d documents)"
               json-file (hash-table-count (scip-index-documents index)))
      index)))

(provide 'scip-rust-index)
;;; scip-rust-index.el ends here
