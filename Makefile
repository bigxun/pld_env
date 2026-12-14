VHAN_PARAMS := \
    -64   \
    -libmaprc ./libmaps.rc \

VLAN_PARAMS := \
    -64 -sv -vtimescale 1ps/1ps \
	-incdir ${EMU_PALLADIUM_HOME}/common/dw_for_palladium_20230510/vlog_ius \
	-incdir /tools/cadence/mmp/2306/23.06.000.s000/utils/cdn_mmp_utils/sv \
	-incdir ${EMU_PALLADIUM_HOME}/../design/common/define \
	-incdir ${EMU_PALLADIUM_HOME}/modules/ice/module/ddrphy \
	-incdir ${EMU_PALLADIUM_HOME}/modules/ice/speedbridge/pcie5 \
	-incdir ${EMU_PALLADIUM_HOME}/modules/ice/tb_dut_top \
	/tools/cadence/mmp/2306/23.06.000.s000/utils/cdn_mmp_utils/sv/cdn_mmp_utils.sv \
    -libmaprc ./libmaps.rc \
    +max_error_count+1000 \

BFM_COMMON_PARAMS_0 := \
    ${AVIP_ROOT}/cdn_avip_utils/hdl/cdn_avip_utils_top.sv \
    -incdir ${AVIP_ROOT}/cdn_avip_utils/hdl \
    +libext+.v \
    +libext+.vp \
    +libext+.sv \
    -y ${IXCOM_HOME}/tools.lnx86/etc \
    -y ${AVIP_ROOT}/cdn_avip_utils/hdl \
    -y ${IXCOM_HOME}/share/uxe/etc/ixcom \
    -y ${IXCOM_HOME}/share/vxe/etc/ixcom/IXCclkgen.sv \
    +define+CON_AXIP_USING_DPI_AND_MULTI_CHANNEL \
    ${AVIP_ROOT}/cdn_avip_utils/hdl/cdn_avip_utils.svh \
    ${IXCOM_HOME}/tools.lnx86/etc/ixcom/IXCclkgen.sv \
    -y ${IXCOM_HOME}/share/uxe/etc/ixcom \
    ${AVIP_ROOT}/cdn_avip_utils/hdl/cdn_avip_sv_event.sv \
    ${IXCOM_HOME}/tools.lnx86/etc/ixcom/ixcom_sim.sv \


BFM_CDN_APB_PARAMS_0 := \
    -y ${AVIP_ROOT}/cdn_apb/hdl \
    -incdir ${AVIP_ROOT}/cdn_apb/hdl \


BFM_VR_AXI_PARAMS_0 := \
    -y ${AVIP_ROOT}/vr_axi/hdl \
    -incdir ${AVIP_ROOT}/vr_axi/hdl \


BFM_CDN_CSI2_PARAMS_0 := \
    -y ${DENALI}/ddvapi/sv/um/csi2 \
    -y ${AVIP_ROOT}/cdn_csi2_avip/hdl \
    -incdir ${AVIP_ROOT}/cdn_csi2_avip/hdl \
    -incdir ${AVIP_ROOT}/cdn_mipi_dphy_avip/hdl \
    -incdir ${AVIP_ROOT}/cdn_mipi_csi2_avip/hdl \
    -y ${AVIP_ROOT}/cdn_mipi_dphy_avip/hdl \
    -y ${AVIP_ROOT}/cdn_mipi_csi2_avip/hdl \
    +define+CON_CSI2_PPI_DPHY_2_0_IF \
    +define+CON_CSI2_PPI_IF \


#BFM_COMMON_PARAMS_1 := \
    +dut+cdn_avip_utils_top \
    -top cdn_avip_utils_top \
    -f ${AVIP_ROOT}/cdn_avip_utils/misc/f_files/cpp/emu/dpi_mc/common_ixcom.f \
    -f ${AVIP_ROOT}/cdn_csi2_avip/misc/f_files/cpp/emu/dpi_mc/ixcom.f \


