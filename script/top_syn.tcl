#------------------------------------------------------------------------------
# 用法：dc_shell -f script/top_syn.tcl
#------------------------------------------------------------------------------
set_host_options -max_cores 16

#==============================================================================
# 1. 项目配置（换设计只改这里）
#==============================================================================
set TOP_DESIGN            riscv_core 
#顶层设计的名字
set FILE_VERSION          dc_v1
#版号，方便迭代
set TOP_CLK               sys_clk
#顶层时钟
set CLK_PERIOD            10
#时钟周期
set CLK_UNCERTAINTY_SETUP 0.30
set CLK_UNCERTAINTY_HOLD  0.10
set CLK_LATENCY           1.0
set IN_DLY   [expr $CLK_PERIOD * 0.3]
set OUT_DLY  [expr $CLK_PERIOD * 0.3]
set IN_DLY_MIN  0.20
#设置时钟不确定性和延迟的，默认就好

set LIB_HOME     /home/sut541/homework/DC_FLOW/RP90T2_018G3HD5VSBCD1P6M9Tlib_FB_v1d3/synopsys
#工艺库的路径
set TARGET_LIB   RP90T2_018g3_max_1d8V
#选用的库
set DRIVING_CELL inv0d1
#驱动单元，用这个反相器算输入延迟，在库里找个反相器
set LOAD_CELL    buffd0
#输出电容，在库里找个buffer
set LOAD_PIN     A
#指定这个负载电容是 buffd0 的 A 引脚电容，看自己库里的引脚名字
set MAX_TRANSITION  10
#最大信号跳变时间，默认就行
set MAX_FANOUT      16
#最大扇出，代表单个驱动单元最多能带 16 个负载，太多会出问题，依照设计来，16算是常用的中型的经验值
set FALSE_PATH_PORTS {sys_rst_n}
#设置伪路径，因为 sys_rst_n 是异步复位信号，它跨越了异步时钟域，无法也不需要满足建立/保持时间。不设伪路径，工具会报告大量假违例
#==============================================================================
# 2. 路径
#==============================================================================
set WORK_PATH    .
set RTL_PATH     ./source_file
set LOG_PATH     ./WORK/$FILE_VERSION
set RPT_PATH     ./RPT/$FILE_VERSION
set OUT_PATH     ./OUT/$FILE_VERSION
set SVF_PATH     ./SVF

#==============================================================================
# 3. 目录 + SVF + 日志
#==============================================================================
foreach _dir [list $RPT_PATH $OUT_PATH $SVF_PATH $LOG_PATH] {
    if {![file exists $_dir]} { file mkdir $_dir }
}
set_svf "$SVF_PATH/$TOP_DESIGN.svf"
set  sh_command_log_file   "$LOG_PATH/dc_command.log"
set  sh_output_log_file    "$LOG_PATH/dc_output.log"
puts "****** create dirs + svf + log done ******"

#==============================================================================
# 4. 库配置
#==============================================================================
set search_path [list ./ ../ $RTL_PATH $LIB_HOME]
set target_library "$TARGET_LIB.db"
set link_library   "* $target_library"
echo "target_library: $target_library"
echo "link_library:   $link_library"
define_design_lib WORK -path $LOG_PATH
puts "****** set library done ******"

