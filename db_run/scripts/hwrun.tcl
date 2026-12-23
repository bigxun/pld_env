debug .
host hw_z2

set timestamp [clock format [clock seconds] -format "%Y%m%d%H%M%S"]


####SA Mode cfg
xeset allowExtraForcing warn
xeset mtHost
xc on -xt0 -zt0 -tbrun
run -swap


####ICE Mode cfg
#xeset mtHost
#xc on -xt0 -zt0 -tbrun
#run -nowait




source scripts/probe.tcl
#sdl -enable
#sdl -load sdl/test.tdf

proc ao_jtag {} {
    force sa_hw_top.ao_jtag_rst 'b0
    run 100ns
    force sa_hw_top.ao_jtag_rst 'b1
}

proc reset_all {} {
    force sa_hw_top.rst_n 1'b0
    run 100ns
}

proc release_all {} {
    force sa_hw_top.rst_n 1'b1
    run 100ns
}

reset_all; run 1000ns; source ../test_bin/scp_ocm/backdoor_mem.tcl; source ../test_bin/fake_ddr/backdoor_mem.tcl; release_all; run

#sdl -expression sa_hw_top.u_aoss.u_aoss_lp.u_ao_logic_top.u_ao_logic_top_clamp.u_scp_wrap.nPORESET=="h1
#run; database -upload