BFM_COMMON_PARAMS_1 := \
    -f ${AVIP_ROOT}/cdn_avip_utils/misc/f_files/cpp/emu/dpi_mc/common_ixcom.f \
    -f ${AVIP_ROOT}/cdn_csi2_avip/misc/f_files/cpp/emu/dpi_mc/ixcom.f \


TB_COMMON_PARAMS_2 := \
    -L${AVIP_ROOT}/../tools/lib/64bit \
    -L${IXCOM_HOME}/tools.lnx86/lib/64bit \
    -I${AVIP_ROOT}/cdn_avip_utils/c \
    -I${XMLHOME}/tools.lnx86/include \
    -I${IXCOM_HOME}/share/uxe/etc/tba \
    -I${IXCOM_HOME}/share/uxe/etc/ixcom \
    ${AVIP_ROOT}/cdn_avip_utils/c/cdn_avip_tool_dep_layer.cpp 


BFM_COMMON_PARAMS_2 := \
    -top cdn_avip_sv_event \
    ${AVIP_ROOT}/cdn_avip_utils/hdl/cdn_avip_sv_event.sv \
    -defineall CDN_AVIP_USING_DPI_AND_MULTI_CHANNEL


TB_VR_AXI_PARAMS_2 := \
    -lAVIP_axi_cpp \
    -I${AVIP_ROOT}/vr_axi/util/include \
    -I${AVIP_ROOT}/vr_axi/c


TB_CDN_APB_PARAMS_2 := \
    -lAVIP_apb_cpp \
    -I${AVIP_ROOT}/cdn_apb/c


TB_CDN_CSI2_PARAMS_2 := \
    -lAVIP_csi2_cpp \
    -I${AVIP_ROOT}/cdn_csi2_avip/c \
    -lAVIP_csi2_vdm \
    -I${AVIP_ROOT}/cdn_avip_utils/vdm/c \
    -I${AVIP_ROOT}/cdn_avip_utils/vdm/c/SDL \
    -lSDL2 \
    -lSDL_image


TOP_MACRO := \
	+define+SYNTHESIS \
	+define+PALLADIUM \
	+define+CDNSSYNTHESIS \
	+define+OSR_TRNG_FPGA \
	+define+PD_LPDDR5_OR_LPDDR5X \
	+define+PD_MCU_UART0_PRINT \
	+define+PD_MCU_UART1_PRINT \


clk :
	ixclkgen -input ./ixcom_clks.qel -output ./ixcom_clks.sv -module ixcom_clks -timescale 10fs -use_ixc_clkgen -hierarchy "tb_dut_top."


analy:
	rm -rf WORK 
	mkdir WORK 
	vhan $(VHAN_PARAMS)   												-l vhan.log -work gdc_lib        -f ./filelist/gdc_lib.f               		
	vhan $(VHAN_PARAMS)   												-append_log -work isp_lib        -f ./filelist/isp_lib.f               		 
	vhan $(VHAN_PARAMS)   												-append_log -work linflex3_lib   -f ./filelist/linflex3_lib.f          		 
	vlan $(VLAN_PARAMS) $(BFM_COMMON_PARAMS_0) $(BFM_VR_AXI_PARAMS_0)   -l vlan.log -work tb_top_lib -f ./filelist/vlog_processed_tb_top_lib.f  ./ixcom_clks.sv $(TOP_MACRO)



