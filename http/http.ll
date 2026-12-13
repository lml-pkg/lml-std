; lml/http -- Thread-safe WinHTTP client.
; Lazy lock-free atomic session creation (automatic proxy -> default proxy fallback)
; and generic HTTP/HTTPS request helper writing responses into LmlByteBuf.

%struct.LmlByteBuf = type { ptr, i32, i32 }
; Thread-safe WinHTTP session container (0: HINTERNET handle, atomically accessed)
%struct.LmlHttpSession = type { ptr }

; lml/core imports
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)

; Win32 imports
declare dllimport i32 @GetLastError()
declare dllimport ptr @WinHttpOpen(ptr, i32, ptr, ptr, i32)
declare dllimport i32 @WinHttpSetTimeouts(ptr, i32, i32, i32, i32)
declare dllimport ptr @WinHttpConnect(ptr, ptr, i16 zeroext, i32)
declare dllimport ptr @WinHttpOpenRequest(ptr, ptr, ptr, ptr, ptr, ptr, i32)
declare dllimport i32 @WinHttpAddRequestHeaders(ptr, ptr, i32, i32)
declare dllimport i32 @WinHttpSendRequest(ptr, ptr, i32, ptr, i32, i32, i64)
declare dllimport i32 @WinHttpReceiveResponse(ptr, ptr)
declare dllimport i32 @WinHttpQueryHeaders(ptr, i32, ptr, ptr, ptr, ptr)
declare dllimport i32 @WinHttpQueryDataAvailable(ptr, ptr)
declare dllimport i32 @WinHttpReadData(ptr, ptr, i32, ptr)
declare dllimport i32 @WinHttpCloseHandle(ptr)

; Default User-Agent: "lml-http/0.1"
@w_lml_default_ua = private unnamed_addr constant [13 x i16] [i16 108, i16 109, i16 108, i16 45, i16 104, i16 116, i16 116, i16 112, i16 47, i16 48, i16 46, i16 49, i16 0], align 2

define dso_local void @lml_http_session_init(ptr %sess) minsize optsize nounwind {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  store ptr null, ptr %hp, align 8
  ret void
}

define dso_local ptr @lml_http_session_get(ptr %sess, ptr %user_agent_w) minsize optsize nounwind {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  %s0 = load atomic ptr, ptr %hp acquire, align 8
  %has = icmp ne ptr %s0, null
  br i1 %has, label %ret_s, label %open_auto
open_auto:
  %ua_null = icmp eq ptr %user_agent_w, null
  %ua = select i1 %ua_null, ptr @w_lml_default_ua, ptr %user_agent_w
  ; WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY = 4
  %s1 = call ptr @WinHttpOpen(ptr %ua, i32 4, ptr null, ptr null, i32 0)
  %ok1 = icmp ne ptr %s1, null
  br i1 %ok1, label %setup, label %open_def
open_def:
  ; WINHTTP_ACCESS_TYPE_DEFAULT_PROXY = 0
  %s2 = call ptr @WinHttpOpen(ptr %ua, i32 0, ptr null, ptr null, i32 0)
  %ok2 = icmp ne ptr %s2, null
  br i1 %ok2, label %setup, label %ret_null
setup:
  %s = phi ptr [ %s1, %open_auto ], [ %s2, %open_def ]
  %to = call i32 @WinHttpSetTimeouts(ptr %s, i32 8000, i32 8000, i32 30000, i32 30000)
  %cas = cmpxchg ptr %hp, ptr null, ptr %s seq_cst seq_cst
  %prev = extractvalue { ptr, i1 } %cas, 0
  %won = extractvalue { ptr, i1 } %cas, 1
  br i1 %won, label %ret_new, label %lost_race
ret_new:
  ret ptr %s
lost_race:
  %cl = call i32 @WinHttpCloseHandle(ptr %s)
  ret ptr %prev
ret_s:
  ret ptr %s0
ret_null:
  ret ptr null
}

