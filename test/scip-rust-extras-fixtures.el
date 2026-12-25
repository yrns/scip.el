;;; scip-rust-extras-fixtures.el --- Fixtures for scip-rust-extras tests -*- lexical-binding: t; -*-

;; Real `scip print --json' (v0.10.0) shaped index JSON for a workspace with
;; a trait and two impl blocks.  The project root placeholder is replaced at
;; test setup time.

;;; Code:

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

(provide 'scip-rust-extras-fixtures)
;;; scip-rust-extras-fixtures.el ends here
