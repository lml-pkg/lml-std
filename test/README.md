# lml/test

Minimal console unit test harness for LLVM IR projects.

- **Spec**: `github:lml-pkg/lml-std@main#test`
- **Platforms**: Windows, Linux, macOS
- **Dependencies**: [`lml/core`](../core/README.md)

## Key APIs

- `@lml_test_reset` — reset pass/fail counters
- `@lml_test_record(ptr %name, i32 %ok)` — print `PASS`/`FAIL` and update counters
- `@lml_test_print(ptr %msg)` — write diagnostic text to stdout
- `@lml_test_passed_count` / `@lml_test_failed_count` — query current counts
- `@lml_test_finish` — print summary line and return `0` on pass or `1` if any test failed

Run `lml decls --dev` in your project to generate exact LLVM IR `declare` signatures.
