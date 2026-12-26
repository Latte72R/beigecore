cd [file dirname [info script]]
open_project tangconsole138k.gprj
set_option -top_module console
set_option -verilog_std sysv2017
set_option -timing_driven 0
set_option -gen_text_timing_rpt 1
run all