#==============================================================================
# 5. 读入 RTL
#==============================================================================
set RTL_LIST [list [glob ${RTL_PATH}/*.v]]
# glob 自动抓取 source_file 下所有 .v，无需手动维护文件列表
read_sverilog $RTL_LIST
current_design $TOP_DESIGN
link
uniquify
check_design
puts "****** read rtl done ******"

#==============================================================================
# 6. 综合参数
#==============================================================================
set write_name_nets_same_as_ports true
set compile_preserve_sync_resets true
set compile_fix_multiple_port_nets true
set compile_enable_constant_propagation_with_no_boundary_opt false
set timing_enable_multiple_clocks_per_reg true
set enable_recovery_removal_arcs true
set_fix_multiple_port_nets -all -buffer_constants
set hdlin_check_no_latch      true
set hdlin_ff_always_sync_set_reset true
set hdlin_keep_signal_name    all_driving
set hdlin_on_sequential_mapping false
set compile_delete_unloaded_sequential_cells true
set verilogout_no_tri         true
set verilogout_show_unconnected_pins true
set verilogout_equation       false

#==============================================================================
# 7. 设计环境（驱动 & 负载）
#==============================================================================
set INPUT_PIN [remove_from_collection [all_inputs] [get_ports $TOP_CLK]]
# 排除时钟端口：时钟由 set_drive 0 单独约束

set_driving_cell -lib_cell $DRIVING_CELL $INPUT_PIN
# set_driving_cell + set_load 让 DC 根据寄生参数自行计算 transition_time
# 比硬写 set_input_transition 更贴近真实物理

set_load [load_of ${TARGET_LIB}/${LOAD_CELL}/${LOAD_PIN}] [all_outputs]

set_max_transition $MAX_TRANSITION $TOP_DESIGN
set_max_fanout     $MAX_FANOUT     $TOP_DESIGN
puts "****** set driving ability done ******"

#==============================================================================
# 8. 时序约束
#==============================================================================
create_clock -period $CLK_PERIOD -name $TOP_CLK [get_ports $TOP_CLK]
set_clock_latency     $CLK_LATENCY                    [get_clocks $TOP_CLK]
set_clock_uncertainty -setup $CLK_UNCERTAINTY_SETUP   [get_clocks $TOP_CLK]
set_clock_uncertainty -hold  $CLK_UNCERTAINTY_HOLD    [get_clocks $TOP_CLK]
set_dont_touch_network [get_clocks $TOP_CLK]
# don't_touch 属性沿时钟树向下传递，保护时钟网络不被优化修改
set_drive 0 [get_ports $TOP_CLK]
# 时钟端口驱动无穷大（理想时钟源），避免 DC 在时钟端口插 buffer

set_input_delay -max $IN_DLY     -clock $TOP_CLK $INPUT_PIN
set_input_delay -min $IN_DLY_MIN -clock $TOP_CLK $INPUT_PIN
set_output_delay     $OUT_DLY    -clock $TOP_CLK [all_outputs]
# IN_DLY / OUT_DLY 由 expr 基于时钟周期计算

if {[llength $FALSE_PATH_PORTS] > 0} {
    foreach p $FALSE_PATH_PORTS {
        if {[sizeof_collection [get_ports -quiet $p]] > 0} {
            set_false_path -from [get_ports $p]
        }
    }
}
puts "****** set timing constraints done ******"

#==============================================================================
# 9. 综合前检查
#==============================================================================
report_clock > $RPT_PATH/clock.syn.rpt
report_clock -skew >> $RPT_PATH/clock.syn.rpt
report_port > $RPT_PATH/port.rpt

#==============================================================================
# 10. 命名规范
#==============================================================================
define_name_rules asic_core_rules -case_insensitive
set bus_naming_style {%s[%d]}
change_names -hierarchy -rules verilog
change_names -hierarchy -rules asic_core_rules > $LOG_PATH/namechange_dc.log

#==============================================================================
# 11. 综合
#==============================================================================
compile_ultra -area_high_effort_script > $RPT_PATH/compile.rpt
compile_ultra -area_high_effort_script -inc > $RPT_PATH/compile_inc.rpt
# -area_high_effort_script：侧重面积优化；换 -timing_high_effort_script 侧重时序
puts "****** compile done ******"

change_names -hierarchy -rules verilog
change_names -hierarchy -rules asic_core_rules
current_design $TOP_DESIGN

#==============================================================================
# 12. 报告
#==============================================================================
report_constraint -all_violators > $RPT_PATH/voilation.rpt
report_timing                        > $RPT_PATH/setup_time.rpt
report_timing -delay_type min        > $RPT_PATH/hold_time.rpt
report_timing -loops                 > $RPT_PATH/timing_loop.rpt
report_area                          > $RPT_PATH/area.rpt
report_area -hierarchy               > $RPT_PATH/area_hier.rpt
report_power                         > $RPT_PATH/power.rpt
report_cell                          > $RPT_PATH/cell.rpt
check_design                         > $RPT_PATH/check_design.rpt
check_timing                         > $RPT_PATH/check_timing.rpt
report_qor                           > $RPT_PATH/qor.rpt
puts "****** collect report done ******"

#==============================================================================
# 13. 导出
#==============================================================================
write -format verilog -hierarchy -output $OUT_PATH/$TOP_DESIGN.v
write_sdf -version 2.1 $OUT_PATH/$TOP_DESIGN.sdf
write_file -f ddc -hierarchy -output $OUT_PATH/$TOP_DESIGN.ddc
write_sdc -nosplit $OUT_PATH/$TOP_DESIGN.sdc
puts "****** write sdc and netlist done ******"
puts "****** dc done ******"

#exit
