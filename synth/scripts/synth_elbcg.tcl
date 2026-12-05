
##########################################################################
###
### Synthesis scripts - elaboration.
###
###     TU Delft ET4351
###     March 2023, C. Frenkel
###     (part of this script was adapted from place-and-route scripts developed at UCLouvain, Belgium)
###
##########################################################################


puts ""
puts ""
puts " ##################################"
puts " #                                #"
puts " #    ELABORATION                 #"
puts " #                                #"
puts " ##################################"
puts ""
puts ""


####################################################################
## Load Design
####################################################################

# Source design HDL
read_hdl -v2001 "${INPUT_PATH}/design/${DESIGN}.v"
read_hdl -v2001 "${INPUT_PATH}/design/accelerator.v"
read_hdl -sv    "${INPUT_PATH}/design/accelerator_fft.v"

read_hdl -v2001 "${INPUT_PATH}/design/accelerator_mem_dp.v"
#read_hdl -v2001 "${INPUT_PATH}/design/accelerator_mem_sram.v"

read_hdl -v2001 "${INPUT_PATH}/design/picosoc.v"
read_hdl -v2001 "${INPUT_PATH}/design/spimemio.v"
read_hdl -v2001 "${INPUT_PATH}/design/simpleuart.v"
read_hdl -v2001 "${INPUT_PATH}/design/picorv32.v"

# Issue an error on latch inference
set_attribute hdl_error_on_latch true /

# No automatically ungroup of any hierarchy during the synthesis process (Good for debug but turn it off for better results)
set_attribute auto_ungroup none /

# Defining clock gating before elaboration
set_attribute lp_insert_clock_gating true /



# Elaborate design
elaborate $DESIGN
timestat Elaboration
# Exclude non-accelerator modules from clock gating
set_attribute lp_clock_gating_exclude true [find / -subdesign picorv32*]
set_attribute lp_clock_gating_exclude true [find / -subdesign picosoc_mem*]
set_attribute lp_clock_gating_exclude true [find / -subdesign picosoc]
set_attribute lp_clock_gating_exclude true [find / -subdesign spimemio*]
set_attribute lp_clock_gating_exclude true [find / -subdesign simpleuart]

#set_attr preserve true [get_nets soc/*]
#set_attr preserve true [get_nets soc/cpu/*]
#set_attr preserve true [get_nets soc/simpleuart/*]
#set_attr preserve true [get_nets soc/spimemio/*]
#set_attr preserve true [get_nets soc/memory/*]
#set_attr preserve true [get_nets soc/cpu/mem_done]

####################################################################
## Constraints and implementation parameters setup
####################################################################

read_sdc "${INPUT_PATH}/sdc/${DESIGN}.sdc"
#suspend

change_names -restricted "\[ \]" -replace_str "_"

# Number of routing layers
set_attribute number_of_routing_layers 8 /designs/*

# Clock gating options
set_attribute lp_clock_gating_control_point precontrol /des*/*
set_attribute lp_clock_gating_style latch /des*/*
set_attribute lp_insert_discrete_clock_gating_logic true


#poweropt
set_db design_power_effort high

####################################################################
## Generic synthesis
####################################################################
set_db syn_generic_effort low
syn_generic
timestat GENERIC


####################################################################
## Generate reports
####################################################################

set IMPL_STAGE "elb"

if {![file exists ${REPORTS_PATH}/${IMPL_STAGE}]} {
  file mkdir ${REPORTS_PATH}/${IMPL_STAGE}
  puts "Creating directory ${REPORTS_PATH}/${IMPL_STAGE}"
}

report timing -lint -verbose       > ${REPORTS_PATH}/${IMPL_STAGE}/${DESIGN}_lint.rpt
report clocks                      > ${REPORTS_PATH}/${IMPL_STAGE}/${DESIGN}_clocks.rpt
report clocks -generated           > ${REPORTS_PATH}/${IMPL_STAGE}/${DESIGN}_clocksg.rpt
report port *                      > ${REPORTS_PATH}/${IMPL_STAGE}/${DESIGN}_port.rpt
find / -instance cdn_loop_breaker*
report cdn_loop_breaker            > ${REPORTS_PATH}/${IMPL_STAGE}/${DESIGN}_loopbreaks.rpt
check_design -all                  > ${REPORTS_PATH}/${IMPL_STAGE}/${DESIGN}_precheck.rpt
report clock_gating	  	   > ${REPORTS_PATH}/${IMPL_STAGE}/${DESIGN}_cg.rpt