define dso_local void @lml_http_session_close(ptr %sess) minsize optsize nounwind {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  %old = atomicrmw xchg ptr %hp, ptr null seq_cst, align 8
  %has = icmp ne ptr %old, null
  br i1 %has, label %do_close, label %done
do_close:
  %r = call i32 @WinHttpCloseHandle(ptr %old)
  br label %done
done:
  ret void
}

; Performs an HTTP or HTTPS request.
; - sess: LmlHttpSession* (reused across calls)
; - user_agent_w: UTF-16 User-Agent (or null for default)
; - verb_w: UTF-16 HTTP verb ("GET", "POST", etc.)
; - host_w: UTF-16 host name
; - port: TCP port (e.g., 443 or 80)
; - secure: non-zero for HTTPS (WINHTTP_FLAG_SECURE)
; - path_w: UTF-16 request path + query (e.g., "/v2/translate")
; - headers_w: optional UTF-16 CRLF-separated request headers (or null)
; - req_body / req_len: optional request body bytes (null/0 if none)
; - recv_timeout_ms: receive timeout in ms (if <= 0, defaults to 30000)
; - out_body: LmlByteBuf* to append response bytes into
; - out_status: optional ptr to i32 HTTP status code
; - out_win_err: optional ptr to i32 Win32 error code on failure
; Returns 1 if an HTTP response was received, 0 on transport error.
define dso_local i32 @lml_http_request(ptr %sess, ptr %user_agent_w, ptr %verb_w, ptr %host_w, i16 %port, i32 %secure, ptr %path_w, ptr %headers_w, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr %out_status, ptr %out_win_err) minsize optsize nounwind {
entry:
  %st = alloca i32, align 4
  %st_sz = alloca i32, align 4
  %avail = alloca i32, align 4
  %read_n = alloca i32, align 4
  %chunk = alloca [4096 x i8], align 1
  %has_os = icmp ne ptr %out_status, null
  br i1 %has_os, label %z_st, label %chk_oe
z_st:
  store i32 0, ptr %out_status, align 4
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_win_err, null
  br i1 %has_oe, label %z_oe, label %get_sess
z_oe:
  store i32 0, ptr %out_win_err, align 4
  br label %get_sess
get_sess:
  %hs = call ptr @lml_http_session_get(ptr %sess, ptr %user_agent_w)
  %s_ok = icmp ne ptr %hs, null
  br i1 %s_ok, label %connect, label %fail_le
connect:
  %conn = call ptr @WinHttpConnect(ptr %hs, ptr %host_w, i16 zeroext %port, i32 0)
  %c_ok = icmp ne ptr %conn, null
  br i1 %c_ok, label %open_req, label %fail_le
open_req:
  %is_sec = icmp ne i32 %secure, 0
  ; WINHTTP_FLAG_SECURE = 0x00800000 (8388608)
  %flags = select i1 %is_sec, i32 8388608, i32 0
  %req = call ptr @WinHttpOpenRequest(ptr %conn, ptr %verb_w, ptr %path_w, ptr null, ptr null, ptr null, i32 %flags)
  %r_ok = icmp ne ptr %req, null
  br i1 %r_ok, label %set_to, label %fail_conn
set_to:
  %to_pos = icmp sgt i32 %recv_timeout_ms, 0
  %use_to = select i1 %to_pos, i32 %recv_timeout_ms, i32 30000
  %to_r = call i32 @WinHttpSetTimeouts(ptr %req, i32 8000, i32 8000, i32 15000, i32 %use_to)
  %has_hdr = icmp ne ptr %headers_w, null
  br i1 %has_hdr, label %chk_hdr_ch, label %send_req
chk_hdr_ch:
  %hc0 = load i16, ptr %headers_w, align 2
  %hdr_ne = icmp ne i16 %hc0, 0
  br i1 %hdr_ne, label %add_hdr, label %send_req
add_hdr:
  ; WINHTTP_ADDREQ_FLAG_ADD | WINHTTP_ADDREQ_FLAG_REPLACE = 0xA0000000 (-1610612736)
  %ah = call i32 @WinHttpAddRequestHeaders(ptr %req, ptr %headers_w, i32 -1, i32 -1610612736)
  %ah_ok = icmp ne i32 %ah, 0
  br i1 %ah_ok, label %send_req, label %fail_req
send_req:
  %sr = call i32 @WinHttpSendRequest(ptr %req, ptr null, i32 0, ptr %req_body, i32 %req_len, i32 %req_len, i64 0)
  %sr_ok = icmp ne i32 %sr, 0
  br i1 %sr_ok, label %recv_resp, label %fail_req
recv_resp:
  %rr = call i32 @WinHttpReceiveResponse(ptr %req, ptr null)
  %rr_ok = icmp ne i32 %rr, 0
  br i1 %rr_ok, label %query_st, label %fail_req
query_st:
  store i32 0, ptr %st, align 4
  store i32 4, ptr %st_sz, align 4
  ; WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER = 0x20000013 (536870931)
  %qh = call i32 @WinHttpQueryHeaders(ptr %req, i32 536870931, ptr null, ptr %st, ptr %st_sz, ptr null)
  %qh_ok = icmp ne i32 %qh, 0
  br i1 %qh_ok, label %read_loop, label %fail_req
read_loop:
  store i32 0, ptr %avail, align 4
  %qa = call i32 @WinHttpQueryDataAvailable(ptr %req, ptr %avail)
  %qa_ok = icmp ne i32 %qa, 0
  br i1 %qa_ok, label %chk_avail, label %fail_req
chk_avail:
  %av = load i32, ptr %avail, align 4
  %has_av = icmp ugt i32 %av, 0
  br i1 %has_av, label %do_read, label %done_ok
do_read:
  %av_gt = icmp ugt i32 %av, 4096
  %to_read = select i1 %av_gt, i32 4096, i32 %av
  store i32 0, ptr %read_n, align 4
  %rd = call i32 @WinHttpReadData(ptr %req, ptr %chunk, i32 %to_read, ptr %read_n)
  %rd_ok = icmp ne i32 %rd, 0
  br i1 %rd_ok, label %push_chunk, label %fail_req
push_chunk:
  %rn = load i32, ptr %read_n, align 4
  %has_rn = icmp ugt i32 %rn, 0
  br i1 %has_rn, label %append_b, label %done_ok
append_b:
  %pb = call i32 @lml_buf_push_bytes(ptr %out_body, ptr %chunk, i32 %rn)
  %pb_ok = icmp ne i32 %pb, 0
  br i1 %pb_ok, label %read_loop, label %fail_oom
done_ok:
  %stv = load i32, ptr %st, align 4
  br i1 %has_os, label %store_st, label %close_ok
store_st:
  store i32 %stv, ptr %out_status, align 4
  br label %close_ok
close_ok:
  %cr1 = call i32 @WinHttpCloseHandle(ptr %req)
  %cc1 = call i32 @WinHttpCloseHandle(ptr %conn)
  ret i32 1
fail_oom:
  br i1 %has_oe, label %st_oom, label %cl_fr
st_oom:
  store i32 8, ptr %out_win_err, align 4 ; ERROR_NOT_ENOUGH_MEMORY
  br label %cl_fr
fail_req:
  %le_r = call i32 @GetLastError()
  br i1 %has_oe, label %st_er, label %cl_fr
st_er:
  store i32 %le_r, ptr %out_win_err, align 4
  br label %cl_fr
cl_fr:
  %cr0 = call i32 @WinHttpCloseHandle(ptr %req)
  %cc0 = call i32 @WinHttpCloseHandle(ptr %conn)
  ret i32 0
fail_conn:
  %le_c = call i32 @GetLastError()
  br i1 %has_oe, label %st_ec, label %cl_fc
st_ec:
  store i32 %le_c, ptr %out_win_err, align 4
  br label %cl_fc
cl_fc:
  %cc2 = call i32 @WinHttpCloseHandle(ptr %conn)
  ret i32 0
fail_le:
  %le_s = call i32 @GetLastError()
  br i1 %has_oe, label %st_es, label %ret0
st_es:
  store i32 %le_s, ptr %out_win_err, align 4
  br label %ret0
ret0:
  ret i32 0
}
