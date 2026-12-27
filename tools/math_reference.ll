; Pointer ABI for the host oracle, including x86 builds without AVX.
declare <4 x double> @lml_exp4(<4 x double>) nounwind memory(none)
declare <4 x double> @lml_log4(<4 x double>) nounwind memory(none)

define void @check_math4(ptr captures(none) %src, ptr captures(none) %exp, ptr captures(none) %log) nounwind memory(argmem: readwrite) {
entry:
  %x = load <4 x double>, ptr %src, align 8
  %e = call <4 x double> @lml_exp4(<4 x double> %x)
  %l = call <4 x double> @lml_log4(<4 x double> %x)
  store <4 x double> %e, ptr %exp, align 8
  store <4 x double> %l, ptr %log, align 8
  ret void
}
