; Portable checks for bounded text, owned lists and decimal persistence.
%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlStrList = type { ptr, i32, i32 }

declare void @lml_test_record(ptr, i32)
declare i32 @lml_slice_eq(ptr, i32, ptr, i32, i32)
declare i32 @lml_slice_eq_cstr(ptr, i32, ptr, i32)
declare i32 @lml_slice_starts_with(ptr, i32, ptr, i32, i32)
declare i32 @lml_slice_starts_with_cstr(ptr, i32, ptr, i32)
declare i32 @lml_slice_index_byte(ptr, i32, i8)
declare i32 @lml_utf8_validate(ptr, i32, ptr)
declare void @lml_str_list_init(ptr)
declare i32 @lml_str_list_push_unique(ptr, ptr, i32)
declare i32 @lml_str_list_index_of(ptr, ptr, i32)
declare ptr @lml_str_list_get(ptr, i32)
declare void @lml_str_list_truncate(ptr, i32)
declare void @lml_str_list_free(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_clear(ptr)
declare void @lml_buf_free(ptr)
declare i1 @lml_buf_eq_cstr(ptr, ptr)
declare i32 @lml_fmt_f64_roundtrip(ptr, double)
declare i32 @lml_json_write_f64_roundtrip(ptr, double)
declare i32 @lml_json_write_kv_f64_roundtrip(ptr, ptr, double, i32)
declare i32 @lml_json_slice_parse_f64(ptr, i32, ptr)

@name_bytes = private constant [11 x i8] c"core/bytes\00"
@name_utf8 = private constant [17 x i8] c"core/strict_utf8\00"
@name_list = private constant [21 x i8] c"collections/truncate\00"
@name_numbers = private constant [19 x i8] c"json/f64_roundtrip\00"
@mixed = private constant [5 x i8] c"aB\00c\00"
@lower = private constant [5 x i8] c"ab\00C\00"
@valid = private constant [11 x i8] c"\00\ED\95\9C\EF\BF\BD\F4\8F\BF\BF"
@invalid = private constant [10 x i8] c"\C0\AF\ED\A0\80\F4\90\80\80\FF"
@field = private constant [8 x i8] c"\22aB\22:-0\00"

define internal void @test_bytes() nounwind {
entry:
  %eq = call i32 @lml_slice_eq(ptr @mixed, i32 4, ptr @lower, i32 4, i32 1)
  %exact = call i32 @lml_slice_eq(ptr @mixed, i32 4, ptr @lower, i32 4, i32 0)
  %nul = call i32 @lml_slice_eq_cstr(ptr @mixed, i32 4, ptr @mixed, i32 0)
  %literal = call i32 @lml_slice_eq_cstr(ptr @lower, i32 2, ptr @mixed, i32 1)
  %too_long = call i32 @lml_slice_starts_with(ptr @mixed, i32 1, ptr @mixed, i32 2, i32 0)
  %prefix = call i32 @lml_slice_starts_with_cstr(ptr @mixed, i32 4, ptr @lower, i32 1)
  %empty = call i32 @lml_slice_eq(ptr null, i32 0, ptr null, i32 0, i32 0)
  %negative = call i32 @lml_slice_eq(ptr @mixed, i32 -1, ptr @mixed, i32 -1, i32 0)
  %pos = call i32 @lml_slice_index_byte(ptr @mixed, i32 4, i8 0)
  %miss = call i32 @lml_slice_index_byte(ptr @mixed, i32 2, i8 0)
  %a = and i32 %eq, %literal
  %b = and i32 %prefix, %empty
  %c = and i32 %a, %b
  %x = or i32 %exact, %nul
  %y = or i32 %too_long, %negative
  %z = or i32 %x, %y
  %ok = icmp eq i32 %z, 0
  %p = icmp eq i32 %pos, 2
  %m = icmp eq i32 %miss, -1
  %pm = and i1 %p, %m
  %ready = and i1 %ok, %pm
  %pass = select i1 %ready, i32 %c, i32 0
  call void @lml_test_record(ptr @name_bytes, i32 %pass)
  ret void
}

define internal void @test_strict_utf8() nounwind {
entry:
  %offset = alloca i32, align 4
  %ok = call i32 @lml_utf8_validate(ptr @valid, i32 11, ptr %offset)
  %before = load i32, ptr %offset, align 4
  %truncated = call i32 @lml_utf8_validate(ptr @valid, i32 10, ptr %offset)
  %bad = load i32, ptr %offset, align 4
  %overlong = call i32 @lml_utf8_validate(ptr @invalid, i32 2, ptr null)
  %s = getelementptr i8, ptr @invalid, i32 2
  %surrogate = call i32 @lml_utf8_validate(ptr %s, i32 3, ptr null)
  %t = getelementptr i8, ptr @invalid, i32 5
  %too_big = call i32 @lml_utf8_validate(ptr %t, i32 4, ptr null)
  %null = call i32 @lml_utf8_validate(ptr null, i32 1, ptr null)
  %empty = call i32 @lml_utf8_validate(ptr null, i32 0, ptr null)
  %a = or i32 %overlong, %surrogate
  %b = or i32 %too_big, %truncated
  %c = or i32 %a, %b
  %d = or i32 %c, %null
  %reject = icmp eq i32 %d, 0
  %valid_off = icmp eq i32 %before, -1
  %bad_off = icmp eq i32 %bad, 7
  %positions = and i1 %valid_off, %bad_off
  %check = and i1 %reject, %positions
  %accepted = and i32 %ok, %empty
  %pass = select i1 %check, i32 %accepted, i32 0
  call void @lml_test_record(ptr @name_utf8, i32 %pass)
  ret void
}

define internal void @test_list_ops() nounwind {
entry:
  %list = alloca %struct.LmlStrList, align 8
  call void @lml_str_list_init(ptr %list)
  %a = call i32 @lml_str_list_push_unique(ptr %list, ptr @mixed, i32 1)
  %b = call i32 @lml_str_list_push_unique(ptr %list, ptr @lower, i32 1)
  %c = call i32 @lml_str_list_push_unique(ptr %list, ptr @lower, i32 0)
  %d = call i32 @lml_str_list_push_unique(ptr %list, ptr null, i32 1)
  %ab = and i32 %a, %b
  %cd = and i32 %c, %d
  %all = and i32 %ab, %cd
  %ready = icmp ne i32 %all, 0
  br i1 %ready, label %check, label %done
check:
  %cp = getelementptr %struct.LmlStrList, ptr %list, i32 0, i32 2
  %cap = load i32, ptr %cp
  call void @lml_str_list_truncate(ptr %list, i32 -1)
  call void @lml_str_list_truncate(ptr %list, i32 100)
  %idx = call i32 @lml_str_list_index_of(ptr %list, ptr @lower, i32 0)
  %blank = call i32 @lml_str_list_index_of(ptr %list, ptr null, i32 1)
  %first = call ptr @lml_str_list_get(ptr %list, i32 0)
  call void @lml_str_list_truncate(ptr %list, i32 1)
  %after = load i32, ptr %cp
  %missing = call ptr @lml_str_list_get(ptr %list, i32 1)
  %bad = call ptr @lml_str_list_get(ptr %list, i32 -1)
  %still = call i32 @lml_str_eq(ptr %first, ptr @mixed)
  %i = icmp eq i32 %idx, 1
  %j = icmp eq i32 %blank, 2
  %x = icmp eq ptr %missing, null
  %y = icmp eq ptr %bad, null
  %equal = icmp eq i32 %cap, %after
  %ij = and i1 %i, %j
  %xy = and i1 %x, %y
  %both = and i1 %ij, %xy
  %ok = and i1 %both, %equal
  %result = select i1 %ok, i32 %still, i32 0
  br label %done
done:
  %pass = phi i32 [ 0, %entry ], [ %result, %check ]
  call void @lml_str_list_free(ptr %list)
  call void @lml_test_record(ptr @name_list, i32 %pass)
  ret void
}

; Signed zeros, subnormal/normal boundary, adjacent values around one, pi,
; 2^53 - 1, and the largest magnitudes must survive decimal serialization.
@cases = private constant [11 x i64] [
  i64 0, i64 -9223372036854775808, i64 1, i64 4503599627370495,
  i64 4503599627370496, i64 4607182418800017407, i64 4607182418800017409,
  i64 4614256656552045848, i64 4845873199050653695,
  i64 9218868437227405311, i64 -4503599627370497
]

define internal void @test_decimal_roundtrip() nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %out = alloca double, align 8
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  call void @lml_buf_init(ptr %buf)
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %advance ]
  call void @lml_buf_clear(ptr %buf)
  %p = getelementptr i64, ptr @cases, i32 %i
  %bits = load i64, ptr %p, align 8
  %x = bitcast i64 %bits to double
  %write = call i32 @lml_json_write_f64_roundtrip(ptr %buf, double %x)
  %written = icmp ne i32 %write, 0
  br i1 %written, label %read, label %done
