# lml/collections

Use an eight-byte aligned, zero-initialized `{ ptr, i32, i32 }` header (data, length and capacity in elements) on the supported 64-bit targets. Do not copy owning headers. Use a fixed positive byte stride including padding with `lml_vec_*`; element alignment must be compatible with the allocator. Reserve takes **additional** elements. Push and insert return an uninitialized slot for immediate initialization, or null. Do not keep element addresses across growth. Remove and clear do not run destructors. Release owned element resources before dropping or erasing them.

For owned C strings use `lml_str_list_*`, `lml_pair_list_*` or `lml_str_i32_map_*` instead. Lists store pointers or `{ptr,ptr}` in insertion order. Maps store `{ptr,i32}` in bytewise key order. Null strings are copied as empty strings. Copies require distinct, unowned destination headers. On allocation failure push/set/add return zero without losing previous entries, and copy returns zero with an empty destination. Check the return value before reading a newly inserted element. Free with the matching typed free, not raw vector free.

`lml_str_list_get(list, index)` returns a borrowed string or null outside the list. The string stays valid until the entry is removed or freed. `lml_str_list_index_of(list, key, icase)` returns the first index or -1. `lml_str_list_push_unique(list, key, icase)` returns 1 for a new copy or an existing match, preserving order and the original spelling. Nonzero `icase` folds ASCII only. Null keys compare as empty strings.

Use `lml_str_list_truncate(list, keep)` to release the suffix of a list and retain its backing storage. Negative counts and counts at or above the current length leave it unchanged. `lml_str_list_clear` releases storage.

[Contracts and signatures](../docs/api/collections.md)
