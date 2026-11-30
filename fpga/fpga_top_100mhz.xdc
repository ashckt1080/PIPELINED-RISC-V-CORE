create_clock -name clk -period 10.000 -waveform {0.000 5.000} [get_ports clk]
set_false_path -from [get_ports rst]
