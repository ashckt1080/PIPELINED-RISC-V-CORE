set script_dir [file dirname [file normalize [info script]]]
set project_root [file dirname $script_dir]
set source_dir [file join $project_root RISC_REF.srcs sources_1 imports src]
set output_dir [file join $project_root build fpga_100mhz]

file mkdir $output_dir
cd $output_dir

foreach source [lsort [glob -directory $source_dir *.v]] {
    read_verilog $source
}

read_verilog [file join $script_dir fpga_top.v]
read_xdc [file join $script_dir fpga_top_100mhz.xdc]

synth_design \
    -top fpga_top \
    -part xc7a100tcsg324-1 \
    -flatten_hierarchy rebuilt

write_checkpoint -force post_synth.dcp
report_utilization -file utilization_synth.rpt

opt_design
power_opt_design
place_design -directive ExtraPostPlacementOpt
phys_opt_design -directive AggressiveExplore
route_design -directive AggressiveExplore
phys_opt_design -directive AggressiveExplore
route_design -directive AggressiveExplore

write_checkpoint -force routed.dcp
report_route_status -file route_status.rpt
report_utilization -file utilization_routed.rpt
report_timing_summary \
    -delay_type min_max \
    -max_paths 10 \
    -report_unconstrained \
    -warn_on_violation \
    -file timing_summary_routed.rpt
report_power -file power_routed.rpt
