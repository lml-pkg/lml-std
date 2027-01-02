
declare ptr @lml_buf_as_cstr(ptr captures(none) %buf) nounwind memory(read)
declare void @lml_buf_clear(ptr captures(none) %buf) nounwind
declare i1 @lml_buf_eq_cstr(ptr captures(none) %buf, ptr captures(address_is_null) %lit) nounwind memory(read)
declare void @lml_buf_free(ptr captures(none) %buf) nounwind
declare i32 @lml_buf_push_cstr(ptr captures(none) %buf, ptr captures(address) %s) nounwind
declare i32 @lml_buf_push_u8(ptr captures(none) %buf, i8 %b) nounwind
declare ptr @lml_buf_take_cstr(ptr captures(none) %buf) nounwind
declare void @lml_free(ptr %p) nounwind
declare void @lml_json_advance_byte(ptr captures(none) %jc) nounwind memory(argmem: readwrite)
declare void @lml_json_init(ptr captures(none) %jc, ptr %data, i32 %len) nounwind memory(argmem: write)
declare i32 @lml_json_obj_scan_keys(ptr %json, i32 %jlen, ptr %slices, ptr %keys, i32 %nkeys) nounwind
declare i32 @lml_json_parse_f64(ptr %jc, ptr %out) nounwind
declare i32 @lml_json_parse_string_clear(ptr captures(none) %jc, ptr captures(address_is_null) %buf) nounwind
declare i32 @lml_json_parse_u64(ptr %jc, ptr %out) nounwind
declare i32 @lml_json_peek_ws(ptr captures(none) %jc) nounwind
declare i32 @lml_json_write_bool(ptr %buf, i32 %v) nounwind
declare i32 @lml_json_write_f64(ptr %buf, double %v) nounwind
declare i32 @lml_json_write_i32(ptr %buf, i32 %v) nounwind
declare i32 @lml_json_write_i64(ptr %buf, i64 %v) nounwind
declare i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first) nounwind
declare i32 @lml_json_write_kv_bool(ptr %buf, ptr %key, i32 %v, i32 %first) nounwind
declare i32 @lml_json_write_kv_f64(ptr %buf, ptr %key, double %v, i32 %first) nounwind
declare i32 @lml_json_write_kv_i32(ptr %buf, ptr %key, i32 %v, i32 %first) nounwind
declare i32 @lml_json_write_kv_i64(ptr %buf, ptr %key, i64 %v, i32 %first) nounwind
declare i32 @lml_json_write_kv_string(ptr %buf, ptr %key, ptr %v, i32 %first) nounwind
declare i32 @lml_json_write_kv_u64(ptr %buf, ptr %key, i64 %v, i32 %first) nounwind
declare i32 @lml_json_write_string(ptr %buf, ptr %v) nounwind
declare i32 @lml_json_write_u64(ptr %buf, i64 %v) nounwind
declare void @lml_pair_list_free(ptr captures(none) %pl) nounwind
declare void @lml_pair_list_init(ptr captures(none) %pl) nounwind memory(argmem: write)
declare i32 @lml_pair_list_push_dup(ptr captures(none) %pl, ptr %a, ptr %b) nounwind
declare ptr @lml_str_dup_or_empty(ptr %s) nounwind
declare ptr @lml_str_dup_slice(ptr %s, i32 %len) nounwind
declare i32 @lml_str_eq(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind
declare i32 @lml_str_eq_or_empty(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind memory(read)
declare void @lml_str_free_slot(ptr captures(none) %slot) nounwind
declare i32 @lml_str_i32_map_add(ptr captures(none) %m, ptr %key, i32 %delta) nounwind
declare i32 @lml_str_i32_map_copy(ptr captures(none) %dst, ptr captures(none) %src) nounwind
declare i32 @lml_str_i32_map_find(ptr captures(none) %m, ptr captures(address_is_null) %key) nounwind memory(read)
declare void @lml_str_i32_map_free(ptr captures(none) %m) nounwind
declare i32 @lml_str_i32_map_get(ptr captures(none) %m, ptr captures(address_is_null) %key) nounwind memory(read)
declare void @lml_str_i32_map_init(ptr captures(none) %m) nounwind memory(argmem: write)
declare void @lml_str_i32_map_remove(ptr captures(none) %m, ptr captures(address_is_null) %key) nounwind
declare i32 @lml_str_i32_map_set(ptr captures(none) %m, ptr %key, i32 %val) nounwind
declare i32 @lml_str_is_empty(ptr captures(address_is_null) %s) nounwind memory(read)
declare void @lml_str_list_clear(ptr captures(none) %list) nounwind
declare i32 @lml_str_list_contains(ptr captures(none) %list, ptr captures(address_is_null) %s) nounwind memory(read)
declare i32 @lml_str_list_copy(ptr captures(none) %dst, ptr captures(none) %src) nounwind
declare void @lml_str_list_free(ptr captures(none) %list) nounwind
declare void @lml_str_list_init(ptr captures(none) %list) nounwind memory(argmem: write)
declare i32 @lml_str_list_push_dup(ptr captures(none) %list, ptr %s) nounwind
declare void @lml_str_list_remove_at(ptr captures(none) %list, i32 %idx) nounwind
declare ptr @lml_str_or_empty(ptr %s) nounwind memory(none)
declare i32 @lml_str_set(ptr captures(none) %slot, ptr %val) nounwind
declare void @lml_test_record(ptr %name, i32 %ok) nounwind
declare i32 @lml_utf8_char_count(ptr captures(address_is_null) %s) nounwind memory(read)
declare void @lml_vec_clear(ptr captures(none) %v) nounwind memory(argmem: write)
declare void @lml_vec_free(ptr captures(none) %v) nounwind
declare ptr @lml_vec_insert(ptr captures(none) %v, i32 %stride, i32 %idx) nounwind
declare ptr @lml_vec_push(ptr captures(none) %v, i32 %stride) nounwind
declare i32 @lml_vec_remove(ptr captures(none) %v, i32 %stride, i32 %idx) nounwind
declare i32 @lml_vec_reserve(ptr captures(none) %v, i32 %stride, i32 %additional) nounwind

@letters = private unnamed_addr constant [3 x i8] c"ab\00"
@letter = private unnamed_addr constant [2 x i8] c"a\00"
@b = private unnamed_addr constant [2 x i8] c"b\00"
@projection = private unnamed_addr constant [31 x i8] c"{\22a\22:1,\22a\5Cu0000b\22:2,\22b\22:false}\00"
@dupe = private unnamed_addr constant [14 x i8] c"{\22a\22:1,\22a\22:3}\00"
@malformed = private unnamed_addr constant [9 x i8] c"{\22a\22:1,}\00"
@num = private unnamed_addr constant [8 x i8] c" 32,0.5\00"
@expected = private unnamed_addr constant [49 x i8] c"{\22a\22:\22ab\22,\22b\22:true,\22c\22:-7,\22d\22:-9,\22e\22:10,\22f\22:1.5}\00"
@c = private unnamed_addr constant [2 x i8] c"c\00"
@d = private unnamed_addr constant [2 x i8] c"d\00"
@e = private unnamed_addr constant [2 x i8] c"e\00"
@f = private unnamed_addr constant [2 x i8] c"f\00"
@vecname = private unnamed_addr constant [39 x i8] c"vector insertion and overflow rollback\00"
@strname = private unnamed_addr constant [33 x i8] c"owned strings and borrowed bytes\00"
@mapname = private unnamed_addr constant [31 x i8] c"ordered strings and map copies\00"
@scanname = private unnamed_addr constant [26 x i8] c"exact JSON key projection\00"
@writename = private unnamed_addr constant [40 x i8] c"checked JSON writers and cursor numbers\00"

@keys = private constant [2 x ptr] [ptr @letter, ptr @b]

@copy_name = private constant [21 x i8] c"map/owned_order_copy\00"
@map_order = private constant [22 x i8] c"map/sorted_boundaries\00"
@json_edge = private constant [19 x i8] c"json/finite_limits\00"
@json_fast_rej = private constant [27 x i8] c"json/number_fast_reject_ws\00"
@j_obj = private unnamed_addr constant [10 x i8] c" {\22a\22:1}\00\00"
@j_arr = private unnamed_addr constant [7 x i8] c" [1,2]\00"
@j_str = private unnamed_addr constant [5 x i8] c" \22x\22\00"
@j_neg = private unnamed_addr constant [6 x i8] c" -0.5\00"
@j_ws = private unnamed_addr constant [4 x i8] c"   \00"

define dso_local void @test_collections() nounwind {
entry:
  %v = alloca {ptr, i32, i32}, align 8
  %copy = alloca {ptr, i32, i32}, align 8
  %out = alloca [6 x i32], align 4
  %jc = alloca {ptr, i32, i32}, align 8
  %slot = alloca ptr, align 8
  %numval = alloca i64, align 8
  store {ptr, i32, i32} zeroinitializer, ptr %v
  %p = call ptr @lml_vec_push(ptr %v, i32 4)
  store i32 7, ptr %p
  %q = call ptr @lml_vec_insert(ptr %v, i32 4, i32 0)
  store i32 9, ptr %q
  %rm = call i32 @lml_vec_remove(ptr %v, i32 4, i32 0)
  %r = call i32 @lml_vec_reserve(ptr %v, i32 4, i32 2147483647)
  %arr = load ptr, ptr %v
  %val = load i32, ptr %arr
  %good = icmp eq i32 %val, 7
  %ov = icmp eq i32 %r, 0
  %vec = and i1 %good, %ov
  %vr = zext i1 %vec to i32
  call void @lml_test_record(ptr @vecname, i32 %vr)
  call void @lml_vec_clear(ptr %v)
  call void @lml_vec_free(ptr %v)

  %sl = call ptr @lml_str_dup_slice(ptr @letters, i32 1)
  store ptr %sl, ptr %slot
  %ss = call i32 @lml_str_set(ptr %slot, ptr %sl)
  %s = load ptr, ptr %slot
  %eq = call i32 @lml_str_eq_or_empty(ptr %s, ptr @letter)
  %nullstr = call ptr @lml_str_or_empty(ptr null)
  %owned = call ptr @lml_str_dup_or_empty(ptr %nullstr)
  %is = call i32 @lml_str_is_empty(ptr %owned)
  call void @lml_free(ptr %owned)
  call void @lml_str_free_slot(ptr %slot)
  call i32 @lml_buf_push_cstr(ptr %v, ptr @letters)
  %view = call ptr @lml_buf_as_cstr(ptr %v)
  %cnt = call i32 @lml_utf8_char_count(ptr %view)
  %two = icmp eq i32 %cnt, 2
  %twoi = zext i1 %two to i32
  %taken = call ptr @lml_buf_take_cstr(ptr %v)
  %match = call i32 @lml_str_eq(ptr %taken, ptr @letters)
  call void @lml_free(ptr %taken)
  %s1 = and i32 %is, %eq
  %s2 = and i32 %match, %twoi
  %s3 = and i32 %s1, %s2
  call void @lml_test_record(ptr @strname, i32 %s3)

  call void @lml_str_list_init(ptr %v)
  call i32 @lml_str_list_push_dup(ptr %v, ptr @b)
  call i32 @lml_str_list_push_dup(ptr %v, ptr @letter)
  call i32 @lml_str_list_push_dup(ptr %v, ptr @c)
  call i32 @lml_str_list_push_dup(ptr %v, ptr @d)
  call i32 @lml_str_list_push_dup(ptr %v, ptr @e)
  call i32 @lml_str_list_copy(ptr %copy, ptr %v)
  call void @lml_str_list_clear(ptr %v)
  %has = call i32 @lml_str_list_contains(ptr %copy, ptr @b)
  %has_e = call i32 @lml_str_list_contains(ptr %copy, ptr @e)
  call void @lml_str_list_remove_at(ptr %copy, i32 0)
  call void @lml_str_list_free(ptr %v)
  call void @lml_str_list_free(ptr %copy)
  %copy_emp = call i32 @lml_str_list_copy(ptr %copy, ptr %v)
  call void @lml_str_list_free(ptr %copy)
  call void @lml_pair_list_init(ptr %v)
  %pair = call i32 @lml_pair_list_push_dup(ptr %v, ptr @letter, ptr null)
  call void @lml_pair_list_free(ptr %v)
  call void @test_map_copy()
  call void @lml_str_i32_map_init(ptr %v)
  call i32 @lml_str_i32_map_set(ptr %v, ptr @b, i32 4)
  call i32 @lml_str_i32_map_add(ptr %v, ptr @letter, i32 3)
  %idx = call i32 @lml_str_i32_map_find(ptr %v, ptr @letter)
  call i32 @lml_str_i32_map_copy(ptr %copy, ptr %v)
  call void @lml_str_i32_map_remove(ptr %v, ptr @letter)
  %num = call i32 @lml_str_i32_map_get(ptr %copy, ptr @letter)
  %ia = icmp eq i32 %idx, 0
  %ib = icmp eq i32 %num, 3
  %both = and i1 %ia, %ib
  %m1 = zext i1 %both to i32
  %m2a = and i32 %has, %has_e
  %m2b = and i32 %m2a, %copy_emp
  %m2 = and i32 %m2b, %pair
  %m3 = and i32 %m1, %m2
  call void @lml_test_record(ptr @mapname, i32 %m3)
  call i32 @lml_str_i32_map_set(ptr %copy, ptr null, i32 5)
  call i32 @lml_str_i32_map_set(ptr %copy, ptr @letters, i32 2147483647)
  call i32 @lml_str_i32_map_add(ptr %copy, ptr @letters, i32 1)
  %first_map = call i32 @lml_str_i32_map_find(ptr %copy, ptr null)
  %middle_map = call i32 @lml_str_i32_map_find(ptr %copy, ptr @letters)
  %last_map = call i32 @lml_str_i32_map_find(ptr %copy, ptr @b)
  %wrapped = call i32 @lml_str_i32_map_get(ptr %copy, ptr @letters)
  call void @lml_str_i32_map_remove(ptr %copy, ptr @letters)
  %miss = call i32 @lml_str_i32_map_find(ptr %copy, ptr @letters)
  %ok0 = icmp eq i32 %first_map, 0
  %ok1 = icmp eq i32 %middle_map, 2
  %ok2 = icmp eq i32 %last_map, 3
  %ok3 = icmp eq i32 %wrapped, -2147483648
  %ok4 = icmp eq i32 %miss, -1
  %ok01 = and i1 %ok0, %ok1
  %ok23 = and i1 %ok2, %ok3
  %ok03 = and i1 %ok01, %ok23
  %ok04 = and i1 %ok03, %ok4
  %order = zext i1 %ok04 to i32
  call void @lml_test_record(ptr @map_order, i32 %order)
  call void @lml_str_i32_map_free(ptr %copy)
  call void @lml_str_i32_map_free(ptr %v)

  %ok = call i32 @lml_json_obj_scan_keys(ptr @projection, i32 30, ptr %out, ptr @keys, i32 2)
  %off = getelementptr i32, ptr %out, i64 1
  %first = load i32, ptr %off
  %lenp = getelementptr i32, ptr %out, i64 5
  %len = load i32, ptr %lenp
  %du = call i32 @lml_json_obj_scan_keys(ptr @dupe, i32 13, ptr %out, ptr @keys, i32 2)
  %last = load i32, ptr %off
  %bad = call i32 @lml_json_obj_scan_keys(ptr @malformed, i32 8, ptr %out, ptr @keys, i32 2)
  %oa = icmp eq i32 %first, 5
  %ob = icmp eq i32 %len, 5
  %oc = icmp eq i32 %last, 11
  %od = icmp eq i32 %bad, 0
  %oe = and i1 %oa, %ob
  %of = and i1 %oc, %od
  %og = and i1 %oe, %of
  %oh = zext i1 %og to i32
  %oi = and i32 %ok, %du
  %oj = and i32 %oh, %oi
  call void @lml_test_record(ptr @scanname, i32 %oj)

  call void @lml_json_init(ptr %jc, ptr @num, i32 7)
  %peek = call i32 @lml_json_peek_ws(ptr %jc)
  %parsed = call i32 @lml_json_parse_u64(ptr %jc, ptr %numval)
  call void @lml_json_advance_byte(ptr %jc)
  %fp = call i32 @lml_json_parse_f64(ptr %jc, ptr %numval)
  %dbl = load double, ptr %numval
  %half = fcmp oeq double %dbl, 0.5
  call void @lml_json_init(ptr %jc, ptr @expected, i32 48)
  call void @lml_json_advance_byte(ptr %jc)
  %read = call i32 @lml_json_parse_string_clear(ptr %jc, ptr %v)
  call i32 @lml_json_write_key(ptr %v, ptr @b, i32 1)
  call i32 @lml_json_write_string(ptr %v, ptr @b)
  call i32 @lml_json_write_bool(ptr %v, i32 0)
  call i32 @lml_json_write_i32(ptr %v, i32 0)
  call i32 @lml_json_write_i64(ptr %v, i64 0)
  call i32 @lml_json_write_u64(ptr %v, i64 0)
  %nf = call i32 @lml_json_write_f64(ptr %v, double f0x7FF0000000000000)
  call void @lml_buf_clear(ptr %v)
  call i32 @lml_buf_push_u8(ptr %v, i8 123)
  call i32 @lml_json_write_kv_string(ptr %v, ptr @letter, ptr @letters, i32 1)
  call i32 @lml_json_write_kv_bool(ptr %v, ptr @b, i32 1, i32 0)
  call i32 @lml_json_write_kv_i32(ptr %v, ptr @c, i32 -7, i32 0)
  call i32 @lml_json_write_kv_i64(ptr %v, ptr @d, i64 -9, i32 0)
  call i32 @lml_json_write_kv_u64(ptr %v, ptr @e, i64 10, i32 0)
  call i32 @lml_json_write_kv_f64(ptr %v, ptr @f, double 1.5, i32 0)
  call i32 @lml_buf_push_u8(ptr %v, i8 125)
  %same = call i1 @lml_buf_eq_cstr(ptr %v, ptr @expected)
  %reject = icmp eq i32 %nf, 0
  %w = and i1 %same, %reject
  %x = and i1 %w, %half
  %y = zext i1 %x to i32
  %z = and i32 %y, %parsed
  call void @lml_test_record(ptr @writename, i32 %z)
  %pos = call i32 @json_limit(ptr %v, double f0x7FEFFFFFFFFFFFFF, double 1.79769313486231e308)
  %neg = call i32 @json_limit(ptr %v, double f0xFFEFFFFFFFFFFFFF, double -1.79769313486231e308)
  %limits = and i32 %pos, %neg
  call void @lml_test_record(ptr @json_edge, i32 %limits)
  call void @test_json_fast_reject()
  call void @lml_buf_free(ptr %v)
  ret void
}

define internal void @test_json_fast_reject() nounwind {
entry:
  %jc = alloca { ptr, i32, i32 }, align 8
  %out = alloca i64, align 8
  %posp = getelementptr { ptr, i32, i32 }, ptr %jc, i64 0, i32 2
  ; Reject object/array/string/empty without advancing cursor past initial pos 0.
  call void @lml_json_init(ptr %jc, ptr @j_obj, i32 8)
  %f_obj = call i32 @lml_json_parse_f64(ptr %jc, ptr %out)
  %p_obj = load i32, ptr %posp, align 4
  %u_obj = call i32 @lml_json_parse_u64(ptr %jc, ptr %out)
  %p_obj2 = load i32, ptr %posp, align 4

  call void @lml_json_init(ptr %jc, ptr @j_arr, i32 6)
  %f_arr = call i32 @lml_json_parse_f64(ptr %jc, ptr %out)
  %p_arr = load i32, ptr %posp, align 4

  call void @lml_json_init(ptr %jc, ptr @j_str, i32 4)
  %u_str = call i32 @lml_json_parse_u64(ptr %jc, ptr %out)
  %p_str = load i32, ptr %posp, align 4
  ; Null buffer skips string cleanly via captures(address_is_null).
  %skip_null = call i32 @lml_json_parse_string_clear(ptr %jc, ptr null)
  %p_after_s = load i32, ptr %posp, align 4

  call void @lml_json_init(ptr %jc, ptr @j_neg, i32 5)
  %u_neg = call i32 @lml_json_parse_u64(ptr %jc, ptr %out)
  %p_neg = load i32, ptr %posp, align 4
  %f_neg = call i32 @lml_json_parse_f64(ptr %jc, ptr %out)
  %dv = load double, ptr %out, align 8
  %dv_ok = fcmp oeq double %dv, -0.5

  call void @lml_json_init(ptr %jc, ptr @j_ws, i32 3)
  %f_ws = call i32 @lml_json_parse_f64(ptr %jc, ptr %out)
  %p_ws = load i32, ptr %posp, align 4

  %r0 = or i32 %f_obj, %u_obj
  %r1 = or i32 %f_arr, %u_str
  %r2 = or i32 %u_neg, %f_ws
  %r3 = or i32 %r0, %r1
  %r4 = or i32 %r3, %r2
  %all_rej = icmp eq i32 %r4, 0

  %pr0 = or i32 %p_obj, %p_obj2
  %pr1 = or i32 %p_arr, %p_str
  %pr2 = or i32 %p_neg, %p_ws
  %pr3 = or i32 %pr0, %pr1
  %pr4 = or i32 %pr3, %pr2
  %all_pos0 = icmp eq i32 %pr4, 0

  %sk_ok = icmp eq i32 %skip_null, 1
  %sk_pos = icmp eq i32 %p_after_s, 4
  %fn_ok = icmp eq i32 %f_neg, 1
  %a0 = and i1 %all_rej, %all_pos0
  %a1 = and i1 %sk_ok, %sk_pos
  %a2 = and i1 %fn_ok, %dv_ok
  %b0 = and i1 %a0, %a1
  %all = and i1 %b0, %a2
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @json_fast_rej, i32 %res)
  ret void
}

define internal i32 @json_limit(ptr %buf, double %v, double %want) nounwind {
entry:
  %jc = alloca { ptr, i32, i32 }, align 8
  %out = alloca double, align 8
  store double 0.0, ptr %out, align 8
  call void @lml_buf_clear(ptr %buf)
  %w = call i32 @lml_json_write_f64(ptr %buf, double %v)
  %data = load ptr, ptr %buf, align 8
  %lp = getelementptr { ptr, i32, i32 }, ptr %buf, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  call void @lml_json_init(ptr %jc, ptr %data, i32 %len)
  %r = call i32 @lml_json_parse_f64(ptr %jc, ptr %out)
  %value = load double, ptr %out, align 8
  %equal = fcmp oeq double %value, %want
  %match = zext i1 %equal to i32
  %both = and i32 %w, %r
  %ok = and i32 %match, %both
  ret i32 %ok
}

; Cover an empty source and more entries than the initial vector capacity.
; Look up the copied keys only after releasing the original allocation.
define internal void @test_map_copy() nounwind {
entry:
  %src = alloca { ptr, i32, i32 }, align 8
  %dst = alloca { ptr, i32, i32 }, align 8
  call void @lml_str_i32_map_init(ptr %src)
  %empty = call i32 @lml_str_i32_map_copy(ptr %dst, ptr %src)
  %missing = call i32 @lml_str_i32_map_find(ptr %dst, ptr null)
  call void @lml_str_i32_map_free(ptr %dst)
  call i32 @lml_str_i32_map_set(ptr %src, ptr @letters, i32 -99)
  call i32 @lml_str_i32_map_set(ptr %src, ptr @b, i32 3)
  call i32 @lml_str_i32_map_set(ptr %src, ptr @letter, i32 2)
  call i32 @lml_str_i32_map_set(ptr %src, ptr @num, i32 1)
  call i32 @lml_str_i32_map_set(ptr %src, ptr null, i32 17)
  %copied = call i32 @lml_str_i32_map_copy(ptr %dst, ptr %src)
  call void @lml_str_i32_map_free(ptr %src)
  %first = call i32 @lml_str_i32_map_get(ptr %dst, ptr null)
  %mid = call i32 @lml_str_i32_map_find(ptr %dst, ptr @letter)
  %prefix = call i32 @lml_str_i32_map_get(ptr %dst, ptr @letters)
  %last = call i32 @lml_str_i32_map_find(ptr %dst, ptr @b)
  call void @lml_str_i32_map_free(ptr %dst)
  %a = icmp eq i32 %missing, -1
  %b = icmp eq i32 %first, 17
  %c = icmp eq i32 %mid, 2
  %d = icmp eq i32 %prefix, -99
  %e = icmp eq i32 %last, 4
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %abcd = and i1 %ab, %cd
  %all = and i1 %abcd, %e
  %checked = zext i1 %all to i32
  %success = and i32 %empty, %copied
  %rc = and i32 %success, %checked
  call void @lml_test_record(ptr @copy_name, i32 %rc)
  ret void
}
