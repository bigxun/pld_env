ifeq ($(fsdb),1)
    fsdb_opt=-fsdb
else
    fsdb_opt=
endif

ifeq ($(gui),1)
    gui_opt=-gui
else
    gui_opt=
endif

db_dir      = /mnt/vnfs/Project/KY100/users/wangchengxun/project/emu_palladium
db_name     ?= ixcom_db_t
work_dir    ?= db_run_rtl_1020

test1:
	make hwrun case=db_run_1209 gui=1 fsdb=1

test2:
	make hwrun case=case1 gui=1 fsdb=1


env:clean
	@if [ ! -d ${work_dir} ]; then \
	    mkdir ${work_dir}; \
	else \
	    echo "Directory ${work_dir} already exists."; \
	fi
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/.design .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/cellList .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/hw_lib .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/QTDB .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/PDB .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/dbFiles .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/verdi_lib .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/xc_work .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/scripts/run.tcl .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/scripts/hwrun.tcl .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/scripts .
	cd ${work_dir} && ln -sf ${db_dir}/${db_name}/sdl .
ifneq ("${board}","")
	cd ${work_dir} && echo ${board}>xcva_top.bp
endif

#############################DB Run############################

run : env
	cd ${work_dir} && xrun -R -sv -64bit -input run.tcl -xeDebug -gui -xmlibdirname hw_lib -xmfatal NOTEXP +AUTOTERM &

hwrun : env
	cd ${work_dir} && xDebug $(fsdb_opt) $(gui_opt) --ncsim -xmlibdirname hw_lib -xmfatal NOTEXP +AUTOTERM \
	-sv_lib ./stb/jtag/lib/64bit/libvdserver.so \
	-sv_lib ./stb/uart/lib/libuartxtor.so \
	-sv_lib /xprd/edatools/cadence/MMP/MMP2206/utils/cdn_mpp_utils/lib/64bit/libMPP_utils.so \
	--input hwrun.tcl &


verdi:
	cd ${work_dir} && verdi -ssf tb_top_waveforms.hw.fsdb -lib tb_top.lib++ -top tb_dut_top &

verdi_hir:
	cd ${work_dir} && verdi -lib tb_top.lib++ -top tb_dut_top &
