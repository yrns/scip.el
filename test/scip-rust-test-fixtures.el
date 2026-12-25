;;; scip-rust-test-fixtures.el --- Embedded test fixtures -*- lexical-binding: t; -*-

;; Test fixture data for the scip.el ERT suites.  The JSON documents are
;; real `scip print --json' (v0.10.0) output for hand-crafted SCIP indexes;
;; the project root is a placeholder replaced at test setup time.

;;; Code:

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

(provide 'scip-rust-test-fixtures)
;;; scip-rust-test-fixtures.el ends here