ixcom:
	ixcom \
	${BFM_COMMON_PARAMS_1} \
	-64 \
	+sv \
	+xe_alt_xlm \
	-timescale 1ps/1ps \
	-ua \
	-nccompile \
	+targetTop+tb_dut_top \
	+dut+tb_dut_top \
	-top tb_dut_top \
	+dut+ixcom_clks \
	-top ixcom_clks \
	-rtlchk error \
	+nowarn+IGNORE_DELAY \
	+tb_import_systf+stop \
	-maxOptVarSize 20000 \
	+hwfrc \
	+max_error_count+10000 \
	+conv2warn+ARR_DIM_TOO_LARGE \
	-verbose \
	-l ixcom_elab.log \
	+tran_relax \
	-ncvlogArgs "-linedebug -delay_trigger" \
	-libmaprc ./libmaps.rc \
	-enableCrossLibPkgReference \
	-enablePkgSearch \
	+rtlIgnBlkDelay \
	+1xua \
	+ignoreSimVerCheck \
	-bbcell aks_vsensor_top -bbcell aks_psensor_top -bbcell aks_tsensor_top -bbcell aks_dphypll_wrap -bbcell aks_dphypll_ssc_gen -bbcell aks_dphypll -bbcell aks_usb2_pads_x1_ns -bbcell aks_ddrphy_zq_top_ew -bbcell aks_ddrphy_out_diff_slice_ew -bbcell aks_ddrphy_outc_se_slice_ew -bbcell aks_ddrphy_out_se_slice_ew -bbcell aks_ddrphy_io_diff_slice_ew -bbcell aks_ddrphy_io_se_slice_ew -bbcell aks_ddrphy_pll_wrap_ew -bbcell aks_usb2_pads_x1_ns -bbcell aks_usb20_phy_1p_ms_otg0_ns \
	-instanceStubFile ./stubConfig


xrun:
	xrun \
	${TB_COMMON_PARAMS_2} \
	${BFM_COMMON_PARAMS_2} \
	${TB_VR_AXI_PARAMS_2} \
	${TB_CDN_APB_PARAMS_2} \
	-l elab_irun.log \
	-Wcxx,-std=c++17 \
	-64 \
	-elaborate \
	-f xc_work/irun.f \
	-dpi \
	-timescale 1ps/1ps \
	-xmlibdirname hw_lib \
	./test.cpp \
	-D_GLIBCXX_USE_CXX11_ABI=1 \
	-ignr_warnmax ILOBJUE


lib:lib_vhdl 
	vericom -sv \
	-work verdi_lib/tb_top_lib \
	-incdir ${EMU_PALLADIUM_HOME}/common/dw_for_palladium_20230510/vlog_ius \
	-incdir /tools/cadence/mmp/2306/23.06.000.s000/utils/cdn_mmp_utils/sv \
	-incdir ${EMU_PALLADIUM_HOME}/../design/common/define \
	-incdir ${EMU_PALLADIUM_HOME}/modules/ice/module/ddrphy \
	-incdir ${EMU_PALLADIUM_HOME}/modules/ice/speedbridge/pcie5 \
	-incdir ${EMU_PALLADIUM_HOME}/modules/ice/tb_dut_top \
	${TOP_MACRO} \
	-f ./filelist/vlog_processed_tb_top_lib.f \
	+max_error_count+1000 


lib_vhdl:
	rm -rf verdi_lib
	mkdir  verdi_lib
	vhdlcom -work verdi_lib/gdc_lib -f ./filelist/gdc_lib.f 
	vhdlcom -work verdi_lib/isp_lib -f ./filelist/isp_lib.f
	vhdlcom -work verdi_lib/linflex3_lib -f ./filelist/linflex3_lib.f
	

verdi:
	bsub -Is -q verify_r8 -R "rusage [mem=20G]" verdi -ssf tb_top_waveforms.hw.fsdb -lib verdi_lib/tb_top_lib.lib++ -top tb_dut_top &


verdi_hir:
	bsub -Is -q verify_r8 -R "rusage [mem=20G]" verdi -lib verdi_lib/tb_top_lib.lib++ -top tb_dut_top &


clean:
	ixcom -clean
	./clean.csh


compile:
	make clean
	make clk
	make analy
	make ixcom
	make xrun
	make lib