read:
  %data = load ptr, ptr %buf, align 8
  %len = load i32, ptr %lp
  %parse = call i32 @lml_json_slice_parse_f64(ptr %data, i32 %len, ptr %out)
  %parsed = icmp ne i32 %parse, 0
  %got = load i64, ptr %out, align 8
  %same = icmp eq i64 %bits, %got
  %valid = and i1 %parsed, %same
  br i1 %valid, label %advance, label %done
advance:
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, 11
  br i1 %more, label %loop, label %object
object:
  call void @lml_buf_clear(ptr %buf)
  %field = call i32 @lml_json_write_kv_f64_roundtrip(ptr %buf, ptr @mixed, double -0.0, i32 1)
  %inf = bitcast i64 9218868437227405312 to double
  %nan = bitcast i64 9221120237041090560 to double
  %bad1 = call i32 @lml_json_write_kv_f64_roundtrip(ptr %buf, ptr @lower, double %inf, i32 0)
  %bad2 = call i32 @lml_fmt_f64_roundtrip(ptr %buf, double %nan)
  %either = or i32 %bad1, %bad2
  %neither = icmp eq i32 %either, 0
  %kept = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @field)
  %ok = and i1 %kept, %neither
  %result = select i1 %ok, i32 %field, i32 0
  br label %done
done:
  %pass = phi i32 [ 0, %loop ], [ 0, %read ], [ %result, %object ]
  call void @lml_buf_free(ptr %buf)
  call void @lml_test_record(ptr @name_numbers, i32 %pass)
  ret void
}

define dso_local void @test_values() nounwind {
entry:
  call void @test_bytes()
  call void @test_strict_utf8()
  call void @test_list_ops()
  call void @test_decimal_roundtrip()
  ret void
}
